# Glisten — Agent Guide

SwiftUI iOS app that gamifies tooth brushing for kids by revealing a photo as they brush.

## Build & Test

```bash
xcodebuild test -project Glisten.xcodeproj -scheme Glisten \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -only-testing:GlistenTests -quiet
```

Brushing duration is 5s in simulator, 2min on device.

## Project Layout

The Xcode project uses file-system-synchronized groups — adding `.swift` files to `Glisten/` or `GlistenTests/` auto-includes them in the correct target.

- `Models.swift` — `Profile`, `BrushingEvent`, `ImageRevealStyle`
- `ProfileManager.swift` — `@MainActor` ObservableObject, UserDefaults JSON persistence
- `BrushingActivityView.swift` — Core brushing experience (~950 lines): timer, 8 reveal effects, confetti
- `*Calculations.swift`, `EventGrouping.swift`, `BirthdayCheck.swift` — Pure testable logic in enum namespaces, no SwiftUI dependency
- `PhotoService.swift`, `SoundManager.swift` — Device-dependent services (not unit tested)

## Architecture

`ProfileManager` is the single source of truth (UserDefaults JSON). Views take it as `@ObservedObject`. Navigation: `ProfileListView` → `ProfileDetailView` → `BrushingActivityView`.

Brushing state: `.none` → `.countdown(remaining:)` → `.brushing(elapsed:)` → `.completed`

Testable logic is extracted into pure enum-namespace functions. Views delegate to these; tests cover the pure functions.

## Conventions

- **Swift Testing** framework (`@Test`, `#expect`), not XCTest
- `ProfileManager` is `@MainActor` — tests must be too
- ProfileManager tests use `UserDefaults(suiteName:)` for isolation
- `BirthdayCheck` and `EventGrouping` accept injectable parameters for deterministic tests
- `ProfileColor` raw values are capitalized (`"Blue"`) and `ImageRevealStyle` uses display strings (`"Slide Up"`)
- Profile decoding is backward-compatible — `birthday` uses `decodeIfPresent` with fallback

## Adding a Reveal Style

1. Add case to `ImageRevealStyle` in `Models.swift`
2. Add calculation to `RevealEffectCalculations.swift`
3. Add branch in `BrushingActivityView.revealedImage(_:in:)`
4. Add tests in `RevealEffectCalculationsTests.swift` and `ImageRevealStyleTests.swift`

## Pitfalls

- Prefer extracting logic from `BrushingActivityView` into calculation enums rather than adding inline code
- iPhone-only, portrait-locked (except `FullscreenPhotoView`); orientation controlled via `AppDelegate.orientationLock`
