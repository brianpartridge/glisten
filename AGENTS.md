# Glisten — Agent Guide

SwiftUI iOS app that gamifies tooth brushing for kids by revealing a photo as they brush.

## Build & Test

```bash
xcodebuild test -project Glisten.xcodeproj -scheme Glisten \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -only-testing:GlistenTests -quiet
```

Brushing duration is 5s in simulator, 2min on device.

## Project Layout

The Xcode project uses file-system-synchronized groups — adding `.swift` files to `Glisten/` or `GlistenTests/` auto-includes them in the correct target.

- `Models.swift` — `Profile`, `BrushingEvent`, `ImageRevealStyle`
- `ProfileManager.swift` — `@MainActor @Observable`, UserDefaults JSON persistence
- `PhotoService.swift`, `SoundManager.swift` — Device-dependent services (not unit tested)
- `*ViewModel.swift` — `@MainActor @Observable` ViewModels (one per screen)
  - `ProfileListViewModel.swift` — Root list, profile selection, child VM creation
  - `ProfileDetailViewModel.swift` — Profile hub, recent events, edit/history navigation
  - `ProfileCreationViewModel.swift` — Create/edit profile form, closure-based dismiss
  - `BrushingActivityViewModel.swift` — Timer, state machine, milestones, sound, photo loading
  - `BrushingHistoryViewModel.swift` — Grouped brushing history display
- `*View.swift` — SwiftUI views with nested `ViewState` structs
- `*Calculations.swift`, `EventGrouping.swift`, `BirthdayCheck.swift` — Pure testable logic in enum namespaces, no SwiftUI dependency

## Architecture

**MVVM** with `@Observable` ViewModels and nested `ViewState` structs.

`ProfileManager` is the single source of truth (UserDefaults JSON). Each screen view has a corresponding `@MainActor @Observable` ViewModel that owns business logic and a `ViewState: Equatable, Sendable` struct. Views read `viewModel.state.*` and call action methods. Parent ViewModels create child ViewModels for navigation and sheet presentation.

Navigation: `ProfileListView` → `ProfileDetailView` → `BrushingActivityView`.

Brushing state: `.none` → `.countdown(remaining:)` → `.brushing(elapsed:)` → `.completed`

Testable logic is extracted into pure enum-namespace functions and ViewModel unit tests. Views contain only layout and visual effects.

## Conventions

- **Swift Testing** framework (`@Test`, `#expect`), not XCTest
- `ProfileManager` and all ViewModels are `@MainActor` — test structs must be `@MainActor` too
- ProfileManager and ViewModel tests use `UserDefaults(suiteName:)` for isolation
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
