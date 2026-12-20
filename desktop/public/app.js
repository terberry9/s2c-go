(() => {
  // Geodesic helpers
  const EARTH_R = 6371000;
  const toRad = (d) => (d * Math.PI) / 180;
  const toDeg = (r) => (r * 180) / Math.PI;

  function distanceMeters(a, b) {
    const dLat = toRad(b.lat - a.lat);
    const dLon = toRad(b.lng - a.lng);
    const h =
      Math.sin(dLat / 2) ** 2 +
      Math.cos(toRad(a.lat)) * Math.cos(toRad(b.lat)) * Math.sin(dLon / 2) ** 2;
    return 2 * EARTH_R * Math.asin(Math.min(1, Math.sqrt(h)));
  }

  function bearingDeg(a, b) {
    const lat1 = toRad(a.lat);
    const lat2 = toRad(b.lat);
    const dLon = toRad(b.lng - a.lng);
    const y = Math.sin(dLon) * Math.cos(lat2);
    const x = Math.cos(lat1) * Math.sin(lat2) - Math.sin(lat1) * Math.cos(lat2) * Math.cos(dLon);
    return (toDeg(Math.atan2(y, x)) + 360) % 360;
  }

  function destination(start, bearing, distMeters) {
    const ang = distMeters / EARTH_R;
    const br = toRad(bearing);
    const lat1 = toRad(start.lat);
    const lon1 = toRad(start.lng);
    const lat2 = Math.asin(Math.sin(lat1) * Math.cos(ang) + Math.cos(lat1) * Math.sin(ang) * Math.cos(br));
    const lon2 = lon1 + Math.atan2(Math.sin(br) * Math.sin(ang) * Math.cos(lat1), Math.cos(ang) - Math.sin(lat1) * Math.sin(lat2));
    return { lat: toDeg(lat2), lng: toDeg(lon2) };
  }

  function recommendedCooldown(distMeters) {
    const km = distMeters / 1000;
    if (km < 1) return 30;
    if (km < 5) return 120;
    if (km < 10) return 420;
    if (km < 25) return 660;
    if (km < 65) return 1320;
    if (km < 100) return 1800;
    if (km < 250) return 2700;
    if (km < 500) return 3720;
    if (km < 1000) return 5400;
    return 7200;
  }

  // State
  let mode = 'teleport';
  let selectedCoord = { lat: -6.2088, lng: 106.8456 };
  let activeCoord = null;
  let routePoints = [];
  let speedMps = 1.4;
  let routePlaying = false;
  let routePaused = false;
  let routeTimer = null;
  let segIdx = 0;
  let segOffset = 0;

  let joystickVec = { x: 0, y: 0 };
  let joystickHeading = 0;
  let autoWalk = false;
  let joystickTimer = null;
  let cooldownRemaining = 0;
  let cooldownInterval = null;
  let isSending = false;

  let favorites = JSON.parse(localStorage.getItem('s2cgo.favorites') || '[]');

  // DOM refs
  const $ = (id) => document.getElementById(id);
  const logBox = $('logBox');

  function log(msg, type = 'info') {
    const line = document.createElement('div');
    line.className = `log-${type}`;
    const t = new Date().toLocaleTimeString();
    line.textContent = `[${t}] ${msg}`;
    logBox.prepend(line);
    while (logBox.children.length > 60) logBox.lastChild.remove();
  }

  // Initialize Leaflet Map
  const tileLayers = {
    dark: L.tileLayer('https://{s}.basemaps.cartocdn.com/dark_all/{z}/{x}/{y}{r}.png', {
      attribution: '&copy; OpenStreetMap &copy; CARTO',
      maxZoom: 20,
    }),
    street: L.tileLayer('https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png', {
      attribution: '&copy; OpenStreetMap',
      maxZoom: 19,
    }),
    satellite: L.tileLayer('https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}', {
      attribution: 'Tiles &copy; Esri',
      maxZoom: 19,
    }),
  };

  const map = L.map('map', { zoomControl: false, layers: [tileLayers.dark] }).setView([selectedCoord.lat, selectedCoord.lng], 14);
  L.control.zoom({ position: 'bottomright' }).addTo(map);

  const targetMarker = L.circleMarker([selectedCoord.lat, selectedCoord.lng], {
    radius: 9,
    color: '#ffffff',
    weight: 2,
    fillColor: '#d82f2c',
    fillOpacity: 1,
  }).addTo(map);

  const liveMarker = L.circleMarker([selectedCoord.lat, selectedCoord.lng], {
    radius: 10,
    color: '#f2c22e',
    weight: 3,
    fillColor: '#22c55e',
    fillOpacity: 0.9,
  });

  const routeLine = L.polyline([], { color: '#ef4444', weight: 4, dashArray: '8 6' }).addTo(map);
  const waypointLayer = L.layerGroup().addTo(map);

  $('mapStyleSelect').addEventListener('change', (e) => {
    Object.values(tileLayers).forEach((l) => map.removeLayer(l));
    tileLayers[e.target.value].addTo(map);
  });

  function updateCoordUI() {
    const c = activeCoord || selectedCoord;
    $('coordReadout').textContent = `${c.lat.toFixed(6)}, ${c.lng.toFixed(6)}`;
    targetMarker.setLatLng([selectedCoord.lat, selectedCoord.lng]);
    if (activeCoord) {
      liveMarker.setLatLng([activeCoord.lat, activeCoord.lng]);
      if (!map.hasLayer(liveMarker)) liveMarker.addTo(map);
    } else if (map.hasLayer(liveMarker)) {
      map.removeLayer(liveMarker);
    }
  }

  function redrawRoute() {
    routeLine.setLatLngs(routePoints.map((p) => [p.lat, p.lng]));
    waypointLayer.clearLayers();
    routePoints.forEach((p, idx) => {
      L.circleMarker([p.lat, p.lng], {
        radius: 6,
        color: '#fff',
        weight: 2,
        fillColor: idx === 0 ? '#22c55e' : '#3b82f6',
        fillOpacity: 1,
      })
        .bindTooltip(`Stop ${idx + 1}`)
        .addTo(waypointLayer);
    });
    let total = 0;
    for (let i = 0; i < routePoints.length - 1; i++) {
      total += distanceMeters(routePoints[i], routePoints[i + 1]);
    }
    const distText = total >= 1000 ? `${(total / 1000).toFixed(2)} km` : `${Math.round(total)} m`;
    $('routeMeta').textContent = `${routePoints.length} waypoints · ${distText}`;
  }

  map.on('click', (e) => {
    selectedCoord = { lat: e.latlng.lat, lng: e.latlng.lng };
    if (mode === 'single') {
      const origin = activeCoord || (routePoints[0] || selectedCoord);
      routePoints = routePoints.length === 0 ? [selectedCoord] : [origin, selectedCoord];
      redrawRoute();
    } else if (mode === 'multi') {
      if (routePoints.length === 0 && activeCoord) {
        routePoints.push({ ...activeCoord });
      }
      routePoints.push({ ...selectedCoord });
      redrawRoute();
    }
    updateCoordUI();
  });

  // API helpers
  async function api(url, method = 'GET', body = null) {
    const res = await fetch(url, {
      method,
      headers: body ? { 'Content-Type': 'application/json' } : undefined,
      body: body ? JSON.stringify(body) : undefined,
    });
    const data = await res.json();
    if (!res.ok) throw new Error(data.error || `HTTP ${res.status}`);
    return data;
  }

  function getTargetPayload() {
    const udid = $('deviceSelect').value || undefined;
    const host = $('wifiHost').value.trim() || undefined;
    const pairingFile = $('wifiPairing').value.trim() || undefined;
    return { udid, host, pairingFile };
  }

  async function pushLocation(lat, lng, recordCooldown = false) {
    if (isSending) return;
    isSending = true;
    try {
      const prev = activeCoord;
      await api('/api/location/set', 'POST', {
        ...getTargetPayload(),
        lat,
        lon: lng,
      });
      activeCoord = { lat, lng };
      updateCoordUI();
      $('simStatusLine').textContent = 'Spoofing active on iPhone';
      if (recordCooldown && prev) {
        const d = distanceMeters(prev, activeCoord);
        if (d > 500) startCooldown(recommendedCooldown(d));
      }
      return true;
    } catch (err) {
      log(err.message, 'err');
      $('simStatusLine').textContent = `Error: ${err.message}`;
      return false;
    } finally {
      isSending = false;
    }
  }

  function startCooldown(seconds) {
    cooldownRemaining = seconds;
    $('cooldownPill').classList.remove('hidden');
    clearInterval(cooldownInterval);
    const tick = () => {
      const m = String(Math.floor(cooldownRemaining / 60)).padStart(2, '0');
      const s = String(Math.floor(cooldownRemaining % 60)).padStart(2, '0');
      $('cooldownText').textContent = `${m}:${s}`;
      if (cooldownRemaining <= 0) {
        clearInterval(cooldownInterval);
        $('cooldownPill').classList.add('hidden');
      } else {
        cooldownRemaining--;
      }
    };
    tick();
    cooldownInterval = setInterval(tick, 1000);
  }

  // Mode Switching
  function setMode(newMode) {
    mode = newMode;
    document.querySelectorAll('.mode-btn').forEach((b) => b.classList.toggle('active', b.dataset.mode === mode));
    $('movementControls').classList.toggle('hidden', mode === 'teleport');
    $('joystickPanel').classList.toggle('hidden', mode !== 'joystick');
    $('btnClearRoute').classList.toggle('hidden', !(mode === 'single' || mode === 'multi'));

    if (mode === 'teleport') {
      $('btnPrimaryAction').textContent = 'Start Teleport';
    } else if (mode === 'joystick') {
      $('btnPrimaryAction').textContent = 'Set Joystick Anchor';
    } else {
      $('btnPrimaryAction').textContent = routePlaying ? 'Stop Route' : 'Start Route';
    }
  }

  document.querySelectorAll('.mode-btn').forEach((btn) => {
    btn.addEventListener('click', () => setMode(btn.dataset.mode));
  });

  // Speed presets & slider
  document.querySelectorAll('.preset-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      speedMps = parseFloat(btn.dataset.speed);
      $('speedSlider').value = speedMps;
      $('speedValue').textContent = `${(speedMps * 3.6).toFixed(1)} km/h`;
      document.querySelectorAll('.preset-btn').forEach((b) => b.classList.toggle('active', b === btn));
    });
  });

  $('speedSlider').addEventListener('input', (e) => {
    speedMps = parseFloat(e.target.value);
    $('speedValue').textContent = `${(speedMps * 3.6).toFixed(1)} km/h`;
  });

  // Primary Action
  $('btnPrimaryAction').addEventListener('click', async () => {
    if (mode === 'teleport' || mode === 'joystick') {
      stopRoute();
      log(`Teleporting to ${selectedCoord.lat.toFixed(5)}, ${selectedCoord.lng.toFixed(5)}...`);
      const ok = await pushLocation(selectedCoord.lat, selectedCoord.lng, true);
      if (ok) log('Location simulated successfully on iPhone!', 'ok');
    } else {
      if (routePlaying) {
        stopRoute();
      } else {
        startRoute();
      }
    }
  });

  $('btnPauseRoute').addEventListener('click', () => {
    routePaused = !routePaused;
    $('btnPauseRoute').textContent = routePaused ? 'Resume' : 'Pause';
  });

  $('btnClearRoute').addEventListener('click', () => {
    stopRoute();
    routePoints = [];
    redrawRoute();
  });

  $('btnResetGPS').addEventListener('click', async () => {
    stopRoute();
    stopJoystick();
    try {
      await api('/api/location/clear', 'POST', getTargetPayload());
      activeCoord = null;
      updateCoordUI();
      $('simStatusLine').textContent = 'Real iPhone GPS restored';
      log('Restored real iPhone GPS location.', 'ok');
    } catch (err) {
      log(err.message, 'err');
    }
  });

  // Route Playback
  async function startRoute() {
    if (routePoints.length < 2) {
      log('Click on the map to add at least 2 waypoints first.', 'err');
      return;
    }
    routePlaying = true;
    routePaused = false;
    segIdx = 0;
    segOffset = 0;
    $('btnPrimaryAction').textContent = 'Stop Route';
    $('btnPauseRoute').classList.remove('hidden');
    $('btnPauseRoute').textContent = 'Pause';
    log(`Starting route playback (${routePoints.length} waypoints)...`, 'info');

    await pushLocation(routePoints[0].lat, routePoints[0].lng, false);
    const tickSec = 1.0;

    routeTimer = setInterval(async () => {
      if (!routePlaying || routePaused) return;
      const jitter = $('chkJitter').checked ? 0.88 + Math.random() * 0.24 : 1.0;
      let step = speedMps * tickSec * jitter;

      while (step > 0 && segIdx < routePoints.length - 1) {
        const a = routePoints[segIdx];
        const b = routePoints[segIdx + 1];
        const len = Math.max(0.01, distanceMeters(a, b));
        const rem = len - segOffset;
        if (step < rem) {
          segOffset += step;
          step = 0;
        } else {
          step -= rem;
          segIdx++;
          segOffset = 0;
        }
      }

      if (segIdx >= routePoints.length - 1) {
        const last = routePoints[routePoints.length - 1];
        await pushLocation(last.lat, last.lng, false);
        const lm = $('loopMode').value;
        if (lm === 'loop') {
          segIdx = 0;
          segOffset = 0;
        } else if (lm === 'pingpong') {
          routePoints.reverse();
          redrawRoute();
          segIdx = 0;
          segOffset = 0;
        } else {
          stopRoute();
          log('Route completed.', 'ok');
        }
        return;
      }

      const start = routePoints[segIdx];
      const end = routePoints[segIdx + 1];
      const brg = bearingDeg(start, end);
      let next = destination(start, brg, segOffset);
      if ($('chkJitter').checked) {
        next = destination(next, Math.random() * 360, Math.random() * 0.45);
      }
      await pushLocation(next.lat, next.lng, false);
    }, tickSec * 1000);
  }

  function stopRoute() {
    clearInterval(routeTimer);
    routeTimer = null;
    routePlaying = false;
    routePaused = false;
    $('btnPauseRoute').classList.add('hidden');
    if (mode === 'single' || mode === 'multi') {
      $('btnPrimaryAction').textContent = 'Start Route';
    }
  }

  // Virtual Joystick (Mouse + WASD)
  const pad = $('joystickPad');
  const knob = $('joystickKnob');
  let draggingKnob = false;

  function setKnobVisual(nx, ny) {
    const maxR = 40;
    knob.style.left = `${42 + nx * maxR}px`;
    knob.style.top = `${42 - ny * maxR}px`;
    joystickVec = { x: nx, y: ny };
    const mag = Math.hypot(nx, ny);
    if (mag > 0.08) {
      joystickHeading = (toDeg(Math.atan2(nx, ny)) + 360) % 360;
      $('headingBadge').textContent = `${Math.round(joystickHeading)}°`;
      ensureJoystickLoop();
    } else if (!autoWalk) {
      stopJoystick();
    }
  }

  function handlePointer(e) {
    const rect = pad.getBoundingClientRect();
    const cx = rect.left + rect.width / 2;
    const cy = rect.top + rect.height / 2;
    const dx = e.clientX - cx;
    const dy = cy - e.clientY;
    const maxR = 40;
    const dist = Math.hypot(dx, dy);
    const scale = dist > maxR ? maxR / dist : 1;
    setKnobVisual((dx * scale) / maxR, (dy * scale) / maxR);
  }

  pad.addEventListener('pointerdown', (e) => {
    draggingKnob = true;
    pad.setPointerCapture(e.pointerId);
    handlePointer(e);
  });
  pad.addEventListener('pointermove', (e) => {
    if (draggingKnob) handlePointer(e);
  });
  pad.addEventListener('pointerup', () => {
    draggingKnob = false;
    setKnobVisual(0, 0);
  });

  const keysHeld = new Set();
  window.addEventListener('keydown', (e) => {
    if (mode !== 'joystick' || ['INPUT', 'TEXTAREA'].includes(document.activeElement.tagName)) return;
    const k = e.key.toLowerCase();
    if (['w', 'a', 's', 'd'].includes(k)) {
      keysHeld.add(k);
      updateKeysVector();
    }
  });
  window.addEventListener('keyup', (e) => {
    const k = e.key.toLowerCase();
    if (keysHeld.delete(k)) updateKeysVector();
  });

  function updateKeysVector() {
    let x = 0, y = 0;
    if (keysHeld.has('w')) y += 1;
    if (keysHeld.has('s')) y -= 1;
    if (keysHeld.has('d')) x += 1;
    if (keysHeld.has('a')) x -= 1;
    const mag = Math.hypot(x, y);
    setKnobVisual(mag > 0 ? x / mag : 0, mag > 0 ? y / mag : 0);
  }

  $('btnAutoWalk').addEventListener('click', () => {
    autoWalk = !autoWalk;
    $('btnAutoWalk').textContent = `Auto Walk: ${autoWalk ? 'ON' : 'OFF'}`;
    if (autoWalk) ensureJoystickLoop();
    else if (Math.hypot(joystickVec.x, joystickVec.y) <= 0.08) stopJoystick();
  });

  function ensureJoystickLoop() {
    if (joystickTimer) return;
    const tickSec = 0.85;
    joystickTimer = setInterval(async () => {
      const mag = Math.min(1, Math.hypot(joystickVec.x, joystickVec.y));
      const activeMag = autoWalk ? Math.max(mag, 0.85) : mag;
      if (activeMag <= 0.08) {
        stopJoystick();
        return;
      }
      const base = activeCoord || selectedCoord;
      const next = destination(base, joystickHeading, speedMps * tickSec * activeMag);
      selectedCoord = next;
      await pushLocation(next.lat, next.lng, false);
    }, tickSec * 1000);
  }

  function stopJoystick() {
    clearInterval(joystickTimer);
    joystickTimer = null;
  }

  // Search (Nominatim + direct lat,lng)
  async function performSearch() {
    const q = $('searchInput').value.trim();
    const dd = $('searchDropdown');
    if (!q) { dd.classList.add('hidden'); return; }

    const parts = q.split(',').map((s) => s.trim());
    if (parts.length === 2 && !isNaN(Number(parts[0])) && !isNaN(Number(parts[1]))) {
      const lat = Number(parts[0]), lng = Number(parts[1]);
      selectedCoord = { lat, lng };
      map.setView([lat, lng], 15);
      updateCoordUI();
      dd.classList.add('hidden');
      return;
    }

    try {
      const res = await fetch(`https://nominatim.openstreetmap.org/search?format=json&limit=5&q=${encodeURIComponent(q)}`);
      const items = await res.json();
      dd.innerHTML = '';
      if (!items.length) { dd.classList.add('hidden'); return; }
      items.forEach((item) => {
        const div = document.createElement('div');
        div.className = 'search-result';
        div.textContent = item.display_name;
        div.addEventListener('click', () => {
          selectedCoord = { lat: Number(item.lat), lng: Number(item.lon) };
          map.setView([selectedCoord.lat, selectedCoord.lng], 15);
          updateCoordUI();
          dd.classList.add('hidden');
        });
        dd.appendChild(div);
      });
      dd.classList.remove('hidden');
    } catch (err) {
      log(`Search error: ${err.message}`, 'err');
    }
  }

  $('btnSearch').addEventListener('click', performSearch);
  $('searchInput').addEventListener('keydown', (e) => { if (e.key === 'Enter') performSearch(); });

  // Favorites & GPX
  function renderFavorites() {
    const list = $('favoritesList');
    list.innerHTML = '';
    if (!favorites.length) {
      list.innerHTML = '<div style="font-size:11px;color:#6b7280">No saved places yet.</div>';
      return;
    }
    favorites.forEach((fav, idx) => {
      const el = document.createElement('div');
      el.className = 'fav-item';
      el.innerHTML = `<div><strong>${fav.name}</strong><small>${fav.lat.toFixed(5)}, ${fav.lng.toFixed(5)}</small></div><button class="btn btn-xs btn-ghost">✕</button>`;
      el.querySelector('div').addEventListener('click', () => {
        selectedCoord = { lat: fav.lat, lng: fav.lng };
        map.setView([fav.lat, fav.lng], 15);
        updateCoordUI();
      });
      el.querySelector('button').addEventListener('click', (ev) => {
        ev.stopPropagation();
        favorites.splice(idx, 1);
        localStorage.setItem('s2cgo.favorites', JSON.stringify(favorites));
        renderFavorites();
      });
      list.appendChild(el);
    });
  }

  $('btnSaveFav').addEventListener('click', () => {
    const c = activeCoord || selectedCoord;
    const name = prompt('Favorite name:', `${c.lat.toFixed(4)}, ${c.lng.toFixed(4)}`);
    if (!name) return;
    favorites.unshift({ name, lat: c.lat, lng: c.lng });
    localStorage.setItem('s2cgo.favorites', JSON.stringify(favorites));
    renderFavorites();
  });

  $('gpxFileInput').addEventListener('change', async (e) => {
    const file = e.target.files[0];
    if (!file) return;
    const text = await file.text();
    const doc = new DOMParser().parseFromString(text, 'application/xml');
    const nodes = Array.from(doc.querySelectorAll('trkpt, rtept, wpt'));
    const pts = nodes
      .map((n) => ({ lat: parseFloat(n.getAttribute('lat')), lng: parseFloat(n.getAttribute('lon')) }))
      .filter((p) => !isNaN(p.lat) && !isNaN(p.lng));
    if (!pts.length) {
      log('No coordinates found in GPX file.', 'err');
      return;
    }
    routePoints = pts;
    setMode('multi');
    redrawRoute();
    map.fitBounds(routeLine.getBounds(), { padding: [40, 40] });
    log(`Imported GPX (${pts.length} waypoints).`, 'ok');
  });

  $('btnExportGPX').addEventListener('click', () => {
    const pts = routePoints.length ? routePoints : [activeCoord || selectedCoord];
    const trkpts = pts.map((p) => `      <trkpt lat="${p.lat.toFixed(7)}" lon="${p.lng.toFixed(7)}"></trkpt>`).join('\n');
    const xml = `<?xml version="1.0" encoding="UTF-8"?>\n<gpx version="1.1" creator="S2C Go" xmlns="http://www.topografix.com/GPX/1/1">\n  <trk><name>S2C Go Route</name><trkseg>\n${trkpts}\n  </trkseg></trk>\n</gpx>`;
    const blob = new Blob([xml], { type: 'application/gpx+xml' });
    const a = document.createElement('a');
    a.href = URL.createObjectURL(blob);
    a.download = 'S2CGo-Route.gpx';
    a.click();
  });

  // Device Management & Engine Setup
  async function refreshStatusAndDevices() {
    try {
      const status = await api('/api/status');
      const badge = $('engineBadge');
      if (status.engineInstalled) {
        badge.textContent = `Engine ${status.engineVersion}`;
        badge.className = 'badge badge-ok';
        $('engineInstallBox').classList.add('hidden');
      } else {
        badge.textContent = 'Engine Missing';
        badge.className = 'badge badge-warn';
        $('engineInstallBox').classList.remove('hidden');
      }

      const devData = await api('/api/devices');
      const sel = $('deviceSelect');
      const prev = sel.value;
      sel.innerHTML = '';
      if (!devData.devices.length) {
        sel.innerHTML = '<option value="">No USB iPhone detected (connect & trust)</option>';
      } else {
        devData.devices.forEach((d) => {
          const opt = document.createElement('option');
          opt.value = d.udid;
          opt.textContent = `${d.name} (iOS ${d.iosVersion}) · ${d.udid.slice(0, 8)}...`;
          sel.appendChild(opt);
        });
        if (prev) sel.value = prev;
      }
    } catch (err) {
      log(`Status check failed: ${err.message}`, 'err');
    }
  }

  $('btnInstallEngine').addEventListener('click', async () => {
    $('btnInstallEngine').disabled = true;
    $('btnInstallEngine').textContent = 'Downloading native engine...';
    log('Downloading jkcoxson/idevice native tools...', 'info');
    try {
      await api('/api/engine/install', 'POST');
      log('Native iOS engine installed successfully!', 'ok');
      await refreshStatusAndDevices();
    } catch (err) {
      log(`Install failed: ${err.message}`, 'err');
    } finally {
      $('btnInstallEngine').disabled = false;
      $('btnInstallEngine').textContent = 'Download Native iOS Engine (~4 MB)';
    }
  });

  $('btnRefreshDevices').addEventListener('click', () => {
    log('Scanning connected iPhones...');
    refreshStatusAndDevices();
  });

  $('btnEnableDevMode').addEventListener('click', async () => {
    log('Sending Developer Mode activation prompt to iPhone...');
    try {
      const res = await api('/api/device/developer-mode', 'POST', getTargetPayload());
      log(res.output || 'Developer Mode enabled — check your iPhone screen.', 'ok');
    } catch (err) {
      log(err.message, 'err');
    }
  });

  $('btnExportPairing').addEventListener('click', async () => {
    log('Generating .mobiledevicepairing file for S2C Go iOS...');
    try {
      const res = await api('/api/pairing/generate', 'POST', getTargetPayload());
      log(`Pairing file created: ${res.filename}`, 'ok');
      $('pairingLanUrl').textContent = res.lanUrl;
      $('btnDownloadPairingDirect').href = `/pairings/${encodeURIComponent(res.filename)}`;
      $('pairingQrImg').src = `https://api.qrserver.com/v1/create-qr-code/?size=200x200&data=${encodeURIComponent(res.lanUrl)}`;
      $('pairingModal').classList.remove('hidden');
    } catch (err) {
      log(`Pairing failed: ${err.message}`, 'err');
    }
  });

  $('btnClosePairingModal').addEventListener('click', () => $('pairingModal').classList.add('hidden'));
  $('btnClosePairingModal2').addEventListener('click', () => $('pairingModal').classList.add('hidden'));

  // Boot
  renderFavorites();
  updateCoordUI();
  refreshStatusAndDevices();
  log('S2C Go Desktop Companion ready.', 'ok');
})();
