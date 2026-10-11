# Glisten — Agent Guide

SwiftUI iOS app that gamifies tooth brushing for kids by revealing a photo as they brush.

## Build & Test

### Package tests (headless, no simulator needed — run this first)

```bash
swift test --package-path GlistenPackage
```

All models, ViewModels, calculations, and business logic live in `GlistenPackage` and run on macOS without a simulator.

### Xcode tests (simulator required — views and UIKit integration)

```bash
xcodebuild test -workspace Glisten.xcworkspace -scheme Glisten \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -only-testing:GlistenTests -quiet
```

The `GlistenTests` target is currently empty — all tests have moved to the package. The Xcode scheme still exists for future view-layer or UIKit integration tests.

Brushing duration is 5s in simulator, 2min on device. Tests always pass `brushingDuration: 5` explicitly to `BrushingActivityViewModel` for environment independence.

## Project Layout

```
Glisten.xcworkspace          ← Open this, not the .xcodeproj
GlistenPackage/              ← Local SPM package; all logic and tests
  Sources/GlistenCore/       ← Models, ViewModels, calculations, services
  Tests/GlistenCoreTests/    ← All unit tests (headless)
Glisten/                     ← Xcode app target (views + UIKit glue only)
  *View.swift                ← SwiftUI views
  GlistenApp.swift           ← App entry point, wires real services into VMs
  PhotoService.swift         ← RealPhotoService (UIKit/Photos)
  SoundManager.swift         ← Conforms to SoundManagerProtocol from package
  Profile+UIKit.swift        ← avatarImage: UIImage? extension on Profile
```

The Xcode project uses file-system-synchronized groups — adding `.swift` files to `Glisten/` auto-includes them in the app target.

### GlistenCore (package) contains

- `Models.swift` — `Profile`, `BrushingEvent`, `ImageRevealStyle`, `BrushingReminder`
- `ProfileColor.swift` — `ProfileColor` enum with SwiftUI `Color` properties
- `ProfileManager.swift` — `@MainActor @Observable`, UserDefaults JSON persistence
- `BrushingState.swift` — `BrushingState` enum (`.none` → `.countdown` → `.brushing` → `.completed`)
- `*ViewModel.swift` — `@MainActor @Observable` ViewModels (one per screen)
  - `ProfileListViewModel.swift` — Root list, profile selection, child VM creation
  - `ProfileDetailViewModel.swift` — Profile hub, recent events, edit/history navigation
  - `ProfileCreationViewModel.swift` — Create/edit profile form, closure-based dismiss
  - `BrushingActivityViewModel.swift` — Timer, state machine, milestones, sound, photo loading
  - `BrushingHistoryViewModel.swift` — Grouped brushing history display
  - `RewardsShopViewModel.swift` — Token storefront, item availability, purchase confirmation
- `RewardItem.swift` — Catalog of purchasable items (title, icon, cost)
- `StreakKeeperCalculations.swift` — Finds the most recent repairable streak gap and builds synthetic events
- `*Calculations.swift`, `EventGrouping.swift`, `BirthdayCheck.swift` — Pure testable logic in enum namespaces
- `PhotoService.swift` — `PhotoService` protocol + `FakePhotoService` for tests
- `BrushingActivityViewModel.swift` also defines `SoundManager` protocol + `FakeSoundManager`
- `NotificationScheduler.swift` — `NotificationScheduler` protocol + `FakeNotificationScheduler` + `RealNotificationScheduler`

## Architecture

**MVVM** with `@Observable` ViewModels and nested `ViewState` structs.

`ProfileManager` is the single source of truth (UserDefaults JSON). Each screen has a corresponding `@MainActor @Observable` ViewModel that owns business logic and a `ViewState: Equatable, Sendable` struct. Views read `viewModel.state.*` and call action methods. Parent ViewModels create child ViewModels for navigation and sheet presentation.

Navigation: `ProfileListView` → `ProfilePagerView` (horizontal page `TabView`, one `ProfileDetailView` per profile, swipe to switch kids) → `BrushingActivityView`. The pager owns the per-profile `ProfileDetailViewModel`s, draws the single ambient background (pages pass `showsBackground: false`), and syncs the visible page to `NavigationStore` via `ProfileListViewModel.pageSelected(id:)`.

Brushing state: `.none` → `.countdown(remaining:)` → `.brushing(elapsed:)` → `.completed`

Tokens and rewards: `TokenCalculations` decides what to credit after a brush. `ProfileManager` owns the ledger (`tokenBalance`, `addLedgerEntries`) and redemption (`redeemStreakKeeper`, transactional). The shop is reached from the token panel on `ProfileDetailView` → `RewardsShopView`. See `Rewards.md` for product rules.

### Dependency injection at UIKit boundaries

Types that need UIKit or system services are injected into ViewModels as protocols/closures rather than accessed directly. This keeps the package headless-compatible:

- `SoundManager` — injected into `BrushingActivityViewModel`; `RealSoundManager` conforms in the Xcode target; `FakeSoundManager` is the default (used in tests/previews)
- `NotificationScheduler` — injected into all VMs that schedule notifications; `FakeNotificationScheduler` is the default (used in tests); `RealNotificationScheduler.shared` is passed from `GlistenApp`
- `PhotoService` — protocol in package; `RealPhotoService` in Xcode target; `FakePhotoService` in package for tests
- UIKit closures — `onSetIdleTimerDisabled`, `onObserveBackground`, etc. are injected as optional closures; views provide them, tests omit them

### UIImage boundary

`Profile.avatarImageData: Data?` stores avatar image bytes. `Profile+UIKit.swift` (Xcode target only) adds `var avatarImage: UIImage?`. ViewModels work with `Data`; views convert with `UIImage(data:)`.

## Naming conventions

### Protocols and implementations

- **Protocol**: plain noun — `SoundManager`, `NotificationScheduler`, `PhotoService`
- **Real implementation**: `Real` prefix — `RealSoundManager`, `RealNotificationScheduler`, `RealPhotoService`
- **Test/preview/stub implementation**: `Fake` prefix — `FakeSoundManager`, `FakeNotificationScheduler`, `FakePhotoService`

Do not use `Protocol` or `ing` suffixes for protocol names (`SoundManagerProtocol`, `NotificationScheduling` are wrong). Do not use `NoOp`, `Test`, or `Mock` prefixes for test implementations.

## Conventions

- **Swift Testing** framework (`@Test`, `#expect`), not XCTest
- `ProfileManager` and all ViewModels are `@MainActor` — test structs must be `@MainActor` too
- ProfileManager and ViewModel tests use `UserDefaults(suiteName:)` for isolation
- `BirthdayCheck` and `EventGrouping` accept injectable parameters for deterministic tests
- `ProfileColor` raw values are capitalized (`"Blue"`) and `ImageRevealStyle` uses display strings (`"Slide Up"`)
- Profile decoding is backward-compatible — `birthday` uses `decodeIfPresent` with fallback
- All public types in `GlistenCore` conform to `Sendable` where required by Swift 6 strict concurrency

## Adding a Reveal Style

1. Add case to `ImageRevealStyle` in `GlistenPackage/Sources/GlistenCore/Models.swift`
2. Add calculation to `GlistenPackage/Sources/GlistenCore/RevealEffectCalculations.swift`
3. Add branch in `Glisten/BrushingActivityView.revealedImage(_:in:)`
4. Add tests in `GlistenPackage/Tests/GlistenCoreTests/RevealEffectCalculationsTests.swift` and `ImageRevealStyleTests.swift`

## Pitfalls

- Prefer extracting logic from `BrushingActivityView` into calculation enums rather than adding inline code
- iPhone-only, portrait-locked (except `FullscreenPhotoView`); orientation controlled via `AppDelegate.orientationLock`
- Do not call `RealNotificationScheduler.shared` directly from package code — inject `any NotificationScheduler` instead; `UNUserNotificationCenter.current()` crashes on macOS without an app context
- New types added to `GlistenCore` must be `public` for the Xcode app target to use them
