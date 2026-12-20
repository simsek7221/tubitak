# HELYX — Smart Helmet System

HELYX is a native Flutter application for Android and iOS, built for the TÜBİTAK smart helmet project.

## Platforms
- Android
- iOS

Windows and web app targets are intentionally out of scope.

## Current stage
This first commit establishes the native Flutter app interface:
- Dashboard for smoke, crash/impact, speed, acceleration and SOS status
- Location screen placeholder
- Event history placeholder
- Clear disconnected state; no simulated sensor readings

## Hardware connection planned
- BLE device name: `AKILLI_KASK`
- Service UUID: `12345678-1234-1234-1234-123456789000`
- Characteristic UUID: `12345678-1234-1234-1234-123456789001`
- JSON telemetry: smoke, crash, sos, countdown, speed, lat, lng, gps, acceleration, smokeReady, imuReady

## Build
GitHub Actions creates the native project in the cloud and builds a release Android APK. No Android Studio or Android SDK is needed on the developer's Windows PC.

iOS builds require a macOS runner and Apple signing configuration for installation/distribution.
