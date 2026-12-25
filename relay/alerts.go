package main

import (
	"bytes"
	"context"
	"fmt"
	"math"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"time"
)

type AlertConfig struct {
	NtfyURL             string
	NtfyTopic           string
	NtfyToken           string
	DashboardURL        string
	OverheatTempC       float64
	OverheatDuration    time.Duration
	RAMCriticalDuration time.Duration
	LowBatteryPercent   int
	QuotaLowPercent     int
	Cooldown            time.Duration
}

type AlertMessage struct {
	Title    string
	Body     string
	Priority int
	Tags     string
}

type AlertSender func(ctx context.Context, msg AlertMessage) error

type AlertEngine struct {
	mu      sync.Mutex
	cfg     AlertConfig
	send    AlertSender
	nowFunc func() time.Time

	overheatSince    time.Time
	lastOverheatSent time.Time

	ramCritSince    time.Time
	lastRAMCritSent time.Time

	batteryAlertActive bool
	sentAlertIDs       map[string]time.Time
	quotaLastRemaining map[string]int
}

func NewAlertEngine(cfg AlertConfig, sender AlertSender) *AlertEngine {
	if sender == nil {
		client := &http.Client{Timeout: 8 * time.Second}
		sender = func(ctx context.Context, msg AlertMessage) error {
			return postToNtfy(ctx, client, cfg, msg)
		}
	}
	return &AlertEngine{
		cfg:                cfg,
		send:               sender,
		nowFunc:            time.Now,
		sentAlertIDs:       make(map[string]time.Time),
		quotaLastRemaining: make(map[string]int),
	}
}

func postToNtfy(ctx context.Context, client *http.Client, cfg AlertConfig, msg AlertMessage) error {
	if strings.TrimSpace(cfg.NtfyURL) == "" || strings.TrimSpace(cfg.NtfyTopic) == "" {
		return nil
	}
	endpoint := strings.TrimRight(cfg.NtfyURL, "/") + "/" + strings.TrimLeft(cfg.NtfyTopic, "/")
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, endpoint, bytes.NewBufferString(msg.Body))
	if err != nil {
		return err
	}
	req.Header.Set("Title", sanitizeHeader(msg.Title))
	if msg.Priority >= 1 && msg.Priority <= 5 {
		req.Header.Set("Priority", strconv.Itoa(msg.Priority))
	}
	if msg.Tags != "" {
		req.Header.Set("Tags", sanitizeHeader(msg.Tags))
	}
	if dashURL := strings.TrimSpace(cfg.DashboardURL); dashURL != "" {
		cleanURL := sanitizeHeader(dashURL)
		req.Header.Set("Click", cleanURL)
		req.Header.Set("Actions", fmt.Sprintf("view, Open Dashboard, %s", cleanURL))
	}
	if strings.TrimSpace(cfg.NtfyToken) != "" {
		req.Header.Set("Authorization", "Bearer "+strings.TrimSpace(cfg.NtfyToken))
	}
	resp, err := client.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return fmt.Errorf("ntfy returned HTTP %d", resp.StatusCode)
	}
	return nil
}

func sanitizeHeader(s string) string {
	s = strings.ReplaceAll(s, "\r", " ")
	s = strings.ReplaceAll(s, "\n", " ")
	return strings.TrimSpace(s)
}

func (e *AlertEngine) IsConfigured() bool {
	return strings.TrimSpace(e.cfg.NtfyURL) != "" && strings.TrimSpace(e.cfg.NtfyTopic) != ""
}

func (e *AlertEngine) SendTest(ctx context.Context, host string) error {
	if !e.IsConfigured() {
		return fmt.Errorf("ntfy is not configured")
	}
	label := host
	if label == "" {
		label = "Vitals Relay"
	}
	return e.send(ctx, AlertMessage{
		Title:    label + " — Test Alert",
		Body:     "Private ntfy alerts are connected over Tailscale.",
		Priority: 3,
		Tags:     "white_check_mark",
	})
}

func (e *AlertEngine) EvaluateVitals(ctx context.Context, snap VitalsSnapshot) []AlertMessage {
	now := e.nowFunc()
	var toSend []AlertMessage

	e.mu.Lock()
	host := snap.Host
	if host == "" {
		host = "Mac"
	}

	// 1. Overheat detection (CPU or GPU temp >= threshold sustained for OverheatDuration)
	peakTemp := snap.CPU.TempC
	peakSource := "CPU"
	if snap.GPU.TempC > peakTemp {
		peakTemp = snap.GPU.TempC
		peakSource = "GPU"
	}
	if peakTemp >= e.cfg.OverheatTempC {
		if e.overheatSince.IsZero() {
			e.overheatSince = now
		}
		sustained := now.Sub(e.overheatSince)
		cooledDown := e.lastOverheatSent.IsZero() || now.Sub(e.lastOverheatSent) >= e.cfg.Cooldown
		if sustained >= e.cfg.OverheatDuration && cooledDown {
			e.lastOverheatSent = now
			body := fmt.Sprintf("CPU %.0f°C | GPU %.0f°C | Load %.0f%% | Sustained %ds", snap.CPU.TempC, snap.GPU.TempC, snap.CPU.Total, int(sustained.Seconds()))
			if len(snap.TopCPU) > 0 && strings.TrimSpace(snap.TopCPU[0].Name) != "" {
				body += fmt.Sprintf(" | Top: %s (%.0f%%)", snap.TopCPU[0].Name, snap.TopCPU[0].CPUPercent)
			}
			toSend = append(toSend, AlertMessage{
				Title:    fmt.Sprintf("%s Overheat (%s %.0f°C)", host, peakSource, math.Round(peakTemp)),
				Body:     body,
				Priority: 4,
				Tags:     "thermometer,warning",
			})
		}
	} else if peakTemp <= e.cfg.OverheatTempC-5 {
		e.overheatSince = time.Time{}
	}

	// 2. Critical RAM pressure detection
	if strings.EqualFold(snap.RAM.Pressure, "critical") {
		if e.ramCritSince.IsZero() {
			e.ramCritSince = now
		}
		sustained := now.Sub(e.ramCritSince)
		cooledDown := e.lastRAMCritSent.IsZero() || now.Sub(e.lastRAMCritSent) >= e.cfg.Cooldown
		if sustained >= e.cfg.RAMCriticalDuration && cooledDown {
			e.lastRAMCritSent = now
			body := fmt.Sprintf("Used %.1f / %.1f GB | Swap %.1f GB", snap.RAM.UsedGB, snap.RAM.TotalGB, snap.RAM.SwapGB)
			if len(snap.TopRAM) > 0 && strings.TrimSpace(snap.TopRAM[0].Name) != "" {
				top := snap.TopRAM[0]
				if top.MemMB >= 1024 {
					body += fmt.Sprintf(" | Top: %s (%.1f GB)", top.Name, top.MemMB/1024.0)
				} else if top.MemMB > 0 {
					body += fmt.Sprintf(" | Top: %s (%.0f MB)", top.Name, top.MemMB)
				}
			}
			toSend = append(toSend, AlertMessage{
				Title:    fmt.Sprintf("%s Critical Memory Pressure (%.0f%%)", host, snap.RAM.Percent),
				Body:     body,
				Priority: 4,
				Tags:     "warning",
			})
		}
	} else {
		e.ramCritSince = time.Time{}
	}

	// 3. Low Battery detection (discharging and <= threshold; clears on charging or +10% recovery)
	if snap.Battery.Present {
		if !snap.Battery.Charging && snap.Battery.Percent > 0 && snap.Battery.Percent <= e.cfg.LowBatteryPercent {
			if !e.batteryAlertActive {
				e.batteryAlertActive = true
				toSend = append(toSend, AlertMessage{
					Title:    fmt.Sprintf("%s Battery Low (%d%%)", host, snap.Battery.Percent),
					Body:     fmt.Sprintf("Discharging at %.1f W — plug in soon.", math.Abs(snap.Battery.Watts)),
					Priority: 4,
					Tags:     "battery,warning",
				})
			}
		} else if snap.Battery.Charging || snap.Battery.Percent >= e.cfg.LowBatteryPercent+10 {
			e.batteryAlertActive = false
		}
	}
	e.mu.Unlock()

	for _, msg := range toSend {
		_ = e.send(ctx, msg)
	}
	return toSend
}

func (e *AlertEngine) EvaluateQuotaBar(ctx context.Context, payload QuotaBarPayload) []AlertMessage {
	now := e.nowFunc()
	var toSend []AlertMessage

	e.mu.Lock()
	e.pruneOldAlertIDsLocked(now)

	// 1. Forward explicit alert events emitted by QuotaBar's tracker (deduplicated by ID).
	for _, ev := range payload.Alerts {
		if ev.ID == "" {
			continue
		}
		if _, seen := e.sentAlertIDs[ev.ID]; seen {
			continue
		}
		e.sentAlertIDs[ev.ID] = now
		prio := 3
		tags := "sparkles"
		switch ev.Kind {
		case "lowQuota":
			prio = 4
			tags = "hourglass,warning"
		case "paceWarning":
			prio = 3
			tags = "chart_with_upwards_trend,warning"
		}
		toSend = append(toSend, AlertMessage{
			Title:    ev.Title,
			Body:     ev.Body,
			Priority: prio,
			Tags:     tags,
		})
	}

	// 2. Also evaluate snapshot windows server-side so alerts work even if macOS notifications are off.
	providers := []struct {
		name string
		snap *QuotaProviderSnapshot
	}{
		{"Claude", payload.Claude},
		{"Antigravity", payload.Antigravity},
	}

	for _, p := range providers {
		if p.snap == nil || p.snap.Status != "ready" {
			continue
		}
		for _, w := range p.snap.Windows {
			if w.IsUntouched {
				continue
			}
			key := strings.ToLower(p.name) + "::" + w.ID
			rem := w.RemainingPercent
			resetStamp := w.ResetsAt

			if prev, ok := e.quotaLastRemaining[key]; ok {
				// Window rolled over / refreshed after significant burn
				if prev <= 50 && rem >= 95 {
					resetID := fmt.Sprintf("%s-reset-%s", key, resetStamp)
					if _, seen := e.sentAlertIDs[resetID]; !seen {
						e.sentAlertIDs[resetID] = now
						toSend = append(toSend, AlertMessage{
							Title:    fmt.Sprintf("%s %s reset", p.name, w.Label),
							Body:     "Fresh quota window is now available.",
							Priority: 3,
							Tags:     "arrows_counterclockwise",
						})
					}
				}
			}
			e.quotaLastRemaining[key] = rem

			if rem <= e.cfg.QuotaLowPercent {
				lowID := fmt.Sprintf("%s-low-%s", key, resetStamp)
				if _, seen := e.sentAlertIDs[lowID]; !seen {
					e.sentAlertIDs[lowID] = now
					body := w.CountdownText
					if body == "" {
						body = fmt.Sprintf("%d%% remaining", rem)
					}
					if w.PaceText != "" {
						body += " (" + w.PaceText + ")"
					}
					toSend = append(toSend, AlertMessage{
						Title:    fmt.Sprintf("%s %s low (%d%% left)", p.name, w.Label, rem),
						Body:     body,
						Priority: 4,
						Tags:     "hourglass,warning",
					})
				}
			}
		}
	}
	e.mu.Unlock()

	for _, msg := range toSend {
		_ = e.send(ctx, msg)
	}
	return toSend
}

func (e *AlertEngine) pruneOldAlertIDsLocked(now time.Time) {
	cutoff := now.Add(-14 * 24 * time.Hour)
	for id, ts := range e.sentAlertIDs {
		if ts.Before(cutoff) {
			delete(e.sentAlertIDs, id)
		}
	}
}
