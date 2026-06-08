Param(
    [string]$DeviceId = ""
)

Write-Host "== Install Flutter app to Android device ==" -ForegroundColor Cyan

# Ensure we run from the project root (script placed at project root)
Set-Location $PSScriptRoot

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    Write-Error "flutter not found in PATH. Please install Flutter and add to PATH."
    exit 1
}

Write-Host "Cleaning build..."
flutter clean

Write-Host "Getting packages..."
flutter pub get

if ($DeviceId -ne "") {
    Write-Host "Running on device ID: $DeviceId"
    flutter run -d $DeviceId --target lib/main.dart
} else {
    Write-Host "No device id provided — running on default/selected device."
    flutter run --target lib/main.dart
}

Write-Host "Done." -ForegroundColor Green
