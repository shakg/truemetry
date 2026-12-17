# Truemetry

Native iOS measuring app. See [docs/PRD.md](docs/PRD.md) and [CLAUDE.md](CLAUDE.md).

## Build

```sh
brew install xcodegen
xcodegen
open Truemetry.xcodeproj
```

CI builds every push and PR and uploads simulator screenshots as a workflow artifact.

See [docs/RUNNING.md](docs/RUNNING.md) to build, run in the Simulator or on an iPhone, and run tests.
