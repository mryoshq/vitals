(() => {
  const TOKEN_KEY = "vitals_relay_control_token";
  const CACHE_KEY = "vitals_relay_cached_state_v1";

  const el = {
    hostName: document.getElementById("host-name"),
    statusDot: document.getElementById("status-dot"),
    statusText: document.getElementById("status-text"),
    offlineBanner: document.getElementById("offline-banner"),
    offlineTitle: document.getElementById("offline-title"),
    offlineSub: document.getElementById("offline-sub"),
    thermalPeak: document.getElementById("thermal-peak"),
    mTemps: document.getElementById("m-temps"),
    mGpu: document.getElementById("m-gpu"),
    mGpuSub: document.getElementById("m-gpu-sub"),
    mCpu: document.getElementById("m-cpu"),
    mCpuSub: document.getElementById("m-cpu-sub"),
    mRam: document.getElementById("m-ram"),
    mRamSub: document.getElementById("m-ram-sub"),
    sparkGrid: document.getElementById("spark-grid"),
    sparkTempArea: document.getElementById("spark-temp-area"),
    sparkTempLine: document.getElementById("spark-temp-line"),
    sparkCpuLine: document.getElementById("spark-cpu-line"),
    sparkWindow: document.getElementById("spark-window"),
    fanList: document.getElementById("fan-list"),
    fanBadge: document.getElementById("fan-status-badge"),
    fanNote: document.getElementById("fan-command-note"),
    presetButtons: Array.from(document.querySelectorAll(".preset-btn")),
    quotaAge: document.getElementById("quota-age"),
    quotaContent: document.getElementById("quota-content"),
    procList: document.getElementById("proc-list"),
    procTabs: Array.from(document.querySelectorAll(".proc-tab")),
    mBattery: document.getElementById("m-battery"),
    mBatterySub: document.getElementById("m-battery-sub"),
    mDisk: document.getElementById("m-disk"),
    mDiskSub: document.getElementById("m-disk-sub"),
    mNet: document.getElementById("m-net"),
    mNetSub: document.getElementById("m-net-sub"),
    ntfyStatus: document.getElementById("ntfy-status"),
    announcer: document.getElementById("announcer"),
    openControls: document.getElementById("open-controls"),
    closeControls: document.getElementById("close-controls"),
    dialog: document.getElementById("controls-dialog"),
    tokenForm: document.getElementById("token-form"),
    tokenInput: document.getElementById("control-token-input"),
    clearTokenBtn: document.getElementById("clear-token-btn"),
    sendTestAlert: document.getElementById("send-test-alert"),
    modalFeedback: document.getElementById("modal-feedback"),
  };

  let latestState = null;
  let activeProcTab = "cpu";
  let eventSource = null;
  let reconnectTimer = null;

  function saveCachedState(state) {
    try {
      localStorage.setItem(CACHE_KEY, JSON.stringify({ savedAt: Date.now(), state }));
    } catch {
      // Ignore quota/private-mode storage errors.
    }
  }

  function loadCachedState() {
    try {
      const raw = localStorage.getItem(CACHE_KEY);
      if (!raw) return null;
      return JSON.parse(raw);
    } catch {
      return null;
    }
  }

  function setOfflineBanner(visible, savedAtMs = null) {
    if (!el.offlineBanner) return;
    el.offlineBanner.hidden = !visible;
    if (visible) {
      el.offlineTitle.textContent = "Mac asleep or unreachable";
      if (savedAtMs) {
        const ageSec = Math.max(0, Math.round((Date.now() - savedAtMs) / 1000));
        el.offlineSub.textContent = `Showing last saved snapshot (${formatAge(ageSec)}). Reconnects automatically when Mac wakes.`;
      } else {
        el.offlineSub.textContent = "Waiting for your Mac to wake on Tailscale.";
      }
    }
  }

  function getControlToken() {
    try {
      return localStorage.getItem(TOKEN_KEY) || "";
    } catch {
      return "";
    }
  }

  function setControlToken(val) {
    try {
      if (val) localStorage.setItem(TOKEN_KEY, val);
      else localStorage.removeItem(TOKEN_KEY);
    } catch {
      // Ignore storage errors in restricted contexts.
    }
  }

  function announce(text) {
    el.announcer.textContent = "";
    requestAnimationFrame(() => {
      el.announcer.textContent = text;
    });
  }

  function formatAge(seconds) {
    if (seconds == null || !Number.isFinite(seconds)) return "No data yet";
    if (seconds < 10) return "Live";
    if (seconds < 60) return `${Math.round(seconds)}s ago`;
    const m = Math.floor(seconds / 60);
    if (m < 60) return `${m}m ago`;
    const h = Math.floor(m / 60);
    return `${h}h ${m % 60}m ago`;
  }

  function formatRate(bps) {
    if (!Number.isFinite(bps) || bps < 1024) return "0 KB/s";
    if (bps < 1024 * 1024) return `${Math.round(bps / 1024)} KB/s`;
    if (bps < 1024 * 1024 * 1024) return `${(bps / (1024 * 1024)).toFixed(1)} MB/s`;
    return `${(bps / (1024 * 1024 * 1024)).toFixed(2)} GB/s`;
  }

  function toneClassForTemp(tempC) {
    if (tempC >= 88) return "tone-crit";
    if (tempC >= 75) return "tone-warn";
    return "";
  }

  function toneClassForLoad(pct) {
    if (pct >= 90) return "tone-crit";
    if (pct >= 75) return "tone-warn";
    return "";
  }

  function toneClassForQuota(remPct) {
    if (remPct <= 20) return "tone-crit";
    if (remPct <= 50) return "tone-warn";
    return "tone-ok";
  }

  function setMetricTone(node, tone) {
    node.classList.remove("tone-warn", "tone-crit", "tone-ok");
    if (tone) node.classList.add(tone);
  }

  function renderSparkline(history) {
    if (!Array.isArray(history) || history.length < 2) {
      el.sparkTempLine.setAttribute("d", "");
      el.sparkTempArea.setAttribute("d", "");
      el.sparkCpuLine.setAttribute("d", "");
      el.sparkWindow.textContent = "Collecting samples";
      return;
    }

    const points = history.slice(-180); // last 30 min at 10s cadence
    const w = 360;
    const h = 76;
    const padY = 6;
    const usableH = h - padY * 2;
    const stepX = w / Math.max(1, points.length - 1);

    // Subtle reference grid at 50C and 90C
    const yForTemp = (t) => {
      const norm = Math.max(0, Math.min(1, (t - 25) / 80)); // 25C..105C
      return h - padY - norm * usableH;
    };
    const yForPct = (p) => {
      const norm = Math.max(0, Math.min(1, p / 100));
      return h - padY - norm * usableH;
    };

    el.sparkGrid.innerHTML = `<line x1="0" y1="${yForTemp(50).toFixed(1)}" x2="${w}" y2="${yForTemp(50).toFixed(1)}"></line>` +
      `<line x1="0" y1="${yForTemp(90).toFixed(1)}" x2="${w}" y2="${yForTemp(90).toFixed(1)}"></line>`;

    let tempD = "";
    let cpuD = "";
    points.forEach((pt, idx) => {
      const x = (idx * stepX).toFixed(1);
      const ty = yForTemp(pt.cpuTempC || pt.gpuTempC || 35).toFixed(1);
      const cy = yForPct(pt.cpu || 0).toFixed(1);
      tempD += (idx === 0 ? `M${x} ${ty}` : ` L${x} ${ty}`);
      cpuD += (idx === 0 ? `M${x} ${cy}` : ` L${x} ${cy}`);
    });

    el.sparkTempLine.setAttribute("d", tempD);
    el.sparkTempArea.setAttribute("d", `${tempD} L${w} ${h} L0 ${h} Z`);
    el.sparkCpuLine.setAttribute("d", cpuD);

    const spanSec = Math.max(0, points[points.length - 1].ts - points[0].ts);
    const spanMin = Math.max(1, Math.round(spanSec / 60));
    el.sparkWindow.textContent = `Last ${spanMin}m`;
  }

  function renderFans(vitals, state) {
    const fans = (vitals && Array.isArray(vitals.fans)) ? vitals.fans : [];
    const hasToken = Boolean(getControlToken());
    const armed = Boolean(state.fanControlAvailable);

    el.fanBadge.classList.toggle("is-armed", armed);
    if (!vitals) {
      el.fanBadge.textContent = "Waiting";
    } else if (!vitals.remoteControlEnabled) {
      el.fanBadge.textContent = "Read-only on Mac";
    } else if (!armed) {
      el.fanBadge.textContent = "Token unset on server";
    } else if (!hasToken) {
      el.fanBadge.textContent = "Locked";
    } else {
      el.fanBadge.textContent = "Armed";
    }

    if (fans.length === 0) {
      el.fanList.innerHTML = `<p class="empty-note">No fan sensors reported yet.</p>`;
    } else {
      el.fanList.innerHTML = "";
      for (const fan of fans) {
        const max = Math.max(1, fan.maxRpm || 5500);
        const pct = Math.max(0, Math.min(100, Math.round((fan.rpm / max) * 100)));
        const row = document.createElement("div");
        row.className = "fan-row";

        const meta = document.createElement("div");
        meta.className = "fan-meta";

        const left = document.createElement("span");
        left.textContent = fan.name || `Fan ${fan.id}`;
        const modeTag = document.createElement("span");
        modeTag.className = "fan-mode-tag";
        if (fan.mode === "curve" && fan.curveStartC && fan.curveMaxC) {
          modeTag.textContent = `  Curve (${Math.round(fan.curveStartC)}°–${Math.round(fan.curveMaxC)}°)`;
        } else if (fan.mode) {
          modeTag.textContent = `  ${fan.mode.charAt(0).toUpperCase()}${fan.mode.slice(1)}`;
        }
        left.appendChild(modeTag);

        const right = document.createElement("strong");
        right.textContent = `${fan.rpm} RPM (${pct}%)`;

        meta.append(left, right);

        const track = document.createElement("div");
        track.className = "bar-track";
        const fill = document.createElement("div");
        fill.className = `bar-fill ${pct >= 85 ? "tone-warn" : ""}`;
        fill.style.width = `${pct}%`;
        track.appendChild(fill);

        row.append(meta, track);
        el.fanList.appendChild(row);
      }
    }

    const activeMode = fans.length > 0 ? fans[0].mode : "";
    for (const btn of el.presetButtons) {
      const action = btn.dataset.action;
      btn.classList.toggle("is-active", activeMode === action);
      btn.setAttribute("aria-disabled", armed ? "false" : "true");
    }

    if (state.pendingCommand) {
      el.fanNote.textContent = `Queued "${state.pendingCommand.action}" — applying on next Mac heartbeat...`;
    } else if (!armed) {
      el.fanNote.textContent = "To switch fan presets remotely, enable Allow remote fan control in Vitals Settings on your Mac.";
    } else if (!hasToken) {
      el.fanNote.textContent = "Open Controls to save your Control Token before sending fan commands.";
    } else {
      el.fanNote.textContent = "";
    }
  }

  function renderQuotaBar(quotabar, ageSec) {
    el.quotaAge.textContent = quotabar ? formatAge(ageSec) : "Not linked";
    if (!quotabar || (!quotabar.claude && !quotabar.antigravity)) {
      el.quotaContent.innerHTML = `<p class="empty-note">Configure the same Relay URL and Ingest Token in QuotaBar Settings to stream Claude and Antigravity limits here.</p>`;
      return;
    }

    el.quotaContent.innerHTML = "";
    const providers = [
      { title: "Claude", data: quotabar.claude },
      { title: "Antigravity", data: quotabar.antigravity },
    ];

    for (const item of providers) {
      if (!item.data) continue;
      const card = document.createElement("article");
      card.className = "quota-card";

      const head = document.createElement("div");
      head.className = "quota-card-head";
      const h3 = document.createElement("h3");
      h3.textContent = item.title;
      const src = document.createElement("span");
      src.className = "subtle-metric";
      src.textContent = item.data.sourceLabel || item.data.status;
      head.append(h3, src);
      card.appendChild(head);

      const windows = Array.isArray(item.data.windows) ? item.data.windows : [];
      if (windows.length === 0) {
        const note = document.createElement("p");
        note.className = "metric-sub";
        note.textContent = item.data.statusMessage || "Awaiting snapshot";
        card.appendChild(note);
      } else {
        for (const w of windows) {
          const wrap = document.createElement("div");
          wrap.className = "quota-window";

          const row = document.createElement("div");
          row.className = "quota-window-row";
          const label = document.createElement("span");
          label.textContent = w.label;
          const pct = document.createElement("strong");
          const rem = Math.max(0, Math.min(100, w.remainingPercent));
          pct.textContent = `${rem}% left`;
          const tone = toneClassForQuota(rem);
          pct.className = tone;
          row.append(label, pct);

          const track = document.createElement("div");
          track.className = "bar-track";
          const fill = document.createElement("div");
          fill.className = `bar-fill ${tone === "tone-ok" ? "" : tone}`;
          fill.style.width = `${rem}%`;
          track.appendChild(fill);

          const sub = document.createElement("span");
          sub.className = "metric-sub";
          sub.textContent = w.paceText ? `${w.countdownText} · ${w.paceText}` : (w.countdownText || "");

          wrap.append(row, track, sub);
          card.appendChild(wrap);
        }
      }

      if (item.data.activeSession && (item.data.activeSession.modelName || item.data.activeSession.workspaceName)) {
        const s = item.data.activeSession;
        const strip = document.createElement("div");
        strip.className = "session-strip";

        const left = document.createElement("span");
        left.className = "session-model";
        left.textContent = [s.modelName, s.workspaceName].filter(Boolean).join(" · ");

        const parts = [];
        if (typeof s.contextUsedPercent === "number" && Number.isFinite(s.contextUsedPercent)) {
          parts.push(`${Math.round(s.contextUsedPercent)}% ctx`);
        }
        if (typeof s.totalCostUSD === "number" && Number.isFinite(s.totalCostUSD) && s.totalCostUSD > 0) {
          parts.push(`$${s.totalCostUSD.toFixed(2)}`);
        }
        const right = document.createElement("span");
        right.className = "session-meta";
        right.textContent = parts.join(" · ") || "Active session";

        strip.append(left, right);
        card.appendChild(strip);
      }

      el.quotaContent.appendChild(card);
    }
  }

  function renderTopProcesses(vitals) {
    if (!el.procList) return;
    const list = vitals
      ? (activeProcTab === "ram" ? vitals.topRam : vitals.topCpu)
      : null;

    if (!Array.isArray(list) || list.length === 0) {
      el.procList.innerHTML = `<p class="empty-note">Waiting for ${activeProcTab.toUpperCase()} process breakdown from Vitals.</p>`;
      return;
    }

    el.procList.innerHTML = "";
    for (const p of list.slice(0, 5)) {
      const row = document.createElement("div");
      row.className = "proc-row";

      const name = document.createElement("span");
      name.className = "proc-name";
      name.textContent = p.name || `PID ${p.pid}`;

      const val = document.createElement("span");
      val.className = "proc-val";
      if (activeProcTab === "ram") {
        const mb = Number(p.memMB || 0);
        val.textContent = mb >= 1024 ? `${(mb / 1024).toFixed(2)} GB` : `${Math.round(mb)} MB`;
      } else {
        const pct = Number(p.cpuPercent || 0);
        val.textContent = `${pct.toFixed(pct >= 10 ? 0 : 1)}%`;
        if (pct >= 80) val.classList.add("tone-warn");
      }

      row.append(name, val);
      el.procList.appendChild(row);
    }
  }

  function render(state) {
    latestState = state;
    const v = state.vitals;
    const age = state.vitalsAgeSeconds;

    el.ntfyStatus.textContent = state.ntfyConfigured ? "Private ntfy: Ready" : "Private ntfy: Unconfigured";

    if (!v) {
      el.hostName.textContent = "Vitals";
      el.statusDot.className = "status-dot";
      el.statusText.textContent = "Waiting for first Mac push";
      renderFans(null, state);
      renderQuotaBar(state.quotabar, state.quotabarAgeSeconds);
      return;
    }

    el.hostName.textContent = v.host || "Mac";
    if (age != null && age <= 20) {
      el.statusDot.className = "status-dot is-live";
      el.statusText.textContent = age < 8 ? "Live" : `Live (${age}s ago)`;
    } else if (age != null && age <= 180) {
      el.statusDot.className = "status-dot is-stale";
      el.statusText.textContent = `Idle (${formatAge(age)})`;
    } else {
      el.statusDot.className = "status-dot is-offline";
      el.statusText.textContent = `Mac asleep (${formatAge(age)})`;
    }

    const cpuT = Math.round(v.cpu.tempC || 0);
    const gpuT = Math.round(v.gpu.tempC || 0);
    const peakT = Math.max(cpuT, gpuT);
    el.mTemps.textContent = `${cpuT > 0 ? cpuT + "°" : "--"} / ${gpuT > 0 ? gpuT + "°" : "--"}`;
    setMetricTone(el.mTemps, toneClassForTemp(peakT));
    el.thermalPeak.textContent = peakT > 0 ? `Peak ${peakT}°C` : "--";

    const gpuPct = Math.round(v.gpu.utilization || 0);
    el.mGpu.textContent = `${gpuPct}%`;
    setMetricTone(el.mGpu, toneClassForLoad(gpuPct));
    el.mGpuSub.textContent = v.gpu.powerW > 0 ? `${v.gpu.powerW.toFixed(1)} W` : "Apple Silicon";

    const cpuPct = Math.round(v.cpu.total || 0);
    el.mCpu.textContent = `${cpuPct}%`;
    setMetricTone(el.mCpu, toneClassForLoad(cpuPct));
    el.mCpuSub.textContent = `U ${Math.round(v.cpu.user || 0)}% · S ${Math.round(v.cpu.system || 0)}%`;

    const ramPct = Math.round(v.ram.percent || 0);
    el.mRam.textContent = `${ramPct}%`;
    setMetricTone(el.mRam, v.ram.pressure === "critical" ? "tone-crit" : toneClassForLoad(ramPct));
    el.mRamSub.textContent = `${(v.ram.usedGB || 0).toFixed(1)}/${(v.ram.totalGB || 0).toFixed(0)} GB (${v.ram.pressure || "normal"})`;

    if (v.battery && v.battery.present) {
      el.mBattery.textContent = `${v.battery.percent}%`;
      setMetricTone(el.mBattery, !v.battery.charging && v.battery.percent <= 15 ? "tone-crit" : "");
      const stateLabel = v.battery.charging ? "Charging" : "Battery";
      el.mBatterySub.textContent = `${stateLabel} · ${Math.abs(v.battery.watts || 0).toFixed(1)} W`;
    } else {
      el.mBattery.textContent = "AC";
      el.mBatterySub.textContent = "Desktop / Plugged in";
    }

    el.mDisk.textContent = `${(v.disk.freeGB || 0).toFixed(0)} GB`;
    el.mDiskSub.textContent = `${Math.round(v.disk.usedPercent || 0)}% used`;

    el.mNet.textContent = `↓ ${formatRate(v.network.downBps || 0)}`;
    el.mNetSub.textContent = `↑ ${formatRate(v.network.upBps || 0)}`;

    renderSparkline(state.history);
    renderFans(v, state);
    renderQuotaBar(state.quotabar, state.quotabarAgeSeconds);
    renderTopProcesses(v);
  }

  async function sendFanCommand(action) {
    if (!latestState || !latestState.fanControlAvailable) {
      el.fanNote.textContent = "Remote fan control is disabled on your Mac (enable in Vitals Settings -> Relay).";
      announce(el.fanNote.textContent);
      return;
    }
    const token = getControlToken();
    if (!token) {
      openControlsDialog("Enter your Control Token to send fan presets.");
      return;
    }

    try {
      const res = await fetch("/api/fan-command", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Authorization": `Bearer ${token}`,
        },
        body: JSON.stringify({ action, fanId: -1 }),
      });
      const data = await res.json().catch(() => ({}));
      if (!res.ok) {
        const msg = data.error || `Command failed (HTTP ${res.status})`;
        el.fanNote.textContent = msg;
        announce(msg);
        if (res.status === 401) openControlsDialog("Control Token was rejected. Check VITALS_CONTROL_TOKEN.");
        return;
      }
      el.fanNote.textContent = `Queued "${action}" preset for all fans.`;
      announce(el.fanNote.textContent);
    } catch {
      el.fanNote.textContent = "Could not reach relay over Tailscale.";
      announce(el.fanNote.textContent);
    }
  }

  function openControlsDialog(message = "") {
    el.tokenInput.value = getControlToken();
    el.modalFeedback.textContent = message;
    el.dialog.showModal();
  }

  el.openControls.addEventListener("click", () => openControlsDialog());
  el.closeControls.addEventListener("click", () => el.dialog.close("cancel"));
  el.dialog.addEventListener("close", () => {
    if (el.dialog.returnValue === "save") {
      setControlToken(el.tokenInput.value.trim());
      if (latestState) render(latestState);
      announce("Control token saved locally.");
    }
    el.dialog.returnValue = "";
  });

  el.clearTokenBtn.addEventListener("click", () => {
    el.tokenInput.value = "";
    setControlToken("");
    el.modalFeedback.textContent = "Control token cleared from this browser.";
    if (latestState) render(latestState);
  });

  el.sendTestAlert.addEventListener("click", async () => {
    const token = el.tokenInput.value.trim() || getControlToken();
    if (!token) {
      el.modalFeedback.textContent = "Enter your Control Token first.";
      return;
    }
    setControlToken(token);
    el.modalFeedback.textContent = "Sending test alert to private ntfy...";
    try {
      const res = await fetch("/api/test-alert", {
        method: "POST",
        headers: { "Authorization": `Bearer ${token}` },
      });
      const data = await res.json().catch(() => ({}));
      if (!res.ok) {
        el.modalFeedback.textContent = data.error || `Failed (HTTP ${res.status})`;
        return;
      }
      el.modalFeedback.textContent = "Test alert sent to private ntfy.";
      announce("Test alert sent.");
    } catch {
      el.modalFeedback.textContent = "Could not reach relay.";
    }
  });

  // Safari light-dismiss fallback for <dialog closedby="any">
  if (!("closedBy" in HTMLDialogElement.prototype)) {
    const isOutside = (e, d) => {
      const r = d.getBoundingClientRect();
      return e.clientX < r.left || e.clientX > r.right || e.clientY < r.top || e.clientY > r.bottom;
    };
    let downOutside = false;
    el.dialog.addEventListener("pointerdown", (e) => { downOutside = isOutside(e, el.dialog); });
    el.dialog.addEventListener("pointerup", (e) => { if (downOutside && isOutside(e, el.dialog)) el.dialog.close(); });
  }

  for (const btn of el.presetButtons) {
    btn.addEventListener("click", () => sendFanCommand(btn.dataset.action));
  }

  for (const tab of el.procTabs) {
    tab.addEventListener("click", () => {
      activeProcTab = tab.dataset.procTab || "cpu";
      for (const t of el.procTabs) {
        const active = t === tab;
        t.classList.toggle("is-active", active);
        t.setAttribute("aria-selected", active ? "true" : "false");
      }
      if (latestState && latestState.vitals) {
        renderTopProcesses(latestState.vitals);
      }
    });
  }

  if ("serviceWorker" in navigator) {
    navigator.serviceWorker.register("/sw.js").catch(() => {});
  }

  function disconnectSSE() {
    if (reconnectTimer) {
      clearTimeout(reconnectTimer);
      reconnectTimer = null;
    }
    if (eventSource) {
      eventSource.close();
      eventSource = null;
    }
  }

  function connectSSE() {
    if (document.hidden) return;
    disconnectSSE();
    eventSource = new EventSource("/api/events");
    eventSource.addEventListener("state", (ev) => {
      try {
        const parsed = JSON.parse(ev.data);
        setOfflineBanner(false);
        saveCachedState(parsed);
        render(parsed);
      } catch {
        // Ignore malformed frame.
      }
    });
    eventSource.onerror = () => {
      disconnectSSE();
      const cached = loadCachedState();
      el.statusDot.className = "status-dot is-offline";
      el.statusText.textContent = "Mac asleep / offline";
      setOfflineBanner(true, cached ? cached.savedAt : null);
      if (!latestState && cached && cached.state) {
        render(cached.state);
      }
      if (!document.hidden) {
        reconnectTimer = setTimeout(connectSSE, 4000);
      }
    };
  }

  // Hydrate immediately from cached state while connecting over Tailscale.
  const initialCache = loadCachedState();
  if (initialCache && initialCache.state) {
    render(initialCache.state);
  }

  // Pause background network & redraw work when tab/PWA is hidden (zero battery/GPU drain).
  document.addEventListener("visibilitychange", () => {
    if (document.hidden) {
      disconnectSSE();
    } else {
      connectSSE();
    }
  });

  connectSSE();
})();
