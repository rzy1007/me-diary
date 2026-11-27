# Build the release APK (arm64 only).
# Usage: double-click build.cmd, or run:
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\build.ps1

$ErrorActionPreference = 'Stop'
$root = 'E:\dsh-productwork'

$env:PATH = "$root\.tools\flutter\bin;$root\.tools\android\jdk_tmp\jdk17.0.21_1\bin;" + $env:PATH
$env:JAVA_HOME = "$root\.tools\android\jdk_tmp\jdk17.0.21_1"
$env:ANDROID_HOME = "$root\.tools\android\sdk"
$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
$env:ANDROID_USER_HOME = "$root\.android"
$env:GRADLE_USER_HOME = "$root\.gradle"
$env:PUB_CACHE = "$root\.pub-cache"
$env:PUB_HOSTED_URL = 'https://pub.flutter-io.cn'
$env:FLUTTER_STORAGE_BASE_URL = 'https://storage.flutter-io.cn'

# TEMP must live inside the workspace: the sandboxed java process can only write there.
$tmp = "$root\.tmp"
New-Item -ItemType Directory -Force -Path $tmp | Out-Null
$env:TEMP = $tmp
$env:TMP = $tmp

Set-Location $PSScriptRoot

Write-Host '=== flutter pub get ===' -ForegroundColor Cyan
flutter pub get

Write-Host '=== flutter build apk ===' -ForegroundColor Cyan
flutter build apk --release --target-platform android-arm64

$apk = Join-Path $PSScriptRoot 'build\app\outputs\flutter-apk\app-release.apk'
if (Test-Path $apk) {
    $mb = [math]::Round((Get-Item $apk).Length / 1MB, 1)
    Write-Host ""
    Write-Host "APK ready: $apk ($mb MB)" -ForegroundColor Green
} else {
    Write-Host 'Build failed: APK not found' -ForegroundColor Red
    exit 1
}
