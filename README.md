# Truemetry

Native iOS measuring app. See [docs/PRD.md](docs/PRD.md) and [CLAUDE.md](CLAUDE.md).

## Build

```sh
brew install xcodegen
xcodegen
open Truemetry.xcodeproj
```

CI builds every push and PR and uploads simulator screenshots as a workflow artifact.
