#!/usr/bin/env node
/**
 * S2C Go Desktop Companion Server
 * Zero-dependency Node.js backend powered by jkcoxson/idevice native tools (v0.1.68).
 * Supports:
 * - Real iOS 17/18/26+ CoreDevice DVT & iOS <=16 Lockdown GPS simulation (USB & Wi-Fi)
 * - 1-Click .mobiledevicepairing generator + LAN download for S2C Go iOS Standalone App
 * - 1-Click Developer Mode enable & DDI status inspection
 */

const http = require('http');
const https = require('https');
const fs = require('fs');
const path = require('path');
const os = require('os');
const { spawn, execFile } = require('child_process');

const PORT = Number(process.env.PORT || 3478);
const IDEVICE_VERSION = 'v0.1.68';
const ROOT_DIR = __dirname;
const PUBLIC_DIR = path.join(ROOT_DIR, 'public');
const BIN_DIR = path.join(ROOT_DIR, 'bin');
const PAIRINGS_DIR = path.join(ROOT_DIR, 'pairings');

fs.mkdirSync(BIN_DIR, { recursive: true });
fs.mkdirSync(PAIRINGS_DIR, { recursive: true });

// Active simulation daemon process (on iOS 17+, idevice-tools keeps location active while running)
let activeSimProcess = null;
let activeSimState = {
  simulating: false,
  udid: null,
  host: null,
  pairingFile: null,
  lat: null,
  lon: null,
  updatedAt: null,
};

function getPlatformAssetName() {
  const plat = process.platform;
  const arch = process.arch;
  if (plat === 'win32') return `idevice-tools-windows-${IDEVICE_VERSION}.zip`;
  if (plat === 'darwin') {
    return arch === 'arm64'
      ? `idevice-tools-macos-arm-${IDEVICE_VERSION}.zip`
      : `idevice-tools-macos-intel-${IDEVICE_VERSION}.zip`;
  }
  return `idevice-tools-linux-${IDEVICE_VERSION}.zip`;
}

function getBinaryPath(name) {
  const ext = process.platform === 'win32' ? '.exe' : '';
  return path.join(BIN_DIR, `${name}${ext}`);
}

function hasNativeTools() {
  return fs.existsSync(getBinaryPath('idevice-tools')) && fs.existsSync(getBinaryPath('idevice_id'));
}

function downloadFile(url, destPath) {
  return new Promise((resolve, reject) => {
    const req = https.get(url, { headers: { 'User-Agent': 'S2C-Go-Desktop/1.0' } }, (res) => {
      if (res.statusCode >= 300 && res.statusCode < 400 && res.headers.location) {
        return resolve(downloadFile(res.headers.location, destPath));
      }
      if (res.statusCode !== 200) {
        return reject(new Error(`HTTP ${res.statusCode} downloading ${url}`));
      }
      const file = fs.createWriteStream(destPath);
      res.pipe(file);
      file.on('finish', () => file.close(resolve));
      file.on('error', reject);
    });
    req.on('error', reject);
  });
}

function extractZip(zipPath, targetDir) {
  return new Promise((resolve, reject) => {
    if (process.platform === 'win32') {
      execFile(
        'powershell.exe',
        [
          '-NoProfile',
          '-ExecutionPolicy',
          'Bypass',
          '-Command',
          `Expand-Archive -Path '${zipPath.replace(/'/g, "''")}' -DestinationPath '${targetDir.replace(/'/g, "''")}' -Force`,
        ],
        { timeout: 60000 },
        (err, stdout, stderr) => (err ? reject(new Error(stderr || err.message)) : resolve(stdout))
      );
    } else {
      execFile('unzip', ['-o', zipPath, '-d', targetDir], { timeout: 60000 }, (err, stdout, stderr) => {
        if (err) return reject(new Error(stderr || err.message));
        for (const f of fs.readdirSync(targetDir)) {
          const full = path.join(targetDir, f);
          try { fs.chmodSync(full, 0o755); } catch {}
        }
        resolve(stdout);
      });
    }
  });
}

let downloadingToolsPromise = null;
async function ensureNativeTools() {
  if (hasNativeTools()) return true;
  if (downloadingToolsPromise) return downloadingToolsPromise;

  downloadingToolsPromise = (async () => {
    const asset = getPlatformAssetName();
    const url = `https://github.com/jkcoxson/idevice/releases/download/${IDEVICE_VERSION}/${asset}`;
    const zipPath = path.join(BIN_DIR, asset);
    console.log(`[S2C Go] Downloading native iOS engine: ${asset} ...`);
    await downloadFile(url, zipPath);
    console.log(`[S2C Go] Extracting ${asset} ...`);
    await extractZip(zipPath, BIN_DIR);
    try { fs.unlinkSync(zipPath); } catch {}
    if (!hasNativeTools()) {
      throw new Error('Extracted archive did not contain idevice-tools binary.');
    }
    console.log('[S2C Go] Native iOS engine ready.');
    return true;
  })().finally(() => {
    downloadingToolsPromise = null;
  });

  return downloadingToolsPromise;
}

function runTool(binaryName, args, timeoutMs = 15000) {
  return new Promise((resolve, reject) => {
    const bin = getBinaryPath(binaryName);
    if (!fs.existsSync(bin)) {
      return reject(new Error(`Missing binary ${binaryName}. Click "Install iOS Engine" first.`));
    }
    execFile(bin, args, { timeout: timeoutMs, maxBuffer: 4 * 1024 * 1024 }, (err, stdout, stderr) => {
      if (err) {
        return reject(new Error((stderr || stdout || err.message).trim()));
      }
      resolve({ stdout: stdout.trim(), stderr: stderr.trim() });
    });
  });
}

function buildTargetArgs({ udid, host, pairingFile }) {
  const args = [];
  if (host) args.push('--host', String(host));
  if (pairingFile) args.push('--pairing-file', String(pairingFile));
  if (udid && !host) args.push('--udid', String(udid));
  return args;
}

function stopActiveSimProcess() {
  if (activeSimProcess) {
    try {
      activeSimProcess.kill('SIGTERM');
    } catch {}
    activeSimProcess = null;
  }
}

function scanUsbmuxDevices(timeoutMs = 2000) {
  return new Promise((resolve) => {
    const bin = getBinaryPath('idevice_id');
    if (!fs.existsSync(bin)) return resolve([]);

    const child = spawn(bin, [], { stdio: ['ignore', 'pipe', 'pipe'] });
    let out = '';
    let finished = false;

    const done = () => {
      if (finished) return;
      finished = true;
      clearTimeout(timer);
      try { child.kill(); } catch {}

      const devices = [];
      const seen = new Set();
      const blockRegex = /UsbmuxdDevice\s*\{([\s\S]*?)\}/g;
      let match;
      while ((match = blockRegex.exec(out)) !== null) {
        const block = match[1];
        const udidMatch = block.match(/udid:\s*"([^"]+)"/);
        const connMatch = block.match(/connection_type:\s*([^,\r\n]+)/);
        if (udidMatch) {
          const udid = udidMatch[1].trim();
          const connRaw = connMatch ? connMatch[1].trim() : 'Usb';
          const connType = /Usb/i.test(connRaw) ? 'USB' : 'Wi-Fi';
          if (!seen.has(udid)) {
            seen.add(udid);
            devices.push({ udid, connection: connType });
          }
        }
      }
      resolve(devices);
    };

    child.stdout.on('data', (chunk) => {
      out += chunk.toString();
      // idevice_id prints the initial `[ ... ]` list and then stays alive watching hotplug events
      if (/\[\s*\]/.test(out) || /\n\]\r?\n?/.test(out)) {
        setTimeout(done, 80);
      }
    });

    child.on('exit', done);
    child.on('error', done);
    const timer = setTimeout(done, timeoutMs);
  });
}

async function listDevices() {
  if (!hasNativeTools()) return [];
  const rawDevices = await scanUsbmuxDevices(2500);
  const devices = [];

  for (const dev of rawDevices) {
    let info = {
      udid: dev.udid,
      name: 'iPhone',
      iosVersion: 'Unknown',
      model: 'iOS Device',
      connection: dev.connection,
    };
    try {
      const { stdout: rawInfo } = await runTool('idevice-tools', ['--udid', dev.udid, 'ideviceinfo'], 8000);
      const getField = (key) => {
        // Match Rust Debug plist format: "DeviceName": String(\n "My iPhone",\n)
        const rustMatch = rawInfo.match(new RegExp(`"${key}"\\s*:\\s*String\\(\\s*"([^"]+)"`, 'i'));
        if (rustMatch) return rustMatch[1].trim();
        const plainMatch = rawInfo.match(new RegExp(`^\\s*${key}\\s*[:=]\\s*(.+)$`, 'mi'));
        return plainMatch ? plainMatch[1].trim().replace(/^"|"$/g, '') : null;
      };
      info.name = getField('DeviceName') || info.name;
      info.iosVersion = getField('ProductVersion') || info.iosVersion;
      info.model = getField('ProductType') || info.model;
    } catch {
      // Device may still be locked or untrusted
    }
    devices.push(info);
  }
  return devices;
}

function setSimulatedLocation({ udid, host, pairingFile, lat, lon }) {
  return new Promise((resolve, reject) => {
    const bin = getBinaryPath('idevice-tools');
    if (!fs.existsSync(bin)) {
      return reject(new Error('iOS engine not installed yet.'));
    }

    stopActiveSimProcess();

    const args = [
      ...buildTargetArgs({ udid, host, pairingFile }),
      'location_simulation',
      'set',
      String(Number(lat).toFixed(7)),
      String(Number(lon).toFixed(7)),
    ];

    const child = spawn(bin, args, { stdio: ['ignore', 'pipe', 'pipe'] });
    activeSimProcess = child;

    let settled = false;
    let outBuf = '';
    let errBuf = '';

    const finish = (err) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      if (err) {
        reject(err);
      } else {
        activeSimState = {
          simulating: true,
          udid: udid || null,
          host: host || null,
          pairingFile: pairingFile || null,
          lat: Number(lat),
          lon: Number(lon),
          updatedAt: new Date().toISOString(),
        };
        resolve({ ok: true, state: activeSimState });
      }
    };

    child.stdout.on('data', (chunk) => {
      outBuf += chunk.toString();
      if (/Location set/i.test(outBuf)) {
        finish(null);
      }
    });

    child.stderr.on('data', (chunk) => {
      errBuf += chunk.toString();
    });

    child.on('exit', (code) => {
      if (activeSimProcess === child) activeSimProcess = null;
      if (!settled) {
        if (code === 0) {
          finish(null);
        } else {
          finish(new Error((errBuf || outBuf || `idevice-tools exited with code ${code}`).trim()));
        }
      }
    });

    child.on('error', (err) => finish(err));

    const timer = setTimeout(() => {
      if (!settled) {
        finish(new Error((errBuf || outBuf || 'Timed out waiting for iPhone location handshake. Ensure iPhone is unlocked, Developer Mode is ON, and Apple Mobile Device drivers are installed.').trim()));
      }
    }, 15000);
  });
}

async function clearSimulatedLocation({ udid, host, pairingFile }) {
  stopActiveSimProcess();
  const target = {
    udid: udid || activeSimState.udid,
    host: host || activeSimState.host,
    pairingFile: pairingFile || activeSimState.pairingFile,
  };
  const args = [...buildTargetArgs(target), 'location_simulation', 'clear'];
  try {
    await runTool('idevice-tools', args, 12000);
  } finally {
    activeSimState = {
      simulating: false,
      udid: null,
      host: null,
      pairingFile: null,
      lat: null,
      lon: null,
      updatedAt: new Date().toISOString(),
    };
  }
  return { ok: true };
}

function getLanIPv4() {
  const ifaces = os.networkInterfaces();
  for (const name of Object.keys(ifaces)) {
    for (const iface of ifaces[name] || []) {
      if (iface.family === 'IPv4' && !iface.internal) {
        return iface.address;
      }
    }
  }
  return '127.0.0.1';
}

function readJsonBody(req) {
  return new Promise((resolve, reject) => {
    let data = '';
    req.on('data', (chunk) => {
      data += chunk;
      if (data.length > 2 * 1024 * 1024) {
        reject(new Error('Body too large'));
      }
    });
    req.on('end', () => {
      if (!data) return resolve({});
      try {
        resolve(JSON.parse(data));
      } catch {
        reject(new Error('Invalid JSON body'));
      }
    });
    req.on('error', reject);
  });
}

function sendJson(res, status, payload) {
  const body = JSON.stringify(payload);
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Access-Control-Allow-Origin': '*',
    'Cache-Control': 'no-store',
  });
  res.end(body);
}

const MIME_TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.png': 'image/png',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon',
  '.json': 'application/json; charset=utf-8',
  '.yaml': 'text/yaml; charset=utf-8',
  '.yml': 'text/yaml; charset=utf-8',
  '.mobiledevicepairing': 'application/x-apple-aspen-config',
};

const server = http.createServer(async (req, res) => {
  const parsedUrl = new URL(req.url, `http://${req.headers.host || 'localhost'}`);
  const pathname = parsedUrl.pathname;

  if (req.method === 'OPTIONS') {
    res.writeHead(204, {
      'Access-Control-Allow-Origin': '*',
      'Access-Control-Allow-Methods': 'GET,POST,OPTIONS',
      'Access-Control-Allow-Headers': 'Content-Type',
    });
    return res.end();
  }

  try {
    // API Routes
    if (pathname === '/api/status' && req.method === 'GET') {
      const pairingFiles = fs
        .readdirSync(PAIRINGS_DIR)
        .filter((f) => f.endsWith('.mobiledevicepairing') || f.endsWith('.plist'));
      return sendJson(res, 200, {
        engineInstalled: hasNativeTools(),
        engineVersion: IDEVICE_VERSION,
        platform: process.platform,
        arch: process.arch,
        lanIP: getLanIPv4(),
        port: PORT,
        simulation: activeSimState,
        pairingFiles,
      });
    }

    if (pathname === '/api/engine/install' && req.method === 'POST') {
      await ensureNativeTools();
      return sendJson(res, 200, { ok: true, engineInstalled: true });
    }

    if (pathname === '/api/devices' && req.method === 'GET') {
      if (!hasNativeTools()) {
        return sendJson(res, 200, { engineInstalled: false, devices: [] });
      }
      const devices = await listDevices();
      return sendJson(res, 200, { engineInstalled: true, devices });
    }

    if (pathname === '/api/location/set' && req.method === 'POST') {
      const body = await readJsonBody(req);
      if (typeof body.lat !== 'number' || typeof body.lon !== 'number') {
        return sendJson(res, 400, { error: 'lat and lon must be numbers' });
      }
      await ensureNativeTools();
      const result = await setSimulatedLocation(body);
      return sendJson(res, 200, result);
    }

    if (pathname === '/api/location/clear' && req.method === 'POST') {
      const body = await readJsonBody(req);
      await ensureNativeTools();
      const result = await clearSimulatedLocation(body);
      return sendJson(res, 200, result);
    }

    if (pathname === '/api/device/developer-mode' && req.method === 'POST') {
      const body = await readJsonBody(req);
      await ensureNativeTools();
      const args = [...buildTargetArgs(body), 'amfi', 'enable'];
      const out = await runTool('idevice-tools', args, 15000);
      return sendJson(res, 200, { ok: true, output: out.stdout || 'Developer Mode prompt sent to iPhone.' });
    }

    if (pathname === '/api/device/mounts' && req.method === 'POST') {
      const body = await readJsonBody(req);
      await ensureNativeTools();
      const args = [...buildTargetArgs(body), 'mounter', 'list'];
      const out = await runTool('idevice-tools', args, 15000);
      return sendJson(res, 200, { ok: true, output: out.stdout });
    }

    if (pathname === '/api/pairing/generate' && req.method === 'POST') {
      const body = await readJsonBody(req);
      await ensureNativeTools();
      const args = ['pair', '--name', 'S2CGo'];
      if (body.udid) args.push(String(body.udid));
      const out = await runTool('idevice-tools', args, 25000);
      const xmlStart = out.stdout.indexOf('<?xml');
      const plistContent = xmlStart >= 0 ? out.stdout.slice(xmlStart) : out.stdout;
      if (!plistContent.includes('<plist')) {
        return sendJson(res, 500, { error: `Unexpected pairing output: ${out.stdout}` });
      }
      const safeId = (body.udid || 'iphone').replace(/[^a-zA-Z0-9_-]/g, '').slice(0, 16) || 'iphone';
      const filename = `S2CGo-${safeId}.plist`;
      const legacyFilename = `S2CGo-${safeId}.mobiledevicepairing`;
      const outPath = path.join(PAIRINGS_DIR, filename);
      fs.writeFileSync(outPath, plistContent, 'utf8');
      fs.writeFileSync(path.join(PAIRINGS_DIR, legacyFilename), plistContent, 'utf8');
      const lanUrl = `http://${getLanIPv4()}:${PORT}/pairings/${encodeURIComponent(filename)}`;
      return sendJson(res, 200, {
        ok: true,
        filename,
        localPath: outPath,
        lanUrl,
      });
    }

    // Serve exported pairing file directly over LAN for easy iPhone Safari download -> Open in S2C Go
    if (pathname.startsWith('/pairings/') && req.method === 'GET') {
      const filename = path.basename(decodeURIComponent(pathname.slice('/pairings/'.length)));
      const filePath = path.join(PAIRINGS_DIR, filename);
      if (!fs.existsSync(filePath)) {
        res.writeHead(404);
        return res.end('Pairing file not found');
      }
      res.writeHead(200, {
        'Content-Type': 'application/octet-stream',
        'Content-Disposition': `attachment; filename="${filename}"`,
      });
      return fs.createReadStream(filePath).pipe(res);
    }

    // Static Frontend Assets
    let relPath = pathname === '/' ? 'index.html' : pathname.replace(/^\/+/, '');
    const safeFull = path.normalize(path.join(PUBLIC_DIR, relPath));
    if (!safeFull.startsWith(PUBLIC_DIR) || !fs.existsSync(safeFull) || fs.statSync(safeFull).isDirectory()) {
      res.writeHead(404);
      return res.end('Not Found');
    }
    const ext = path.extname(safeFull).toLowerCase();
    res.writeHead(200, { 'Content-Type': MIME_TYPES[ext] || 'application/octet-stream' });
    fs.createReadStream(safeFull).pipe(res);
  } catch (err) {
    sendJson(res, 500, { error: err.message || String(err) });
  }
});

server.listen(PORT, '0.0.0.0', () => {
  const localUrl = `http://localhost:${PORT}`;
  const lanUrl = `http://${getLanIPv4()}:${PORT}`;
  console.log('');
  console.log('=======================================================');
  console.log('   S2C Go Desktop Companion — iOS GPS Location Suite');
  console.log('=======================================================');
  console.log(`   Local UI : ${localUrl}`);
  console.log(`   LAN URL  : ${lanUrl}`);
  console.log(`   Engine   : ${hasNativeTools() ? 'Ready (' + IDEVICE_VERSION + ')' : 'Auto-download available in UI'}`);
  console.log('=======================================================');
  console.log('');

  if (process.env.NO_BROWSER !== '1') {
    if (process.platform === 'win32') {
      spawn('cmd', ['/c', 'start', '', localUrl], { detached: true, stdio: 'ignore' }).unref();
    } else if (process.platform === 'darwin') {
      spawn('open', [localUrl], { detached: true, stdio: 'ignore' }).unref();
    }
  }
});

process.on('SIGINT', () => {
  stopActiveSimProcess();
  process.exit(0);
});
process.on('SIGTERM', () => {
  stopActiveSimProcess();
  process.exit(0);
});
