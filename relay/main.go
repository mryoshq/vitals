package main

import (
	"context"
	"crypto/rand"
	"crypto/subtle"
	"embed"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"io/fs"
	"log"
	"net/http"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"
)

//go:embed web/*
var webFS embed.FS

type CPUSnapshot struct {
	Total  float64 `json:"total"`
	User   float64 `json:"user"`
	System float64 `json:"system"`
	TempC  float64 `json:"tempC"`
}

type GPUSnapshot struct {
	Utilization float64 `json:"utilization"`
	TempC       float64 `json:"tempC"`
	PowerW      float64 `json:"powerW,omitempty"`
}

type RAMSnapshot struct {
	UsedGB   float64 `json:"usedGB"`
	TotalGB  float64 `json:"totalGB"`
	Percent  float64 `json:"percent"`
	Pressure string  `json:"pressure"`
	SwapGB   float64 `json:"swapGB"`
}

type FanSnapshot struct {
	ID          int     `json:"id"`
	Name        string  `json:"name"`
	RPM         int     `json:"rpm"`
	MinRPM      int     `json:"minRpm"`
	MaxRPM      int     `json:"maxRpm"`
	Mode        string  `json:"mode"`
	CurveSensor string  `json:"curveSensor,omitempty"`
	CurveStartC float64 `json:"curveStartC,omitempty"`
	CurveMaxC   float64 `json:"curveMaxC,omitempty"`
}

type BatterySnapshot struct {
	Present  bool    `json:"present"`
	Percent  int     `json:"percent"`
	Charging bool    `json:"charging"`
	Watts    float64 `json:"watts"`
	TempC    float64 `json:"tempC"`
}

type NetworkSnapshot struct {
	DownBps int64 `json:"downBps"`
	UpBps   int64 `json:"upBps"`
}

type DiskSnapshot struct {
	UsedPercent float64 `json:"usedPercent"`
	FreeGB      float64 `json:"freeGB"`
	ReadBps     int64   `json:"readBps"`
	WriteBps    int64   `json:"writeBps"`
}

type ProcessSnapshot struct {
	PID        int     `json:"pid"`
	Name       string  `json:"name"`
	CPUPercent float64 `json:"cpuPercent,omitempty"`
	MemMB      float64 `json:"memMB,omitempty"`
}

type VitalsSnapshot struct {
	Host                 string            `json:"host"`
	SentAt               time.Time         `json:"sentAt"`
	CPU                  CPUSnapshot       `json:"cpu"`
	GPU                  GPUSnapshot       `json:"gpu"`
	RAM                  RAMSnapshot       `json:"ram"`
	Fans                 []FanSnapshot     `json:"fans"`
	Battery              BatterySnapshot   `json:"battery"`
	Network              NetworkSnapshot   `json:"network"`
	Disk                 DiskSnapshot      `json:"disk"`
	TopCPU               []ProcessSnapshot `json:"topCpu,omitempty"`
	TopRAM               []ProcessSnapshot `json:"topRam,omitempty"`
	RemoteControlEnabled bool              `json:"remoteControlEnabled"`
}

type QuotaWindowPayload struct {
	ID               string `json:"id"`
	Label            string `json:"label"`
	Kind             string `json:"kind"`
	RemainingPercent int    `json:"remainingPercent"`
	UsedPercent      int    `json:"usedPercent"`
	ResetsAt         string `json:"resetsAt,omitempty"`
	CountdownText    string `json:"countdownText,omitempty"`
	PaceText         string `json:"paceText,omitempty"`
	IsUntouched      bool   `json:"isUntouched,omitempty"`
}

type QuotaSessionPayload struct {
	ModelName          string   `json:"modelName,omitempty"`
	WorkspaceName      string   `json:"workspaceName,omitempty"`
	ContextUsedPercent *float64 `json:"contextUsedPercent,omitempty"`
	TotalCostUSD       *float64 `json:"totalCostUSD,omitempty"`
	UpdatedAt          string   `json:"updatedAt,omitempty"`
}

type QuotaProviderSnapshot struct {
	Provider      string               `json:"provider"`
	Status        string               `json:"status"`
	SourceLabel   string               `json:"sourceLabel"`
	PlanLabel     string               `json:"planLabel,omitempty"`
	StatusMessage string               `json:"statusMessage,omitempty"`
	FetchedAt     time.Time            `json:"fetchedAt"`
	Windows       []QuotaWindowPayload `json:"windows"`
	ActiveSession *QuotaSessionPayload `json:"activeSession,omitempty"`
}

type QuotaAlertEventPayload struct {
	ID       string `json:"id"`
	Kind     string `json:"kind"`
	Provider string `json:"provider"`
	Title    string `json:"title"`
	Body     string `json:"body"`
}

type QuotaBarPayload struct {
	GeneratedAt time.Time                `json:"generatedAt"`
	Claude      *QuotaProviderSnapshot   `json:"claude,omitempty"`
	Antigravity *QuotaProviderSnapshot   `json:"antigravity,omitempty"`
	Alerts      []QuotaAlertEventPayload `json:"alerts,omitempty"`
}

type HistoryPoint struct {
	TS        int64   `json:"ts"`
	CPU       float64 `json:"cpu"`
	GPU       float64 `json:"gpu"`
	RAM       float64 `json:"ram"`
	CPUTempC  float64 `json:"cpuTempC"`
	GPUTempC  float64 `json:"gpuTempC"`
	MaxFanRPM int     `json:"maxFanRpm"`
}

type FanCommand struct {
	ID        string    `json:"id"`
	Action    string    `json:"action"` // "auto" | "curve" | "turbo"
	FanID     int       `json:"fanId"`  // -1 = all fans, 0..9 = specific fan
	CreatedAt time.Time `json:"createdAt"`
}

type PersistedState struct {
	Vitals           *VitalsSnapshot  `json:"vitals,omitempty"`
	VitalsReceived   time.Time        `json:"vitalsReceived,omitempty"`
	QuotaBar         *QuotaBarPayload `json:"quotabar,omitempty"`
	QuotaBarReceived time.Time        `json:"quotabarReceived,omitempty"`
	History          []HistoryPoint   `json:"history,omitempty"`
}

type StateResponse struct {
	Vitals              *VitalsSnapshot  `json:"vitals,omitempty"`
	VitalsAgeSeconds    *int64           `json:"vitalsAgeSeconds,omitempty"`
	QuotaBar            *QuotaBarPayload `json:"quotabar,omitempty"`
	QuotaBarAgeSeconds  *int64           `json:"quotabarAgeSeconds,omitempty"`
	History             []HistoryPoint   `json:"history"`
	FanControlAvailable bool             `json:"fanControlAvailable"`
	PendingCommand      *FanCommand      `json:"pendingCommand,omitempty"`
	NtfyConfigured      bool             `json:"ntfyConfigured"`
	ServerTime          time.Time        `json:"serverTime"`
}

type RelayServer struct {
	mu           sync.RWMutex
	ingestToken  string
	controlToken string
	statePath    string
	alerts       *AlertEngine

	state          PersistedState
	pendingCommand *FanCommand
	lastHistoryTS  int64
	lastSave       time.Time

	subMu       sync.Mutex
	subscribers map[chan []byte]struct{}
}

const (
	maxHistoryPoints = 720 // 1 point per 10s = 2h high-res rolling history
	maxBodyBytes     = 256 * 1024
)

func NewRelayServer(ingestToken, controlToken, statePath string, alerts *AlertEngine) *RelayServer {
	s := &RelayServer{
		ingestToken:  ingestToken,
		controlToken: controlToken,
		statePath:    statePath,
		alerts:       alerts,
		subscribers:  make(map[chan []byte]struct{}),
	}
	s.loadState()
	return s
}

func (s *RelayServer) loadState() {
	if s.statePath == "" {
		return
	}
	raw, err := os.ReadFile(s.statePath)
	if err != nil {
		return
	}
	var loaded PersistedState
	if err := json.Unmarshal(raw, &loaded); err == nil {
		s.state = loaded
		if n := len(loaded.History); n > 0 {
			s.lastHistoryTS = loaded.History[n-1].TS
		}
	}
}

func (s *RelayServer) saveStateLocked(force bool) {
	if s.statePath == "" {
		return
	}
	now := time.Now()
	if !force && now.Sub(s.lastSave) < 30*time.Second {
		return
	}
	data, err := json.Marshal(s.state)
	if err != nil {
		return
	}
	if err := os.MkdirAll(filepath.Dir(s.statePath), 0o700); err != nil {
		return
	}
	tmp := s.statePath + ".tmp"
	if err := os.WriteFile(tmp, data, 0o600); err != nil {
		return
	}
	if err := os.Rename(tmp, s.statePath); err == nil {
		s.lastSave = now
	}
}

func (s *RelayServer) snapshotResponse() StateResponse {
	s.mu.RLock()
	defer s.mu.RUnlock()

	now := time.Now().UTC()
	resp := StateResponse{
		Vitals:         s.state.Vitals,
		QuotaBar:       s.state.QuotaBar,
		History:        append([]HistoryPoint(nil), s.state.History...),
		PendingCommand: s.pendingCommand,
		NtfyConfigured: s.alerts != nil && s.alerts.IsConfigured(),
		ServerTime:     now,
	}
	if resp.History == nil {
		resp.History = []HistoryPoint{}
	}
	if !s.state.VitalsReceived.IsZero() {
		age := int64(now.Sub(s.state.VitalsReceived).Seconds())
		if age < 0 {
			age = 0
		}
		resp.VitalsAgeSeconds = &age
	}
	if !s.state.QuotaBarReceived.IsZero() {
		age := int64(now.Sub(s.state.QuotaBarReceived).Seconds())
		if age < 0 {
			age = 0
		}
		resp.QuotaBarAgeSeconds = &age
	}
	resp.FanControlAvailable = s.controlToken != "" && s.state.Vitals != nil && s.state.Vitals.RemoteControlEnabled
	return resp
}

func (s *RelayServer) broadcastState() {
	payload, err := json.Marshal(s.snapshotResponse())
	if err != nil {
		return
	}
	s.subMu.Lock()
	defer s.subMu.Unlock()
	for ch := range s.subscribers {
		select {
		case ch <- payload:
		default:
			// Drop frame for slow client; next tick catches up cleanly.
		}
	}
}

func bearerMatch(r *http.Request, expected string) bool {
	if expected == "" {
		return false
	}
	hdr := r.Header.Get("Authorization")
	const prefix = "Bearer "
	if !strings.HasPrefix(hdr, prefix) {
		return false
	}
	got := strings.TrimSpace(hdr[len(prefix):])
	return subtle.ConstantTimeCompare([]byte(got), []byte(expected)) == 1
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

func withSecurityHeaders(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("X-Content-Type-Options", "nosniff")
		w.Header().Set("Referrer-Policy", "no-referrer")
		w.Header().Set("X-Frame-Options", "DENY")
		w.Header().Set("Content-Security-Policy", "default-src 'self'; style-src 'self'; script-src 'self'; img-src 'self' data:; connect-src 'self'; frame-ancestors 'none'")
		next.ServeHTTP(w, r)
	})
}

func (s *RelayServer) Routes() http.Handler {
	mux := http.NewServeMux()

	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, r *http.Request) {
		writeJSON(w, http.StatusOK, map[string]bool{"ok": true})
	})

	mux.HandleFunc("POST /api/ingest/vitals", s.handleIngestVitals)
	mux.HandleFunc("POST /api/ingest/quotabar", s.handleIngestQuotaBar)
	mux.HandleFunc("GET /api/state", s.handleGetState)
	mux.HandleFunc("GET /api/events", s.handleSSE)
	mux.HandleFunc("POST /api/fan-command", s.handleFanCommand)
	mux.HandleFunc("POST /api/test-alert", s.handleTestAlert)

	webSub, err := fs.Sub(webFS, "web")
	if err != nil {
		log.Fatalf("embed web fs: %v", err)
	}
	fileServer := http.FileServer(http.FS(webSub))
	mux.Handle("/", fileServer)

	return withSecurityHeaders(mux)
}

func (s *RelayServer) handleIngestVitals(w http.ResponseWriter, r *http.Request) {
	if !bearerMatch(r, s.ingestToken) {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "unauthorized"})
		return
	}
	r.Body = http.MaxBytesReader(w, r.Body, maxBodyBytes)
	var snap VitalsSnapshot
	if err := json.NewDecoder(r.Body).Decode(&snap); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid json"})
		return
	}
	now := time.Now().UTC()
	if snap.SentAt.IsZero() {
		snap.SentAt = now
	}

	var cmdToDeliver *FanCommand
	s.mu.Lock()
	s.state.Vitals = &snap
	s.state.VitalsReceived = now

	nowUnix := now.Unix()
	if nowUnix-s.lastHistoryTS >= 10 {
		maxRPM := 0
		for _, f := range snap.Fans {
			if f.RPM > maxRPM {
				maxRPM = f.RPM
			}
		}
		s.state.History = append(s.state.History, HistoryPoint{
			TS:        nowUnix,
			CPU:       snap.CPU.Total,
			GPU:       snap.GPU.Utilization,
			RAM:       snap.RAM.Percent,
			CPUTempC:  snap.CPU.TempC,
			GPUTempC:  snap.GPU.TempC,
			MaxFanRPM: maxRPM,
		})
		if len(s.state.History) > maxHistoryPoints {
			s.state.History = s.state.History[len(s.state.History)-maxHistoryPoints:]
		}
		s.lastHistoryTS = nowUnix
	}

	if snap.RemoteControlEnabled && s.pendingCommand != nil {
		// Expire queued commands older than 60s so stale actions never fire after wake.
		if now.Sub(s.pendingCommand.CreatedAt) <= 60*time.Second {
			cmdCopy := *s.pendingCommand
			cmdToDeliver = &cmdCopy
		}
		s.pendingCommand = nil
	}
	s.saveStateLocked(false)
	s.mu.Unlock()

	if s.alerts != nil {
		go s.alerts.EvaluateVitals(context.Background(), snap)
	}
	s.broadcastState()

	writeJSON(w, http.StatusOK, map[string]any{
		"ok":      true,
		"command": cmdToDeliver,
	})
}

func (s *RelayServer) handleIngestQuotaBar(w http.ResponseWriter, r *http.Request) {
	if !bearerMatch(r, s.ingestToken) {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "unauthorized"})
		return
	}
	r.Body = http.MaxBytesReader(w, r.Body, maxBodyBytes)
	var payload QuotaBarPayload
	if err := json.NewDecoder(r.Body).Decode(&payload); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid json"})
		return
	}
	now := time.Now().UTC()
	if payload.GeneratedAt.IsZero() {
		payload.GeneratedAt = now
	}

	s.mu.Lock()
	s.state.QuotaBar = &payload
	s.state.QuotaBarReceived = now
	s.saveStateLocked(true)
	s.mu.Unlock()

	if s.alerts != nil {
		go s.alerts.EvaluateQuotaBar(context.Background(), payload)
	}
	s.broadcastState()

	writeJSON(w, http.StatusOK, map[string]bool{"ok": true})
}

func (s *RelayServer) handleGetState(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, http.StatusOK, s.snapshotResponse())
}

func (s *RelayServer) handleSSE(w http.ResponseWriter, r *http.Request) {
	flusher, ok := w.(http.Flusher)
	if !ok {
		http.Error(w, "streaming unsupported", http.StatusInternalServerError)
		return
	}

	w.Header().Set("Content-Type", "text/event-stream; charset=utf-8")
	w.Header().Set("Cache-Control", "no-cache, no-store")
	w.Header().Set("Connection", "keep-alive")
	w.Header().Set("X-Accel-Buffering", "no")

	ch := make(chan []byte, 4)
	s.subMu.Lock()
	s.subscribers[ch] = struct{}{}
	s.subMu.Unlock()
	defer func() {
		s.subMu.Lock()
		delete(s.subscribers, ch)
		s.subMu.Unlock()
		close(ch)
	}()

	// Send initial snapshot immediately.
	if initial, err := json.Marshal(s.snapshotResponse()); err == nil {
		_, _ = w.Write([]byte("event: state\ndata: "))
		_, _ = w.Write(initial)
		_, _ = w.Write([]byte("\n\n"))
		flusher.Flush()
	}

	heartbeat := time.NewTicker(20 * time.Second)
	defer heartbeat.Stop()

	for {
		select {
		case <-r.Context().Done():
			return
		case msg := <-ch:
			_, _ = w.Write([]byte("event: state\ndata: "))
			_, _ = w.Write(msg)
			_, _ = w.Write([]byte("\n\n"))
			flusher.Flush()
		case <-heartbeat.C:
			_, _ = w.Write([]byte(": ping\n\n"))
			flusher.Flush()
		}
	}
}

func (s *RelayServer) handleFanCommand(w http.ResponseWriter, r *http.Request) {
	if s.controlToken == "" {
		writeJSON(w, http.StatusForbidden, map[string]string{"error": "remote fan control token is not configured on relay"})
		return
	}
	if !bearerMatch(r, s.controlToken) {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "invalid control token"})
		return
	}
	r.Body = http.MaxBytesReader(w, r.Body, 4096)
	var req struct {
		Action string `json:"action"`
		FanID  *int   `json:"fanId"`
	}
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil && !errors.Is(err, io.EOF) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid json"})
		return
	}
	action := strings.ToLower(strings.TrimSpace(req.Action))
	switch action {
	case "auto", "curve", "turbo":
	default:
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "action must be auto, curve, or turbo"})
		return
	}
	fanID := -1
	if req.FanID != nil {
		if *req.FanID < -1 || *req.FanID > 9 {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "fanId out of range"})
			return
		}
		fanID = *req.FanID
	}

	s.mu.Lock()
	if s.state.Vitals == nil || !s.state.Vitals.RemoteControlEnabled {
		s.mu.Unlock()
		writeJSON(w, http.StatusConflict, map[string]string{"error": "enable 'Allow remote fan control' in Vitals Settings on your Mac first"})
		return
	}
	cmd := FanCommand{
		ID:        randomID(),
		Action:    action,
		FanID:     fanID,
		CreatedAt: time.Now().UTC(),
	}
	s.pendingCommand = &cmd
	s.mu.Unlock()

	s.broadcastState()
	writeJSON(w, http.StatusAccepted, map[string]any{"ok": true, "command": cmd})
}

func (s *RelayServer) handleTestAlert(w http.ResponseWriter, r *http.Request) {
	if s.controlToken == "" || !bearerMatch(r, s.controlToken) {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "invalid control token"})
		return
	}
	if s.alerts == nil || !s.alerts.IsConfigured() {
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"error": "ntfy is not configured"})
		return
	}
	s.mu.RLock()
	host := ""
	if s.state.Vitals != nil {
		host = s.state.Vitals.Host
	}
	s.mu.RUnlock()

	if err := s.alerts.SendTest(r.Context(), host); err != nil {
		writeJSON(w, http.StatusBadGateway, map[string]string{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, map[string]bool{"ok": true})
}

func randomID() string {
	var b [8]byte
	_, _ = rand.Read(b[:])
	return hex.EncodeToString(b[:])
}

func envFloat(key string, fallback float64) float64 {
	if v := strings.TrimSpace(os.Getenv(key)); v != "" {
		if f, err := strconv.ParseFloat(v, 64); err == nil {
			return f
		}
	}
	return fallback
}

func envInt(key string, fallback int) int {
	if v := strings.TrimSpace(os.Getenv(key)); v != "" {
		if i, err := strconv.Atoi(v); err == nil {
			return i
		}
	}
	return fallback
}

func main() {
	listenAddr := os.Getenv("LISTEN_ADDR")
	if listenAddr == "" {
		listenAddr = ":8787"
	}
	ingestToken := strings.TrimSpace(os.Getenv("VITALS_INGEST_TOKEN"))
	if ingestToken == "" {
		log.Fatal("VITALS_INGEST_TOKEN must be set")
	}
	controlToken := strings.TrimSpace(os.Getenv("VITALS_CONTROL_TOKEN"))
	statePath := os.Getenv("STATE_PATH")
	if statePath == "" {
		statePath = "/data/state.json"
	}

	dashboardURL := strings.TrimSpace(os.Getenv("RELAY_PUBLIC_URL"))
	if dashboardURL == "" {
		if ntfyBase := strings.TrimSpace(os.Getenv("NTFY_BASE_URL")); ntfyBase != "" {
			dashboardURL = strings.TrimSuffix(strings.TrimRight(ntfyBase, "/"), ":8443")
		}
	}

	alertCfg := AlertConfig{
		NtfyURL:             os.Getenv("NTFY_INTERNAL_URL"),
		NtfyTopic:           os.Getenv("NTFY_TOPIC"),
		NtfyToken:           os.Getenv("NTFY_TOKEN"),
		DashboardURL:        dashboardURL,
		OverheatTempC:       envFloat("OVERHEAT_TEMP_C", 90),
		OverheatDuration:    time.Duration(envInt("OVERHEAT_DURATION_SEC", 30)) * time.Second,
		RAMCriticalDuration: time.Duration(envInt("RAM_CRITICAL_DURATION_SEC", 30)) * time.Second,
		LowBatteryPercent:   envInt("LOW_BATTERY_PERCENT", 15),
		QuotaLowPercent:     envInt("QUOTA_LOW_PERCENT", 20),
		Cooldown:            time.Duration(envInt("ALERT_COOLDOWN_SEC", 900)) * time.Second,
	}

	alerts := NewAlertEngine(alertCfg, nil)
	server := NewRelayServer(ingestToken, controlToken, statePath, alerts)

	httpServer := &http.Server{
		Addr:              listenAddr,
		Handler:           server.Routes(),
		ReadHeaderTimeout: 10 * time.Second,
	}

	log.Printf("vitals-relay listening on %s (ntfy configured=%v, fan control token=%v)",
		listenAddr, alerts.IsConfigured(), controlToken != "")
	log.Fatal(httpServer.ListenAndServe())
}
