<p align="center">
  <img src="assets/logo.png" alt="S2C Go Logo" width="140" />
</p>

<h1 align="center">S2C Go — iOS GPS Location Simulation Suite</h1>

<p align="center">
  <strong>Standalone iPhone App (iOS 17/18/26+ &amp; iOS ≤16) + Windows/macOS Desktop Companion</strong><br/>
  Simulasi lokasi GPS iPhone langsung dari iPhone <em>tanpa harus tersambung terus ke PC/Mac</em>, dilengkapi Teleport, Simulasi Rute Single/Multi-Spot, Joystick 360°, GPX Import/Export, dan Cooldown Timer.
</p>

---

## Varian Edisi iOS S2C Go (Pilih Sesuai iPhone Anda)

| File Build | Kebutuhan PC/Mac | Kebutuhan VPN / Pairing | Cocok Untuk |
| :--- | :---: | :---: | :--- |
| **`S2CGo-ZeroPC.tipa`** / **`S2CGo-ZeroPC.ipa`** | **TIDAK PERLU SAMA SEKALI (0% PC)** | **TIDAK PERLU** (langsung `CLSimulationManager` bawaan iOS) | **TrollStore** (iOS 16.0–17.0) & **Jailbreak** (Dopamine / palera1n). Langsung install & pakai 100% mandiri di iPhone! |
| **`S2CGo-iOS.ipa`** | 1x saat pairing awal saja, setelah itu **mandiri tanpa PC** | LocalDevVPN / StosVPN (gratis di App Store) + file pairing 1x | **iPhone Non-Jailbreak iOS 17/18/26+** menggunakan **Free Apple ID** (SideStore / AltStore / Sideloadly). |
| **`S2CGo-FullTunnel-iOS.ipa`** | 1x saat pairing awal saja, setelah itu **mandiri tanpa PC** | **VPN Loopback sudah built-in** + file pairing 1x | **iPhone Non-Jailbreak iOS 17/18/26+** menggunakan **Paid Apple Developer Certificate**. |

> **Catatan Teknis Jujur untuk iOS 17.1+ / 18 / 26+ Non-Jailbreak:**
> Sandbox kernel Apple di iPhone non-jailbreak (tanpa TrollStore) memblokir aplikasi biasa dari memanggil `CLSimulationManager` secara langsung. Karena itu, di iOS 17.1+ non-jailbreak, bahkan aplikasi komersial seperti Tenorshare iAnyGo iOS tetap membutuhkan salah satu dari: (a) file pairing 1x + local VPN (`S2CGo-iOS.ipa` / `S2CGo-FullTunnel-iOS.ipa`), atau (b) dongle hardware GPS Bluetooth eksternal. Sedangkan di **TrollStore / Jailbreak**, **`S2CGo-ZeroPC.tipa`** benar-benar berdiri sendiri **100% tanpa PC, tanpa kabel, tanpa pairing, dan tanpa VPN**.

---

## Fitur Utama

- **iOS Standalone Mode (Tanpa PC/Mac setelah pairing awal 1x)**:
  - Menggunakan engine native [`jkcoxson/idevice`](https://github.com/jkcoxson/idevice) (`IDevice.xcframework`) melalui jalur resmi iOS Developer Services:
    - **iOS 17 / 18 / 26+**: `CoreDeviceProxy` → Software TCP Adapter → `RSD Handshake` → `DVT LocationSimulation` (dengan keepalive otomatis agar lokasi tidak kembali ke GPS asli).
    - **iOS ≤ 16 (Fallback)**: `Lockdown SimulateLocation`.
  - Mendukung **2 varian `.ipa`** yang otomatis di-build oleh GitHub Actions (`macos-latest`):
    1. **`S2CGo-iOS.ipa`** — cocok untuk **Free Apple ID** (AltStore / SideStore / Sideloadly), bekerja bersama **LocalDevVPN** atau **StosVPN** (gratis di App Store).
    2. **`S2CGo-FullTunnel-iOS.ipa`** — untuk **Paid Apple Developer Account**, sudah termasuk ekstensi **Built-In Local Loopback VPN (`NEPacketTunnelProvider` 10.7.0.1)** langsung di dalam aplikasi.
- **Desktop Companion (Windows / macOS / Linux)**:
  - **Zero Python / Zero `npm install`**: cukup Node.js 18+, otomatis mengunduh binary native `idevice-tools`.
  - Kontrol lokasi iPhone via **USB atau Wi-Fi** langsung dari peta interaktif (Dark / Street / Satellite).
  - **1-Klik Export Pairing File + QR Code Transfer** untuk langsung mengirim `.mobiledevicepairing` ke aplikasi **S2C Go iOS** lewat Wi-Fi lokal.
  - **1-Klik Enable Developer Mode** (`amfi enable`).
- **Fitur GPS Lengkap di iOS & Desktop**:
  - **Teleport** instan (klik peta, cari tempat, atau masukkan koordinat `lat, lon`)
  - **Two-Spot & Multi-Spot Route** dengan interpolasi geodesik presisi, preset kecepatan (*Walk / Jog / Cycle / Drive*), *Realistic GPS Drift*, *Once / Loop / Round-Trip*, dan *Pause/Resume*
  - **360° Virtual Joystick** (sentuh di iPhone, drag mouse atau tombol `W A S D` di Desktop) + **Auto-Walk**
  - **GPX 1.1 Import & Export**, **Favorites**, **History**, dan **Cooldown Safety Timer**

---

## Panduan Cepat: S2C Go iOS Standalone (Tanpa PC/Mac)

1. **Download `.ipa` dari GitHub Actions**:
   - Buka tab **Actions** → pilih run terbaru **Build S2C Go (iOS IPA + Desktop Check)** → download artifact **`S2CGo-iOS-IPAs`**.
   - Pilih **`S2CGo-iOS.ipa`** (jika memakai Free Apple ID / SideStore / AltStore / Sideloadly) atau **`S2CGo-FullTunnel-iOS.ipa`** (jika memakai sertifikat berbayar dengan entitlement NetworkExtension).
2. **Aktifkan Developer Mode di iPhone**:
   - `Settings → Privacy & Security → Developer Mode → ON` (atau klik **Enable Dev Mode** di S2C Go Desktop Companion).
3. **Buat & Import File Pairing (1 Kali Saja)**:
   - Jalankan `desktop/start-windows.bat` (Windows) atau `desktop/start-macos.command` (macOS).
   - Sambungkan iPhone lewat USB → tekan **Trust** → klik **Export iOS Pairing**.
   - Scan **QR Code** dengan kamera iPhone → download file `.mobiledevicepairing` → buka di aplikasi **S2C Go** (atau import dari menu **Setup** di S2C Go).
4. **Jalankan Mandiri Tanpa PC/Mac**:
   - Cabut kabel USB dari PC/Mac.
   - Nyalakan **LocalDevVPN** / **StosVPN** (untuk edisi Free Apple ID) atau aktifkan **Built-In Loopback VPN** (untuk edisi FullTunnel).
   - Buka **S2C Go** → ketuk status koneksi di pojok kiri atas → **Connect to iOS Location Service**.
   - Pilih titik di peta lalu tekan **Start Teleport**, **Start Route**, atau gunakan **Joystick**!

---

## Panduan Cepat: S2C Go Desktop Companion (Windows / macOS)

### Prasyarat
- **Node.js 18+**
- **Windows**: Install **Apple Devices** / **iTunes** (agar driver *Apple Mobile Device USB* tersedia).

### Menjalankan
- **Windows**: Klik ganda `desktop/start-windows.bat` (atau jalankan `node desktop/server.js`).
- **macOS**: Jalankan `desktop/start-macos.command` (atau `node desktop/server.js`).
- Browser akan otomatis terbuka di `http://localhost:3478`. Klik **Download Native iOS Engine (~4 MB)** pada pertama kali jalan.

---

## Auto-Sign IPA dengan Sertifikat Developer Anda (`.p12` + `.mobileprovision`)

Jika Anda memiliki sertifikat developer (`.p12`) dan `.mobileprovision`, Anda bisa membuat GitHub Actions menandatangani **`S2CGo-Signed.ipa`** secara otomatis dan aman menggunakan **GitHub Repository Secrets** (file sertifikat tidak pernah di-commit ke repo):

1. **Cara cepat di Windows**: Jalankan PowerShell script [`scripts/upload-secrets-windows.ps1`](scripts/upload-secrets-windows.ps1) — cukup drag & drop `.p12` dan `.mobileprovision`, script akan mengenkripsi ke GitHub Secrets dan langsung menjalankan workflow signing.
2. **Atau manual di GitHub**: Buka **Settings → Secrets and variables → Actions** dan tambahkan 3 secrets:
   - `P12_BASE64`: isi file `.p12` dalam Base64
   - `P12_PASSWORD`: password `.p12`
   - `PROVISION_BASE64`: isi file `.mobileprovision` dalam Base64
3. Buka tab **Actions → Sign S2C Go iOS IPA (Developer Cert) → Run workflow** → download artifact **`S2CGo-Signed-IPA`** (`S2CGo-Signed.ipa`)!

---

## Struktur Proyek

```text
s2c-go/
├── assets/                     # Logo resmi S2C Go & ikon resolusi tinggi
├── ios/                        # Aplikasi iOS SwiftUI + C-FFI IDeviceBridge + PacketTunnelProvider
│   ├── project.yml             # Spesifikasi XcodeGen (skema S2CGo & S2CGoFull)
│   ├── S2CGo/                  # Kode sumber aplikasi utama iOS
│   └── S2CGoTunnelExtension/   # Built-in NEPacketTunnelProvider (10.7.0.1 loopback)
├── desktop/                    # S2C Go Desktop Companion (Node.js zero-dependency + Leaflet UI)
│   ├── server.js
│   ├── public/
│   ├── start-windows.bat
│   └── start-macos.command
└── .github/workflows/
    └── build-ios.yml           # Auto-build unsigned .ipa di GitHub Actions macos-latest
```

---

## Lisensi

Dirilis di bawah lisensi [MIT](LICENSE). Dibangun secara clean-room untuk pengujian aplikasi berbasis lokasi iOS menggunakan protokol developer terbuka.
