# Running Truemetry locally

## Prerequisites

- macOS with Xcode 26 (CI uses Xcode 26.6). Open Xcode once to install the iOS platform and a simulator.
- XcodeGen: `brew install xcodegen`. The `.xcodeproj` is not committed; it is generated from `project.yml`.

## Build and run in the Simulator

```sh
git clone https://github.com/shakg/truemetry.git
cd truemetry
xcodegen                      # creates Truemetry.xcodeproj (run again after pulling: new or removed files and project.yml changes only reach Xcode this way)
open Truemetry.xcodeproj
```

In Xcode, pick the **Truemetry** scheme and an iPhone simulator, then press Run (⌘R).

ARKit does not run in the Simulator, so:

1. Go through the two intro cards. The capture screen shows "AR isn't available here".
2. Tap **Add sample capture (LiDAR)** or **(Surface)**. This adds a synthetic room photo with known
   geometry (the picture frame is exactly 80 cm wide) and opens the editor.
3. Tap points to measure. Drag a selected measurement's points to see snapping and the loupe.

Purchases work in the Simulator through the local StoreKit file (`App/Truemetry.storekit`, already set
in the scheme). Manage test purchases in Xcode with Debug > StoreKit > Manage Transactions.
The paywall only opens after 3 real captures; sample captures don't count.

To jump straight to a screen with sample data in a throwaway in-memory store, add a launch argument
in Product > Scheme > Edit Scheme > Run > Arguments: `-screenshot editor`
(or `onboarding`, `projects`, `export`, `paywall`). Remove it to use your real data again.

From the command line instead of Xcode:

```sh
xcodebuild -scheme Truemetry -destination 'platform=iOS Simulator,name=iPhone 17' build
```

## Run on an iPhone

AR capture, LiDAR, iCloud sync and real purchases need a device.

1. Connect the iPhone, enable Developer Mode (Settings > Privacy & Security), and select it in Xcode.
2. Target **Truemetry** > Signing & Capabilities: tick "Automatically manage signing" and pick your Team.
3. Bundle ID: `app.truemetry.Truemetry` must be registered to your team. If Xcode says it is taken,
   change it in `project.yml` (`bundleIdPrefix` and `PRODUCT_BUNDLE_IDENTIFIER`), run `xcodegen` again,
   and re-select your Team (regenerating resets it).
4. iCloud: the app uses the container `iCloud.app.truemetry.Truemetry`. With a paid developer account,
   Xcode creates it when you add it under Signing & Capabilities > iCloud. If you changed the bundle ID,
   change the container in `project.yml` (entitlements) and in `Store.cloudContainerID`
   (`Packages/Storage/Sources/Storage/Store.swift`) to match.
5. Run (⌘R). The first launch asks for camera access.

**Free (personal) Apple accounts** can't sign apps with iCloud or Push. To run anyway, delete the
`entitlements:` block for the Truemetry target in `project.yml` locally, run `xcodegen`, and don't commit
that change. Then turn off **Settings > iCloud sync** in the app; data stays on the device.

Device test checklist:

- Surface mode (e.g. iPhone 16e): sweep the floor, then a wall; shutter is enabled once tracking is normal.
- LiDAR (Pro models): the centre ring shows distance, green at 0.5 to 3 m.
- Live: aim the reticle, tap + twice for a distance; it is saved with the next photo.
- Level (LiDAR): pick Level, aim at a table, then tilt a board or book; the angle, slope and high-side arrow
  follow it, and the bubble turns green within ±. Walls read off plumb. Non-LiDAR phones show "Needs LiDAR".
- Editor: values show Surface or LiDAR and ±; "Can't measure here" explains refusals.
- Type a steel-tape value under Tape value on distances, then Export > Accuracy log for `docs/accuracy/`.

## Tests

```sh
cd Packages/MeasureCore && swift test     # geometry and measurement maths
cd Packages/ExportKit && swift test       # CSV and accuracy log
cd Packages/Storage && swift test         # SwiftData models (macOS only)
```

Without a Mac, MeasureCore and ExportKit tests also run on Linux:

```sh
docker run --rm -v "$PWD/Packages":/pkgs -w /pkgs/MeasureCore swift:6.2-noble swift test
```
