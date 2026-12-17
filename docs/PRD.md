# Truemetry (working name) — Product Requirements

Dec 16, 2026 · @ishak

## Overview

The app is an iOS measuring tool built on three promises: accurate measurements with an honest error on every value, an app that never crashes or loses work, and free iCloud sync across iPhone and iPad. It works on every ARKit iPhone; LiDAR iPhones and iPad Pros get a precision mode.

**Problem.** Tradespeople, estimators and renovators measure on site, then lose context: numbers on paper don’t say where they were taken, and a missed dimension means a second visit. Existing photo-measure apps make the user calibrate every photo by hand against a known reference, which is the most common complaint about the category leader, ImageMeter.

**Pitch.** Measurements you can trust. Every value shows its source and its ±, the app is fast and stable, and every project is backed up and synced through the user’s own iCloud with no account or server. Measuring a saved photo later is one feature among others, not the headline.

**Positioning vs ImageMeter**

|  | ImageMeter | Our app |
| --- | --- | --- |
| Accuracy shown to the user | No error shown | Source badge and ± on every value |
| Scale | Manual reference per photo | Automatic, from ARKit surfaces or LiDAR depth |
| Data safety and sync | Local only unless on the paid Business subscription; users report lost projects | Free iCloud sync and backup, on by default |
| Stability target | Users report crashes after updates | 99.5% crash-free sessions, release gate |
| Measure a saved photo later | Only after calibration | Yes, from saved surfaces or depth |
| Platform focus | Android first, iOS recent | iOS native, iPhone and iPad |
| Bluetooth lasers | Broadest support | Not in v1, planned for v2 |

## Name

Recommended name: **Truemetry** (true + measurement). It carries the product promise, accurate numbers you can trust, and a December 2026 search found no app with that name.

| Name | Why it fits | Conflicts found (web and App Store search) | Verdict |
| --- | --- | --- | --- |
| Truemetry | Says accuracy; sounds technical like geometry or telemetry; short .app domain likely | No app found; “TrueMetrics” is used by unrelated analytics companies | First choice |
| Datum | The reference point all measurements start from; trades and engineers know the word | No measuring app found, but it is a common word used by many companies | Backup; weak trademark, noisy search |
| Verimetric | “Veri” (true) + metric | No app found; similar names in metrology software (Verisurf) | Third option |
| Caliper / Calipr | Precision tool name | Taken: [Calipers Tape Measure](https://apps.apple.com/us/app/-/id6445826923) and [Caliper: Level, Ruler & Angle](https://apps.apple.com/app/id6794116622) | Dropped |
| TrueMeasure | Says accuracy | Taken: [TrueMeasure: AR Camera Planner](https://apps.apple.com/sa/app/id6451133647) | Dropped |
| Metron | Greek for measure | Used for [SOLA laser distance meters](https://apps.apple.com/nl/app/sola-measures/id1491473333?l=en-GB), a future integration partner | Dropped |
| Squarely | Trades feel | Too close to [MeasureSquare](https://apps.apple.com/us/app/-/id845027391), a flooring measuring app | Dropped |

Suggested App Store listing: **Truemetry: Precise AR Measure**, subtitle “Accurate, synced, never lost”.

Before committing, check:

- [ ] Domain: truemetry.app and truemetry.com at a registrar.
- [ ] Trademark search in launch markets (USPTO, EUIPO) for class 9 software.
- [ ] Reserve the name in App Store Connect by creating the app record.
- [ ] Social handles on X, Instagram, TikTok.

## Goals, non-goals and success metrics

v1 succeeds if a first-time user gets a correct measurement in under 2 minutes and 5% of installs buy Pro.

**Goals (v1)**

- Accurate: meet the Accuracy targets on both tiers, and show an honest source badge and ± on every value.
- Stable: 99.5% or more crash-free sessions; no data loss on update, reinstall or new phone.
- Synced: every project backed up and synced through the user’s iCloud, free and on by default.
- Measure lengths, heights, areas and angles live in AR on any ARKit iPhone or iPad.
- Export a professional PDF report, annotated images and CSV.
- Feature: add or change measurements on a saved capture later; on LiDAR devices, at any point in the photo.

**Non-goals (v1)**

- Bluetooth laser meters (v2).
- DXF/DWG or CAD export (v2).
- Full room scanning or floor plans (RoomPlan territory).
- Android, web or Mac apps.
- Team accounts, shared projects or any backend server.
- Measuring imported photos that have no AR data (v1.1, by manual reference).

**Success metrics (first 90 days after launch)**

| Metric | Target |
| --- | --- |
| Time from first launch to first saved measurement | Median under 2 min |
| Install to Pro purchase | 5% or more |
| Refund rate on Pro | Under 3% |
| Crash-free sessions | 99.5% or more |
| App Store rating | 4.5 or higher |
| Day-7 retention | 25% or more |

## Target users and use cases

The first buyers are small-trade professionals who quote from site visits; homeowners and renovators are the volume audience.

| User | Job to be done | What they export |
| --- | --- | --- |
| Handyman or installer (windows, blinds, flooring, kitchens) | Measure on the first visit, quote without a return trip | PDF of annotated photos to the customer or supplier |
| Estimator or site manager | Document existing conditions for the office and designers | PDF report, CSV of measurements |
| Interior designer or architect | Capture a space for later design work | Annotated images, PDF |
| Homeowner or renter | Check if furniture fits, plan a renovation, record a home | Annotated photo |

**Core use cases**

1. Measure a wall, window or opening live, save it as a photo with dimensions.
2. Back at the office, open yesterday’s photo and add a dimension that was missed.
3. Combine a site visit’s photos into one branded PDF for a quote.
4. Check the angle of a wall, roof pitch or stair against level.

## Device tiers

One app, two capability tiers chosen at runtime with `ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth)`. The App Store cannot filter downloads by LiDAR, so the app must work well on both.

| Capability | Surface mode (all ARKit devices) | Precision mode (LiDAR) |
| --- | --- | --- |
| Devices | Every iPhone and iPad that runs ARKit and the minimum iOS, e.g. iPhone 16e, 17, Air | iPhone 12 Pro to 17 Pro and Pro Max; iPad Pro 11-inch 2nd gen and later; iPad Pro 12.9-inch 4th gen and later; iPad Pro 13-inch M4 and M5 |
| Live measuring | After a short scan to find surfaces | Instant, no scan |
| Measure later | Points on saved surfaces (floor, walls, tables) | Any point with valid depth in the photo |
| Edges and corners | From surface intersections only | Plane-fit on depth, then plane intersections |
| Measurement badge | Surface | LiDAR |
| Expected accuracy (to validate in M0) | About 2 to 3 cm at 0.5 to 3 m | About 1 cm at 0.5 to 3 m |

Both tiers get the same price, features, exports and sync. Precision mode is shown as a bonus, never as a missing feature on other phones.

Test devices: iPhone 16e (Surface mode) and one LiDAR device. A used iPhone 12 Pro is the cheapest LiDAR option.

## Core user flows

Every flow starts from one screen: the project list with a large capture button.

**1. First launch**

1. Two-screen intro: “Measurements you can trust” and a 5-second clip of a live measurement with its ±.
2. Camera permission prompt with a one-line reason.
3. The app detects the tier silently and opens the capture screen inside a default “My first project”.
4. Coach overlay: sweep the floor, then the wall (needed for wall detection without LiDAR).

**2. Capture and measure live**

1. User points the phone; detected surfaces show as a light grid, LiDAR shows a depth quality ring.
2. User picks a tool (distance, path, height, area, angle, circle); it stays selected.
3. User aims the centre reticle and taps + for each point; the value appears live with its badge and ± error. The reticle snaps to existing points.
4. Quick check: read the value and close; nothing is saved.
5. To keep it: tap Save. The app saves the capture bundle with every live measurement and stays on the camera. The saved photo opens in the editor with the same labels and can be measured further.

**3. Measure later**

1. Open a project, open a capture.
2. Pick a tool (distance, height, area, angle) and tap points on the photo.
3. Points snap to surfaces, edges and corners. A point with no surface or depth shows “Can’t measure here” and why.

**4. Export**

1. From a capture or a whole project, tap Export.
2. Choose PDF report, images or CSV; preview the PDF.
3. Share sheet: Mail, Files, WhatsApp, AirDrop.

**5. Upgrade**

1. After the 3rd free capture, the 4th shutter tap opens the paywall.
2. One-time Pro purchase, or Restore. Existing captures stay viewable and exportable for free.

## Functional requirements

All items are required for launch unless marked (P1), which ships only if M3 has room.

**Capture (CAP)**

- CAP-1: Live AR view with horizontal and vertical plane detection; detected surfaces drawn as a subtle grid.
- CAP-2: LiDAR devices enable `sceneDepth` (smoothed) and show a range and quality indicator: good at 0.5 to 3 m, warning beyond.
- CAP-3: Shutter saves a capture bundle: high-resolution photo, camera intrinsics, camera transform, all plane anchors, and on LiDAR the depth and confidence maps.
- CAP-4: Tracking state shown in plain words (“Move slowly”, “Point at the floor first”); shutter disabled while tracking is not normal.
- CAP-5: Saving a capture takes under 1 s on an iPhone 12 Pro and never blocks the AR view.
- CAP-6 (P1): Store the LiDAR scene mesh in the bundle as a fallback for curved surfaces.

**Measure (MEA)**

- MEA-1: Tools: distance (2 points), polyline length, height (vertical from a floor point), area (polygon on one surface), angle (3 points). The angle between two surfaces is removed for now; saved ones still show and export.
- MEA-2: Works live in AR and later on the saved photo with the same tools.
- MEA-3: Snapping to surface edges, corners (2 or 3 plane intersections) and existing points; a magnifier loupe while dragging.
- MEA-4: Every value shows a source badge (Surface or LiDAR) and an estimated error (±).
- MEA-5: Points that can’t be resolved are refused with a reason, never guessed.
- MEA-6: Manual override: user types a tape-measured value; it is shown as “Manual” and kept in exports.
- MEA-7: Units: mm, cm, m, in, ft-in with fractions (1/16); default from device locale.
- MEA-8: Spirit level tool in the live AR view (LiDAR only: ARKit planes are always level or plumb, so the tilt comes from a plane fit to depth): for the surface under the reticle, the angle off level (floors, tables, shelves) or off plumb (walls, doors), slope (mm/m or in/ft), ± and source, a bubble, and an arrow to the high side. Not saved as a measurement.

**Annotate (ANN)**

- ANN-1: Label per measurement, colour (8 presets), line thickness (3 presets).
- ANN-2: Text notes pinned to a point on the photo.
- ANN-3: Undo and redo for every edit.
- ANN-4 (P1): Freehand pen and arrow.

**Projects (PRJ)**

- PRJ-1: Projects hold captures; rename, delete, reorder, search by name and label.
- PRJ-2: Capture list shows thumbnail, date, measurement count and tier badge.
- PRJ-3: Delete moves to Recently Deleted for 30 days.

**Sync (SYN)**

- SYN-1: iCloud sync through CloudKit private database; on by default when iCloud is signed in.
- SYN-2: Works fully offline; syncs when online; last-writer-wins per measurement.
- SYN-3: Large files (photo, depth) stored as external assets; the list loads before images arrive.
- SYN-4: Settings shows sync status and iCloud storage used by the app.

**Export (EXP)**

- EXP-1: PDF report: cover (project name, date, optional company name and logo), one capture per page with its measurement table, and a summary table.
- EXP-2: Annotated JPEG or PNG at full resolution, with or without the measurement table burned in.
- EXP-3: CSV: project, capture, label, type, value, unit, source, error.
- EXP-4: Share sheet for all exports; PDF preview before sharing.
- EXP-5: Report styling is clean, print-ready on A4 and US Letter.

**Monetization (PAY)**

- PAY-1: Free: 3 captures with all features. Pro: unlimited captures, one-time purchase (StoreKit 2 non-consumable).
- PAY-2: Restore purchases; Family Sharing on.
- PAY-3: Captures made in the free tier stay viewable, editable and exportable after the limit.

## Accuracy and quality

The product promise is “trustworthy to the centimetre”; the M0 spike must prove these targets before UI work starts.

| Condition | Surface mode target | Precision mode target |
| --- | --- | --- |
| Flat surface, 0.5 to 3 m, good light | Median error 2 cm or less, 95th percentile 4 cm | Median 1 cm or less, 95th percentile 2 cm |
| Edge or corner point | Median 3 cm or less | Median 1.5 cm or less |
| Angle between two surfaces | Within 2 degrees | Within 1 degree |
| Beyond 3 m or low light | Allowed, with a visible warning and wider ± | Same |

**Test protocol (M0 and every release)**

- 30 reference distances measured with a steel tape: 10 each at about 1, 2 and 3 m, mixed wall, floor, table, door and window.
- Each measured live and later from the saved photo, on iPhone 16e and one LiDAR device.
- Results logged to CSV in the repo; a release fails if a median regresses by more than 20%.

**Quality bars**

- The ± shown must contain the true value at least 90% of the time in the test set.
- Crash-free sessions 99.5% or more; capture save under 1 s; cold start under 1.5 s on iPhone 12 Pro.
- No measurement is ever shown without a source badge.

## Technical architecture

A native Swift app with no backend: all measurement math lives in a pure-Swift package that runs unit tests on a Mac, and only a thin layer touches ARKit.

**Stack**

- Swift 6 with strict concurrency, SwiftUI, minimum iOS 18.0.
- ARKit for tracking, planes and depth; RealityKit `ARView` for the live overlay.
- SwiftData with CloudKit for storage and sync; StoreKit 2 for the Pro unlock.
- `UIGraphicsPDFRenderer` for reports; `simd` and Accelerate for math.
- No third-party dependencies in v1. Xcode project generated by XcodeGen from `project.yml`, so code agents never edit `.pbxproj` files.

**Modules (local Swift packages)**

| Module | Depends on | Holds | Tested how |
| --- | --- | --- | --- |
| MeasureCore | Foundation, simd only | Geometry types, ray-plane maths, RANSAC plane fit, depth sampling, error model, unit formatting, capture bundle codec | `swift test` on macOS with synthetic scenes |
| CaptureKit | MeasureCore, ARKit | AR session, tier detection, live raycasts, writing capture bundles | On device only |
| Storage | MeasureCore, SwiftData | Models, CloudKit container, file assets | Unit tests with in-memory store |
| ExportKit | MeasureCore, UIKit | PDF, image and CSV renderers | Snapshot tests of PDFs |
| App | All | SwiftUI screens, navigation, paywall, settings | UI tests on simulator with fixture bundles |

**Capture bundle (one folder per capture)**

```
capture-<uuid>/
  photo.heic           // high-res frame from captureHighResolutionFrame
  meta.json            // schemaVersion, deviceModel, tier, createdAt,
                       // imageSize, intrinsics 3x3 (photo resolution),
                       // cameraTransform 4x4 (world), trackingState
  planes.json          // [{id, alignment, classification,
                       //   transform 4x4, extent, boundary [[x,z]]}]
  depth.f16            // LiDAR only: 256x192 Float16 metres, row-major
  confidence.u8        // LiDAR only: 256x192 UInt8, 0 low / 1 mid / 2 high
  mesh.bin             // P1: LiDAR scene mesh
```

**Data model (SwiftData)**

CloudKit requires every property to be optional or defaulted, no unique constraints, and optional relationships with inverses.

| Entity | Key fields |
| --- | --- |
| Project | id, name, createdAt, updatedAt, sortIndex, captures |
| Capture | id, project, createdAt, tier, thumbnail, bundle files as external-storage Data, measurements, notes |
| Measurement | id, capture, type, label, colorIndex, pointsWorld (encoded SIMD3 array), source (surface, lidar, manual), value (SI units), errorEstimate, manualValue, updatedAt |
| Note | id, capture, text, pointWorld |

Points are stored in the capture’s own world frame, never as pixels. Drawing reprojects them through the saved intrinsics and transform, so better solvers later can recompute old measurements.

**Measurement maths (MeasureCore)**

1. Pixel to ray: unproject the tapped pixel with the inverse intrinsics, convert to ARKit camera axes (x right, y up, z backward), then transform to world. Keep all maths in the sensor’s landscape pixel space and rotate only at the UI layer.
2. Surface hit: intersect the ray with every saved plane; accept hits inside the plane boundary plus 5 cm; nearest hit wins.
3. Depth hit (LiDAR): take a 9 by 9 window of high-confidence depth around the pixel, unproject to 3D, fit a plane with RANSAC (1 cm threshold) plus least squares, intersect the ray with that plane. If the fit’s RMS exceeds 1.5 cm, fall back to bilinear depth with a wider error.
4. Edges and corners: fit planes on both sides of an edge; the edge is their intersection line, a corner is three planes meeting.
5. Error model: per-point sigma = a + b × camera distance + fit RMS, plus a tracking term in Surface mode; the ± shown is 2 sigma combined over the points. Fit a and b from M0 test data.

## UX principles and screens

The app should feel like the iOS Camera app with a ruler built in: one hand, few taps, no setup.

**Principles**

- First measurement in under 2 minutes with no tutorial reading.
- One primary action per screen; secondary actions in a bottom toolbar.
- Thumb reach: every control used while measuring sits in the bottom third.
- Tell the truth: badges, ± and plain-word warnings instead of fake precision.
- Glove-friendly hit targets, at least 44 pt; haptic tick on snap.
- Native look: SF Symbols, system fonts, light and dark mode, Dynamic Type, VoiceOver labels on all controls.

**Screens (v1)**

| Screen | Purpose | Key elements |
| --- | --- | --- |
| Onboarding | Explain the promise, get camera permission | 2 cards, permission prompt |
| Projects | Home: list and create projects | Search, project cards, large capture button |
| Project | Captures in one project | Thumbnail grid, export button, rename |
| Capture | Live AR measuring and shutter | AR view, surface grid, quality ring (LiDAR), tool picker, shutter |
| Editor | Measure later on a saved photo | Zoomable photo, tool picker, loupe, measurement list drawer |
| Measurement detail | Edit one measurement | Label, colour, value, source, ±, manual override |
| Export | Pick format and preview | Format picker, PDF preview, share |
| Paywall | Sell Pro | Value bullets, price, buy, restore |
| Settings | Units, report branding, sync status | Unit picker, company name and logo, iCloud status, about |

## Monetization

Free download, 3 free captures, then a one-time Pro unlock at the same price on every device.

- Why not paid upfront: the App Store can’t restrict downloads to LiDAR devices, paid apps get far fewer downloads, and pay-before-trying apps see higher refund rates.
- Pro price: test $14.99 to $24.99 in the US (ImageMeter users paid about $20 for Pro); local price tiers elsewhere.
- Launch offer: 30% off Pro for the first 2 weeks.
- No subscription in v1. A later Team tier (shared projects, branded templates, laser support) can be a subscription.
- No ads, no tracking SDKs; App Privacy label: no data collected.

## Milestones

*Diagram: Launch in about 12 weeks, gated on accuracy first (v1 roadmap · 4 milestones, 3 gates)*

No UI work starts until M0 proves the accuracy targets; if Surface mode misses, v1 limits it to live measuring and surfaces only.

**Exit criteria**

- M0: MeasureCore tests green; 30 tape readings per device logged; medians meet the Accuracy table.
- M1: All flows 1 to 3 work on both test devices; every measurement shows source and ±.
- M2: PDF, image and CSV exports match spec; sync works across iPhone and iPad; purchase and restore work in sandbox.
- M3: 20 TestFlight users, crash-free 99.5% or more, no open P0 bugs, App Store approval.

## Risks and open questions

| Risk | Impact | Mitigation |
| --- | --- | --- |
| Surface mode accuracy misses target | Bad reviews from non-Pro users | M0 gate; show wider ± honestly; restrict measure-later to surfaces |
| Wall detection fails on blank walls without LiDAR | Users can’t measure walls | Onboarding sweep (floor first); manual override value |
| iCloud storage fills with photos and depth | Sync stops silently | HEIC photos, Float16 depth; show storage used; warn at 80% |
| ImageMeter adds automatic scale on iOS | Lost differentiation | Our edge is proven accuracy, stability and free sync, not one feature; ship fast |
| Paywall at 3 captures feels stingy | Low conversion, angry reviews | Test 3 vs 5 in TestFlight; never lock existing captures |

**Open questions**

- Final app name and domain (shortlist above).
- Pro price point and whether to localise by region at launch.
- Minimum iOS: 18.0, or 17.0 to reach older devices?
- Report languages at launch: English only, or which other languages first?

## Claude Code kickoff

Start Claude Code in an empty repo with this PRD saved as `docs/PRD.md` and the CLAUDE.md below; the first session builds M0’s math core and test harness.

**Repo layout**

```
truemetry/
  project.yml              # XcodeGen spec (app target, test targets)
  CLAUDE.md
  docs/PRD.md
  docs/accuracy/           # M0 tape-measure results, CSV per device
  App/                     # SwiftUI app target
  Packages/
    MeasureCore/           # pure Swift, swift test on macOS
    CaptureKit/            # ARKit
    Storage/               # SwiftData + CloudKit
    ExportKit/             # PDF, image, CSV
  Fixtures/                # sample capture bundles for tests and previews
```

**CLAUDE.md (starting point)**

```markdown
# Truemetry
iOS measuring app: accuracy, stability and iCloud sync come first. Read docs/PRD.md before larger changes.

## Rules
- Swift 6, strict concurrency, SwiftUI, iOS 18.0+. No third-party dependencies without asking.
- Never edit .xcodeproj; change project.yml and run `xcodegen`.
- All geometry and measurement maths goes in Packages/MeasureCore and must have unit tests.
- MeasureCore imports only Foundation and simd. No ARKit, UIKit or SwiftUI there.
- Store points in world coordinates of the capture, never pixels.
- Every measurement carries a source (surface, lidar, manual) and an error estimate.

## Commands
- Core tests: `cd Packages/MeasureCore && swift test`
- Generate project: `xcodegen`
- Build: `xcodebuild -scheme Truemetry -destination 'generic/platform=iOS' build`
- UI tests: `xcodebuild test -scheme Truemetry -destination 'platform=iOS Simulator,name=iPhone 16e'`

## Notes
- ARKit does not run in the Simulator. Test AR code on device; use Fixtures/ bundles for everything else.
```

**First tasks for Claude Code (M0)**

- [ ] Scaffold the repo, `project.yml`, the four packages and an empty SwiftUI app that builds.
- [ ] MeasureCore: geometry types, pixel-to-ray, ray-plane intersection, plane boundary test, with tests.
- [ ] MeasureCore: RANSAC plus least-squares plane fit on depth windows, edge and corner solvers, with synthetic-scene tests.
- [ ] MeasureCore: capture bundle codec (read and write meta, planes, depth, confidence) with round-trip tests.
- [ ] CaptureKit: AR session, tier detection, shutter that writes a bundle to Documents.
- [ ] Debug app screen: open a bundle, tap two points, show distance, source and error.
- [ ] Accuracy logger: save each test reading with the tape value to CSV for `docs/accuracy/`.

**Kickoff prompt**

```
Read docs/PRD.md and CLAUDE.md. Plan milestone M0 only. Scaffold the repo
and packages, then implement MeasureCore with full unit tests before any
ARKit code. Show me the plan before writing code.
```
