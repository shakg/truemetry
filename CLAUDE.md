# Truemetry
iOS measuring app: accuracy, stability and iCloud sync come first. Read docs/PRD.md before larger changes; docs/RUNNING.md has local run steps.

## Rules
- Swift 6, strict concurrency, SwiftUI, iOS 18.0+. No third-party dependencies without asking.
- Never edit .xcodeproj (it is not committed); change project.yml and run `xcodegen`.
- All geometry and measurement maths goes in Packages/MeasureCore and must have unit tests.
- MeasureCore imports only Foundation and simd. No ARKit, UIKit or SwiftUI there.
- MeasureCore maths uses stdlib `SIMD3<Double>` (`Vec3`) and its own `Matrix3`/`Matrix4`; Apple `simd` types only in `#if canImport(simd)` conversions, so the package stays testable on Linux.
- Store points in world coordinates of the capture, never pixels.
- Every measurement carries a source (surface, lidar, manual) and an error estimate.

## Commands
- Core tests: `cd Packages/MeasureCore && swift test`
- Core tests without a Mac (MeasureCore builds on Linux): `docker run --rm -v "$PWD/Packages/MeasureCore":/pkg -w /pkg swift:6.2-noble swift test`
- ExportKit tests (CSV/accuracy on Linux too; PDF code is iOS only): `cd Packages/ExportKit && swift test`
- Storage tests (macOS only, SwiftData): `cd Packages/Storage && swift test`
- Generate project: `xcodegen`
- Device build: `xcodebuild -scheme Truemetry -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build`
- Simulator build: `xcodebuild -scheme Truemetry -destination 'platform=iOS Simulator,name=iPhone 17' build`

## CI
- `.github/workflows/core.yml` runs MeasureCore tests on Linux for every PR and push to main.
- `.github/workflows/ci.yml` runs on macOS (10x minutes) only for PRs touching App/, Packages/ other than
  MeasureCore, project.yml or itself, or by manual dispatch: device build, simulator build,
  then launches the app in a simulator and uploads screenshots as the `screenshots` artifact
  and publishes them to the `ci-screenshots` branch under `<branch>/`.

## Notes
- ARKit does not run in the Simulator. Test AR code on device; use Fixtures/ bundles or
  `MeasureCore.SampleCapture` (synthetic room) for everything else.
- In the Simulator, Capture offers "Add sample capture". Launch with `-screenshot onboarding|projects|editor|export|paywall`
  to open that screen with sample data in an in-memory store (CI uses this for screenshots).
