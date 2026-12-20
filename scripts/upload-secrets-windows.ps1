<#
.SYNOPSIS
  Upload .p12 dan .mobileprovision Anda secara aman ke GitHub Repository Secrets
  (terberry9/s2c-go) lalu otomatis menjalankan workflow Sign S2C Go iOS IPA.
  File sertifikat TIDAK pernah disimpan di git.
#>

$ErrorActionPreference = "Stop"

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host "  S2C Go — Secure GitHub Secrets Uploader (.p12 + .prov)  " -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host ""

if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
  Write-Host "[ERROR] GitHub CLI (gh) tidak ditemukan." -ForegroundColor Red
  exit 1
}

$repo = Read-Host "Repository GitHub (tekan Enter untuk default: terberry9/s2c-go)"
if ([string]::IsNullOrWhiteSpace($repo)) { $repo = "terberry9/s2c-go" }

$p12Path = (Read-Host "Path lengkap file .p12 (bisa drag & drop file ke jendela ini)").Trim('"').Trim("'")
if (-not (Test-Path $p12Path)) {
  Write-Host "[ERROR] File .p12 tidak ditemukan: $p12Path" -ForegroundColor Red
  exit 1
}

$provPath = (Read-Host "Path lengkap file .mobileprovision (bisa drag & drop)").Trim('"').Trim("'")
if (-not (Test-Path $provPath)) {
  Write-Host "[ERROR] File .mobileprovision tidak ditemukan: $provPath" -ForegroundColor Red
  exit 1
}

$p12PassSecure = Read-Host "Password file .p12 (kosongkan jika tidak ada password)" -AsSecureString
$bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($p12PassSecure)
$p12Password = [System.Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr)
[System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)

Write-Host ""
Write-Host "Meng-encode sertifikat ke Base64 secara lokal..." -ForegroundColor Yellow
$p12B64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($p12Path))
$provB64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($provPath))

Write-Host "Mengunggah Secrets terenkripsi ke $repo ..." -ForegroundColor Yellow
$p12B64 | gh secret set P12_BASE64 -R $repo
$provB64 | gh secret set PROVISION_BASE64 -R $repo
if (-not [string]::IsNullOrEmpty($p12Password)) {
  $p12Password | gh secret set P12_PASSWORD -R $repo
} else {
  gh secret delete P12_PASSWORD -R $repo 2>$null
}

Write-Host ""
Write-Host "[OK] Semua Secrets berhasil tersimpan aman di GitHub!" -ForegroundColor Green

$runNow = Read-Host "Jalankan auto-sign S2CGo-Signed.ipa sekarang? (Y/n)"
if ($runNow -ne "n" -and $runNow -ne "N") {
  gh workflow run sign-ios.yml -R $repo
  Write-Host "[OK] Workflow Sign S2C Go iOS IPA sudah dimulai!" -ForegroundColor Green
  Write-Host "Pantau & download S2CGo-Signed.ipa di: https://github.com/$repo/actions/workflows/sign-ios.yml" -ForegroundColor Cyan
}
