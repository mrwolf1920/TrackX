(() => {
  const native = window.TrackXNative || null;

  const state = {
    mode: "wireless",
    autoPair: true,
    phoneCode: String(Math.floor(1000 + Math.random() * 9000)),
    sensitivity: 1.35,
    rotation: 0,
    lastGestureTime: 0,
    lastMoveSent: 0,
    connected: false,
    devices: new Map(),
    touches: new Map(),
    tapCandidate: null,
    lastTapTime: 0,
    isDragging: false,
    scrollAccumX: 0,
    scrollAccumY: 0,
    moveAccumX: 0,
    moveAccumY: 0,
    scrollVelX: 0,
    scrollVelY: 0,
    scrollMomentumRAF: null,
    pinchStartDist: null,
    pinchAccum: 0,
    twoFingerMode: null, // null | "scroll" | "pinch"
    twoFingerStartCenter: null,
    twoFingerStartDist: null,
    multiStartCenter: null,
    multiMaxFingers: 0,
    multiFired: false,
    spreadStartRadius: null,
  };

  const els = {
    connectTopbar: document.getElementById("connect-topbar"),
    screenConnect: document.getElementById("screen-connect"),
    screenTrackpad: document.getElementById("screen-trackpad"),
    phoneCode: document.getElementById("phone-code"),
    modeWireless: document.getElementById("mode-wireless"),
    modeUsb: document.getElementById("mode-usb"),
    statusTitle: document.getElementById("status-title"),
    statusSub: document.getElementById("status-sub"),
    deviceList: document.getElementById("device-list"),
    btnRescan: document.getElementById("btn-rescan"),
    manualIp: document.getElementById("manual-ip"),
    btnManualConnect: document.getElementById("btn-manual-connect"),
    connectedName: document.getElementById("connected-name"),
    connectedMode: document.getElementById("connected-mode"),
    connectedPing: document.getElementById("connected-ping"),
    btnSensitivity: document.getElementById("btn-sensitivity"),
    btnDisconnect: document.getElementById("btn-disconnect"),
    trackpadSurface: document.getElementById("trackpad-surface"),
    exitBtn: document.getElementById("exit-btn"),
    themeBtn: document.getElementById("theme-btn"),
    iconSun: document.getElementById("icon-sun"),
    iconMoon: document.getElementById("icon-moon"),
  };

  function setPhoneCode(code) {
    state.phoneCode = String(code);
    els.phoneCode.textContent = `PING ${state.phoneCode}`;
  }

  function showScreen(name) {
    const showPad = name === "trackpad";
    const shell = document.querySelector(".shell");
    if (shell) shell.classList.toggle("in-trackpad", showPad);
    els.screenConnect.classList.toggle("active", !showPad);
    els.screenTrackpad.classList.toggle("active", showPad);
    if (els.connectTopbar) {
      els.connectTopbar.style.display = showPad ? "none" : "flex";
    }
  }

  function setMode(mode) {
    state.mode = mode;
    els.modeWireless.classList.toggle("active", mode === "wireless");
    els.modeUsb.classList.toggle("active", mode === "usb");
    els.modeWireless.setAttribute("aria-selected", String(mode === "wireless"));
    els.modeUsb.setAttribute("aria-selected", String(mode === "usb"));

    if (mode === "usb") {
      els.statusTitle.textContent = "WAITING FOR USB TETHER LINK";
      els.statusSub.textContent = "Plug in cable and enable USB Tethering (or adb reverse tcp:47653 tcp:47653) for instant link.";
    } else {
      els.statusTitle.textContent = "AUTO-PAIRING VIA ENCRYPTED PING";
      els.statusSub.textContent = "Searching same Wi‑Fi, Personal Hotspot, or USB link. Keep TrackX running in your Mac menu bar.";
    }

    if (native && typeof native.setMode === "function") native.setMode(mode);
    renderDevices();
  }

  function escapeHtml(s) {
    return String(s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
  }

  function renderDevices() {
    els.deviceList.innerHTML = "";
    const list = Array.from(state.devices.values());

    if (list.length === 0) {
      const card = document.createElement("div");
      card.className = "tool-card";
      card.innerHTML = `
        <svg class="card-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round">
          <rect x="3" y="4" width="18" height="12" rx="2"></rect>
          <path d="M2 18h20"></path>
        </svg>
        <div class="card-text">
          <div class="card-title">${state.mode === "usb" ? "No USB Mac detected yet" : "Scanning for TrackX Macs…"}</div>
          <div class="card-desc">${state.mode === "usb" ? "Connect cable & open TrackX on Mac" : "Launch TrackX.app in your Mac menu bar"}</div>
        </div>
      `;
      els.deviceList.appendChild(card);
      return;
    }

    for (const dev of list) {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "tool-card";
      btn.innerHTML = `
        <svg class="card-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round">
          <rect x="3" y="4" width="18" height="12" rx="2"></rect>
          <path d="M2 18h20"></path>
        </svg>
        <div class="card-text">
          <div class="card-title">${escapeHtml(dev.name || "MacBook")}</div>
          <div class="card-desc">PING ${escapeHtml(dev.code || "----")} • ${escapeHtml(dev.ip || "USB")} • ${dev.mode === "usb" ? "USB" : "Wireless"}</div>
        </div>
        <span class="card-chev">›</span>
      `;
      btn.addEventListener("click", () => connectTo(dev));
      els.deviceList.appendChild(btn);
    }
  }

  function connectTo(dev) {
    els.statusTitle.textContent = `PAIRING WITH ${(dev.name || "MACBOOK").toUpperCase()}`;
    if (native && typeof native.connect === "function") {
      native.connect(JSON.stringify(dev));
    } else {
      onConnected({
        name: dev.name || "MacBook Pro",
        mode: dev.mode || state.mode,
        code: dev.code || "4829",
        rtt: dev.mode === "usb" ? 1 : 2,
      });
    }
  }

  function onDeviceFound(json) {
    const dev = typeof json === "string" ? JSON.parse(json) : json;
    if (!dev || !dev.id) return;
    state.devices.set(dev.id, dev);
    renderDevices();
    if (state.autoPair && !state.connected && native && typeof native.connect === "function") {
      connectTo(dev);
    }
  }

  function onConnected(json) {
    const info = typeof json === "string" ? JSON.parse(json) : json;
    state.connected = true;
    els.connectedName.textContent = info.name || "MacBook Pro";
    els.connectedMode.textContent = (info.mode || state.mode).toUpperCase();
    els.connectedPing.textContent = `${info.rtt != null ? info.rtt : 2} ms`;
    showScreen("trackpad");
  }

  function onLatency(ms) {
    els.connectedPing.textContent = `${ms} ms`;
  }

  function onDisconnected() {
    state.connected = false;
    showScreen("connect");
    renderDevices();
  }

  function setRotation(deg) {
    state.rotation = deg;
  }

  function rotateDelta(dx, dy) {
    switch (state.rotation) {
      case 90:  return { dx: -dy, dy: dx };   // Landscape (top rotated right / CW)
      case 180: return { dx: -dx, dy: -dy };  // Upside down
      case 270: return { dx: dy, dy: -dx };   // Landscape (top rotated left / CCW)
      default:  return { dx, dy };            // Normal portrait
    }
  }

  function sendPacket(obj) {
    if (native && typeof native.send === "function") {
      native.send(JSON.stringify(obj));
    }
  }

  function haptic(style) {
    if (native && typeof native.haptic === "function") {
      native.haptic(style || "tick");
    }
  }

  function avgCenter(touches) {
    let x = 0;
    let y = 0;
    for (const t of touches) { x += t.clientX; y += t.clientY; }
    return { x: x / touches.length, y: y / touches.length };
  }

  function avgRadius(touches, center) {
    let sum = 0;
    for (const t of touches) sum += Math.hypot(t.clientX - center.x, t.clientY - center.y);
    return sum / touches.length;
  }

  // Full MacBook Precision Trackpad Gesture Engine
  const pad = els.trackpadSurface;
  let lastTwoCenter = null;

  function syncActiveTouches(touchList) {
    const alive = new Set();
    for (const ch of touchList) alive.add(ch.identifier);
    for (const id of Array.from(state.touches.keys())) {
      if (!alive.has(id)) state.touches.delete(id);
    }
  }

  function stopMomentum() {
    if (state.scrollMomentumRAF) {
      cancelAnimationFrame(state.scrollMomentumRAF);
      state.scrollMomentumRAF = null;
    }
    state.scrollVelX = 0;
    state.scrollVelY = 0;
  }

  function startMomentum() {
    let vx = state.scrollVelX * 1.35;
    let vy = state.scrollVelY * 1.35;
    if (Math.hypot(vx, vy) < 0.6) {
      stopMomentum();
      return;
    }
    const step = () => {
      vx *= 0.945;
      vy *= 0.945;
      if (Math.hypot(vx, vy) < 0.35) {
        stopMomentum();
        return;
      }
      sendPacket({ t: "s", dx: Math.round(vx), dy: Math.round(vy) });
      state.scrollMomentumRAF = requestAnimationFrame(step);
    };
    state.scrollMomentumRAF = requestAnimationFrame(step);
  }

  pad.addEventListener("touchstart", (e) => {
    e.preventDefault();
    stopMomentum();
    const now = performance.now();
    syncActiveTouches(e.touches);
    for (const ch of e.changedTouches) {
      state.touches.set(ch.identifier, { x: ch.clientX, y: ch.clientY, startT: now });
    }
    const active = Array.from(e.touches);
    state.multiMaxFingers = Math.max(state.multiMaxFingers, active.length);

    if (active.length === 1) {
      // Only treat as potential double-tap-drag if finger later moves >6px
      state.tapCandidate = { fingers: 1, startT: now, moved: 0, maybeDrag: (now - state.lastTapTime < 280) };
      state.pinchStartDist = null;
      state.moveAccumX = 0;
      state.moveAccumY = 0;
      state.twoFingerMode = null;
      state.twoFingerStartCenter = null;
      state.twoFingerStartDist = null;
      state.multiFired = false;
    } else if (active.length === 2) {
      state.lastTapTime = 0;
      if (state.isDragging) {
        state.isDragging = false;
        sendPacket({ t: "u", b: "left" });
      }
      const [a, b] = active;
      lastTwoCenter = { x: (a.clientX + b.clientX) / 2, y: (a.clientY + b.y) / 2 };
      state.pinchStartDist = Math.hypot(b.clientX - a.clientX, b.clientY - a.clientY);
      state.pinchAccum = 0;
      state.tapCandidate = { fingers: 2, startT: now, moved: 0 };
      state.multiFired = false;
    } else if (active.length === 3 || active.length === 4) {
      state.lastTapTime = 0;
      const c = avgCenter(active);
      state.multiStartCenter = c;
      state.spreadStartRadius = avgRadius(active, c);
      state.pinchStartDist = state.spreadStartRadius;
      state.multiFired = false;
      state.tapCandidate = null;
    }
  }, { passive: false });

  pad.addEventListener("touchmove", (e) => {
    e.preventDefault();
    syncActiveTouches(e.touches);
    const active = Array.from(e.touches);

    if (active.length === 1 && state.multiMaxFingers === 1) {
      const ch = active[0];
      const prev = state.touches.get(ch.identifier);
      if (prev) {
        const rawDx = ch.clientX - prev.x;
        const rawDy = ch.clientY - prev.y;
        const r = rotateDelta(rawDx, rawDy);
        const speed = Math.hypot(r.dx, r.dy);
        // Gentle macOS-like acceleration curve tuned to default 1.0 tracking speed
        const accel = 1.0 + Math.min(speed / 22.0, 1.15);
        const dx = r.dx * state.sensitivity * accel;
        const dy = r.dy * state.sensitivity * accel;
        prev.x = ch.clientX;
        prev.y = ch.clientY;
        if (state.tapCandidate) {
          state.tapCandidate.moved += speed;
          if (state.tapCandidate.maybeDrag && !state.isDragging && state.tapCandidate.moved > 6) {
            state.isDragging = true;
            sendPacket({ t: "d", b: "left" });
            haptic("click");
          }
        }
        state.moveAccumX += dx;
        state.moveAccumY += dy;
        const nowMs = performance.now();
        if (nowMs - state.lastMoveSent >= 4) {
          state.lastMoveSent = nowMs;
          if (state.moveAccumX !== 0 || state.moveAccumY !== 0) {
            sendPacket({
              t: state.isDragging ? "dr" : "m",
              dx: Number(state.moveAccumX.toFixed(3)),
              dy: Number(state.moveAccumY.toFixed(3)),
            });
            state.moveAccumX = 0;
            state.moveAccumY = 0;
          }
        }
      }
    } else if (active.length === 2 && state.multiMaxFingers === 2) {
      // 2 fingers = EXCLUSIVELY smooth scrolling & right-click tap (never zooms)
      const [a, b] = active;
      const cx = (a.clientX + b.clientX) / 2;
      const cy = (a.clientY + b.clientY) / 2;
      for (const ch of active) {
        const t = state.touches.get(ch.identifier);
        if (t) { t.x = ch.clientX; t.y = ch.clientY; }
      }
      if (lastTwoCenter) {
        const rs = rotateDelta((cx - lastTwoCenter.x) * 1.8, (cy - lastTwoCenter.y) * 1.8);
        const dx = rs.dx;
        const dy = rs.dy;
        if (state.tapCandidate) state.tapCandidate.moved += Math.hypot(dx, dy);
        state.scrollAccumX += dx;
        state.scrollAccumY += dy;
        state.scrollVelX = state.scrollVelX * 0.25 + dx * 0.75;
        state.scrollVelY = state.scrollVelY * 0.25 + dy * 0.75;
        if (Math.abs(state.scrollAccumX) >= 2 || Math.abs(state.scrollAccumY) >= 2) {
          sendPacket({ t: "s", dx: Math.round(state.scrollAccumX), dy: Math.round(state.scrollAccumY) });
          state.scrollAccumX = 0;
          state.scrollAccumY = 0;
        }
      }
      lastTwoCenter = { x: cx, y: cy };
    } else if (active.length === 3 && state.multiStartCenter && state.spreadStartRadius != null) {
      // 3 fingers: pinch in/out = Zoom Out / Zoom In; swipe = Spaces / Mission Control / App Exposé
      const c = avgCenter(active);
      const r = avgRadius(active, c);
      const rDelta = r - state.spreadStartRadius;
      const rg = rotateDelta(c.x - state.multiStartCenter.x, c.y - state.multiStartCenter.y);
      const cMove = Math.hypot(rg.dx, rg.dy);

      // Continuous 3-finger pinch zoom (fires when radius changes more than midpoint slides)
      if (Math.abs(rDelta) > 18 && Math.abs(rDelta) > cMove * 0.65) {
        state.spreadStartRadius = r;
        state.multiStartCenter = c;
        state.multiFired = true;
        sendPacket({ t: "g", name: rDelta > 0 ? "zoom_in" : "zoom_out" });
        haptic("tick");
        return;
      }

      // Single 3-finger swipe for Spaces / Mission Control / App Exposé
      if (!state.multiFired && cMove > 38) {
        const now = performance.now();
        if (now - state.lastGestureTime < 400) return;
        state.multiFired = true;
        state.lastGestureTime = now;
        if (Math.abs(rg.dx) > Math.abs(rg.dy)) {
          sendPacket({ t: "g", name: rg.dx > 0 ? "space_left" : "space_right" });
          haptic("tick");
        } else {
          sendPacket({ t: "g", name: rg.dy < 0 ? "mission_control" : "app_expose" });
          haptic("click");
        }
      }
    } else if (active.length === 4 && !state.multiFired && state.multiStartCenter && state.spreadStartRadius != null) {
      const now = performance.now();
      if (now - state.lastGestureTime < 450) return;
      const c = avgCenter(active);
      const r = avgRadius(active, c);
      const delta = r - state.spreadStartRadius;
      if (Math.abs(delta) > 28) {
        state.multiFired = true;
        state.lastGestureTime = now;
        sendPacket({ t: "g", name: delta > 0 ? "show_desktop" : "launchpad" });
        haptic("click");
      }
    }
  }, { passive: false });

  function handleTouchEnd(e) {
    e.preventDefault();
    const now = performance.now();
    syncActiveTouches(e.touches);

    if (e.touches.length === 0) {
      // Flush any final sub-pixel drag delta so long drags never come up short
      if (state.multiMaxFingers === 1 && (state.moveAccumX !== 0 || state.moveAccumY !== 0)) {
        sendPacket({
          t: state.isDragging ? "dr" : "m",
          dx: Number(state.moveAccumX.toFixed(3)),
          dy: Number(state.moveAccumY.toFixed(3)),
        });
      }
      state.moveAccumX = 0;
      state.moveAccumY = 0;
      if (state.isDragging) {
        state.isDragging = false;
        sendPacket({ t: "u", b: "left" });
      } else if (state.multiMaxFingers === 2 && !state.tapCandidate) {
        startMomentum();
      } else if (state.tapCandidate && now - state.tapCandidate.startT < 250 && state.tapCandidate.moved < 18) {
        if (state.multiMaxFingers === 2 && state.tapCandidate.fingers === 2) {
          sendPacket({ t: "c", b: "right" });
          haptic("click");
          state.lastTapTime = 0;
        } else if (state.multiMaxFingers === 1) {
          if (now - state.lastTapTime < 280) {
            sendPacket({ t: "dc", b: "left" });
            haptic("click");
            state.lastTapTime = 0;
          } else {
            sendPacket({ t: "c", b: "left" });
            haptic("tick");
            state.lastTapTime = now;
          }
        }
      } else if (state.multiMaxFingers === 2) {
        startMomentum();
      }
      // Strictly reset every finger-count flag so a right-click can never bleed into the next left-click
      state.touches.clear();
      state.tapCandidate = null;
      state.pinchStartDist = null;
      state.moveAccumX = 0;
      state.moveAccumY = 0;
      state.twoFingerMode = null;
      state.twoFingerStartCenter = null;
      state.twoFingerStartDist = null;
      state.multiStartCenter = null;
      state.spreadStartRadius = null;
      state.multiMaxFingers = 0;
      state.multiFired = false;
      lastTwoCenter = null;
    }
  }

  pad.addEventListener("touchend", handleTouchEnd, { passive: false });
  pad.addEventListener("touchcancel", handleTouchEnd, { passive: false });

  els.modeWireless.addEventListener("click", () => setMode("wireless"));
  els.modeUsb.addEventListener("click", () => setMode("usb"));
  els.btnRescan.addEventListener("click", () => {
    state.autoPair = false;
    state.devices.clear();
    renderDevices();
    if (native && typeof native.rescan === "function") native.rescan();
  });
  els.btnManualConnect.addEventListener("click", () => {
    const ip = els.manualIp.value.trim();
    if (!ip) return;
    connectTo({ id: `manual-${ip}`, name: `Mac (${ip})`, ip, code: "MANUAL", tcpPort: 47653, udpPort: 47652, mode: state.mode });
  });
  els.btnDisconnect.addEventListener("click", () => {
    // Explicitly stay disconnected until the user chooses a Mac to pair again
    state.autoPair = false;
    if (native && typeof native.disconnect === "function") native.disconnect();
    onDisconnected();
  });
  const speeds = [0.9, 1.35, 1.8, 2.4];
  els.btnSensitivity.addEventListener("click", () => {
    const idx = (speeds.indexOf(state.sensitivity) + 1) % speeds.length;
    state.sensitivity = speeds[idx];
    els.btnSensitivity.textContent = `${state.sensitivity}×`;
  });
  els.exitBtn.addEventListener("click", () => {
    if (native && typeof native.exitApp === "function") {
      native.exitApp();
    } else {
      if (native && typeof native.disconnect === "function") native.disconnect();
      window.close();
    }
  });
  els.themeBtn.addEventListener("click", () => {
    const root = document.documentElement;
    const next = root.getAttribute("data-theme") === "light" ? "dark" : "light";
    root.setAttribute("data-theme", next);
    els.iconSun.hidden = next === "light";
    els.iconMoon.hidden = next === "dark";
  });

  window.TrackXUI = {
    setPhoneCode,
    setRotation,
    onDeviceFound,
    onConnected,
    onLatency,
    onDisconnected,
    showScreen,
  };

  setPhoneCode(state.phoneCode);
  renderDevices();

  const params = new URLSearchParams(location.search);
  if (params.get("theme") === "light") {
    document.documentElement.setAttribute("data-theme", "light");
    els.iconSun.hidden = true;
    els.iconMoon.hidden = false;
  }
  if (params.get("demo") === "1") {
    setPhoneCode("7314");
    onDeviceFound({
      id: "mac-demo-1",
      name: "Mr. Wolf’s MacBook Pro",
      ip: "192.168.1.18",
      code: "4829",
      tcpPort: 47653,
      udpPort: 47652,
      mode: "wireless",
    });
    onDeviceFound({
      id: "mac-demo-2",
      name: "MacBook Pro (USB Direct)",
      ip: "172.20.10.2",
      code: "4829",
      tcpPort: 47653,
      udpPort: 47652,
      mode: "usb",
    });
  }
  if (params.get("screen") === "trackpad") {
    onConnected({ name: "Mr. Wolf’s MacBook Pro", mode: "wireless", code: "4829", rtt: 2 });
  }
})();
