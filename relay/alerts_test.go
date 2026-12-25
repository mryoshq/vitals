package main

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func TestAlertEngineOverheatRAMBatteryAndCooldown(t *testing.T) {
	var sent []AlertMessage
	now := time.Date(2026, 12, 24, 21, 0, 0, 0, time.UTC)

	engine := NewAlertEngine(AlertConfig{
		NtfyURL:             "http://ntfy",
		NtfyTopic:           "vitals",
		OverheatTempC:       90,
		OverheatDuration:    30 * time.Second,
		RAMCriticalDuration: 30 * time.Second,
		LowBatteryPercent:   15,
		QuotaLowPercent:     20,
		Cooldown:            15 * time.Minute,
	}, func(_ context.Context, msg AlertMessage) error {
		sent = append(sent, msg)
		return nil
	})
	engine.nowFunc = func() time.Time { return now }

	hot := VitalsSnapshot{
		Host:    "MacBook Pro",
		CPU:     CPUSnapshot{Total: 88, TempC: 92},
		GPU:     GPUSnapshot{Utilization: 40, TempC: 78},
		RAM:     RAMSnapshot{UsedGB: 34, TotalGB: 36, Percent: 94, Pressure: "critical"},
		Battery: BatterySnapshot{Present: true, Percent: 12, Charging: false, Watts: -18},
	}

	// First tick: battery fires immediately, sustained overheat/RAM wait 30s.
	engine.EvaluateVitals(context.Background(), hot)
	if len(sent) != 1 || !strings.Contains(sent[0].Title, "Battery Low") {
		t.Fatalf("expected 1 battery alert, got %+v", sent)
	}

	// 20s later: still under 30s sustained threshold; battery doesn't repeat.
	now = now.Add(20 * time.Second)
	engine.EvaluateVitals(context.Background(), hot)
	if len(sent) != 1 {
		t.Fatalf("expected no duplicate alerts before 30s, got %+v", sent)
	}

	// 35s total: overheat + critical RAM fire once each.
	now = now.Add(15 * time.Second)
	engine.EvaluateVitals(context.Background(), hot)
	if len(sent) != 3 {
		t.Fatalf("expected overheat + critical RAM alerts, got %+v", sent)
	}

	// 5 minutes later: cooldown suppresses repeats.
	now = now.Add(5 * time.Minute)
	engine.EvaluateVitals(context.Background(), hot)
	if len(sent) != 3 {
		t.Fatalf("expected cooldown suppression, got %+v", sent)
	}

	// Plug in battery -> clears latch; unplugging below 15% fires again.
	hot.Battery.Charging = true
	engine.EvaluateVitals(context.Background(), hot)
	hot.Battery.Charging = false
	engine.EvaluateVitals(context.Background(), hot)
	if len(sent) != 4 {
		t.Fatalf("expected battery alert after recharge cycle, got %+v", sent)
	}
}

func TestAlertEngineQuotaLowAndReset(t *testing.T) {
	var sent []AlertMessage
	engine := NewAlertEngine(AlertConfig{
		NtfyURL:         "http://ntfy",
		NtfyTopic:       "vitals",
		QuotaLowPercent: 20,
		Cooldown:        15 * time.Minute,
	}, func(_ context.Context, msg AlertMessage) error {
		sent = append(sent, msg)
		return nil
	})

	lowPayload := QuotaBarPayload{
		Claude: &QuotaProviderSnapshot{
			Provider: "claude",
			Status:   "ready",
			Windows: []QuotaWindowPayload{{
				ID:               "five_hour",
				Label:            "5-Hour Session",
				RemainingPercent: 16,
				ResetsAt:         "2026-12-24T23:00:00Z",
				CountdownText:    "Resets in 42m",
			}},
		},
	}

	engine.EvaluateQuotaBar(context.Background(), lowPayload)
	engine.EvaluateQuotaBar(context.Background(), lowPayload) // duplicate suppressed
	if len(sent) != 1 || !strings.Contains(sent[0].Title, "Claude 5-Hour Session low (16% left)") {
		t.Fatalf("expected single low quota alert, got %+v", sent)
	}

	resetPayload := QuotaBarPayload{
		Claude: &QuotaProviderSnapshot{
			Provider: "claude",
			Status:   "ready",
			Windows: []QuotaWindowPayload{{
				ID:               "five_hour",
				Label:            "5-Hour Session",
				RemainingPercent: 100,
				ResetsAt:         "2026-12-25T04:00:00Z",
			}},
		},
	}
	engine.EvaluateQuotaBar(context.Background(), resetPayload)
	if len(sent) != 2 || !strings.Contains(sent[1].Title, "reset") {
		t.Fatalf("expected window reset alert, got %+v", sent)
	}
}

func TestRelayAuthIngestAndFanCommandDelivery(t *testing.T) {
	srv := NewRelayServer("ingest-secret", "control-secret", "", nil)
	handler := srv.Routes()

	// Unauthorized ingest rejected
	req := httptest.NewRequest(http.MethodPost, "/api/ingest/vitals", strings.NewReader(`{}`))
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	if rec.Code != http.StatusUnauthorized {
		t.Fatalf("expected 401, got %d", rec.Code)
	}

	// Authorized ingest with remoteControlEnabled = true
	body, _ := json.Marshal(VitalsSnapshot{
		Host:                 "M3 Pro",
		CPU:                  CPUSnapshot{Total: 45, TempC: 54},
		GPU:                  GPUSnapshot{Utilization: 52, TempC: 50},
		RAM:                  RAMSnapshot{UsedGB: 28, TotalGB: 36, Percent: 78, Pressure: "normal"},
		RemoteControlEnabled: true,
	})
	req = httptest.NewRequest(http.MethodPost, "/api/ingest/vitals", bytes.NewReader(body))
	req.Header.Set("Authorization", "Bearer ingest-secret")
	rec = httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200, got %d", rec.Code)
	}

	// Queue fan command with control token
	req = httptest.NewRequest(http.MethodPost, "/api/fan-command", strings.NewReader(`{"action":"turbo","fanId":-1}`))
	req.Header.Set("Authorization", "Bearer control-secret")
	rec = httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	if rec.Code != http.StatusAccepted {
		t.Fatalf("expected 202, got %d (%s)", rec.Code, rec.Body.String())
	}

	// Next ingest receives the command exactly once
	req = httptest.NewRequest(http.MethodPost, "/api/ingest/vitals", bytes.NewReader(body))
	req.Header.Set("Authorization", "Bearer ingest-secret")
	rec = httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	var resp struct {
		OK      bool        `json:"ok"`
		Command *FanCommand `json:"command"`
	}
	_ = json.Unmarshal(rec.Body.Bytes(), &resp)
	if resp.Command == nil || resp.Command.Action != "turbo" {
		t.Fatalf("expected turbo command delivery, got %+v", resp.Command)
	}

	// Subsequent ingest gets nil command
	req = httptest.NewRequest(http.MethodPost, "/api/ingest/vitals", bytes.NewReader(body))
	req.Header.Set("Authorization", "Bearer ingest-secret")
	rec = httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	resp.Command = nil
	_ = json.Unmarshal(rec.Body.Bytes(), &resp)
	if resp.Command != nil {
		t.Fatalf("expected empty command after delivery, got %+v", resp.Command)
	}
}

func TestActionableNtfyHeadersTopProcessesAndPaceWarning(t *testing.T) {
	var gotClick, gotActions, gotBody string
	ntfyStub := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		gotClick = r.Header.Get("Click")
		gotActions = r.Header.Get("Actions")
		buf := new(bytes.Buffer)
		_, _ = buf.ReadFrom(r.Body)
		gotBody = buf.String()
		w.WriteHeader(http.StatusOK)
	}))
	defer ntfyStub.Close()

	now := time.Date(2026, 12, 25, 12, 0, 0, 0, time.UTC)
	engine := NewAlertEngine(AlertConfig{
		NtfyURL:             ntfyStub.URL,
		NtfyTopic:           "vitals-alerts",
		DashboardURL:        "https://example.ts.net",
		OverheatTempC:       90,
		OverheatDuration:    30 * time.Second,
		RAMCriticalDuration: 30 * time.Second,
		LowBatteryPercent:   15,
		QuotaLowPercent:     20,
		Cooldown:            15 * time.Minute,
	}, nil)
	engine.nowFunc = func() time.Time { return now }

	hot := VitalsSnapshot{
		Host:   "MacBook Pro",
		CPU:    CPUSnapshot{Total: 95, TempC: 94},
		GPU:    GPUSnapshot{Utilization: 30, TempC: 72},
		RAM:    RAMSnapshot{UsedGB: 14, TotalGB: 18, Percent: 78, Pressure: "normal"},
		TopCPU: []ProcessSnapshot{{PID: 42, Name: "swift-frontend", CPUPercent: 184}},
	}
	engine.EvaluateVitals(context.Background(), hot)
	now = now.Add(35 * time.Second)
	engine.EvaluateVitals(context.Background(), hot)

	if gotClick != "https://example.ts.net" {
		t.Fatalf("expected Click header, got %q", gotClick)
	}
	if !strings.Contains(gotActions, "Open Dashboard") {
		t.Fatalf("expected Actions header with Open Dashboard, got %q", gotActions)
	}
	if !strings.Contains(gotBody, "Top: swift-frontend (184%)") {
		t.Fatalf("expected top CPU process in overheat alert body, got %q", gotBody)
	}

	// Pace warning event forwarded once and deduplicated by ID.
	pacePayload := QuotaBarPayload{
		Alerts: []QuotaAlertEventPayload{{
			ID:       "claude::five_hour-pace-1000",
			Kind:     "paceWarning",
			Provider: "claude",
			Title:    "Claude 5-Hour Session burning fast (58% left)",
			Body:     "~1h 12m at pace (Resets in 3h 40m)",
		}},
	}
	msgs := engine.EvaluateQuotaBar(context.Background(), pacePayload)
	if len(msgs) != 1 || msgs[0].Tags != "chart_with_upwards_trend,warning" {
		t.Fatalf("expected single paceWarning alert, got %+v", msgs)
	}
	dup := engine.EvaluateQuotaBar(context.Background(), pacePayload)
	if len(dup) != 0 {
		t.Fatalf("expected paceWarning deduplication, got %+v", dup)
	}
}
