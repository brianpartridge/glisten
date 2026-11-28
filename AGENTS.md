# Glisten — Agent Guide

SwiftUI iOS app that gamifies tooth brushing for kids by revealing a photo as they brush.

`CLAUDE.md` is a symlink to this file. Edit `AGENTS.md` only.

Related docs:

- `Rewards.md` — product rules for tokens, the Rewards Shop, and the Streak Keeper
- `SwiftUI MVVM Architecture.md` — the MVVM pattern this app follows (ViewState, action naming, child ViewModels, testing)

## Build & Test

### Package tests (headless, no simulator needed — run this first)

```bash
swift test --package-path GlistenPackage
```

All models, ViewModels, calculations, persistence, and business logic live in `GlistenPackage` and run on macOS without a simulator. The unit tests need no simulator and no booted device.

No test reads the wall clock, so a test run gives the same result at any time of day. See the Conventions section for the rules that keep it so.

### Troubleshooting: `Invalid manifest`

The package needs the full Xcode toolchain (macros from `sqlite-data`). If `swift test` fails with `Invalid manifest` and an undefined `PackageDescription` symbol, `xcode-select -p` points to the Command Line Tools, not to Xcode. Point at Xcode for that command:

```bash
DEVELOPER_DIR=/path/to/Xcode.app/Contents/Developer swift test --package-path GlistenPackage
```

### Xcode builds (views and UIKit integration)

Use one rule for the `-destination` of each simulator command. Do not use a device name or an exact OS version. A Mac can have more than one simulator runtime, and then a name is ambiguous and an exact OS version fails.

- Build with no run: use the generic destination. It needs no booted or named simulator.

  ```bash
  xcodebuild build -workspace Glisten.xcworkspace -scheme Glisten \
    -destination 'generic/platform=iOS Simulator' -quiet
  ```

- Build and run: find a device ID with `xcrun simctl list devices available`, then use that ID. Choose an iPhone. The app is iPhone only.

  ```bash
  xcodebuild build -workspace Glisten.xcworkspace -scheme Glisten \
    -configuration Debug \
    -destination 'platform=iOS Simulator,id=<UDID>' \
    -derivedDataPath <DerivedData> -quiet
  ```

`Glisten.xcworkspace` is tracked in git (`contents.xcworkspacedata` and the shared `Package.resolved`). `Glisten.xcodeproj` alone cannot resolve `GlistenCore`, because the project has no local package reference. Always build through the workspace.

The Xcode project has no test target. All tests live in the package. Do not use `xcodebuild test`.

Platform versions: the app target (`IPHONEOS_DEPLOYMENT_TARGET`) and the package both require iOS 26.0. The package also declares macOS 26.0, the version that pairs with iOS 26, so the tests run on the Mac with the same API availability. Keep these values the same when you change one.

App target facts: bundle ID `net.brianpartridge.Glisten`, iPhone only, URL scheme `glisten`.

### Run the app in the simulator

Set `-derivedDataPath` to a folder outside the checkout. The built app is then at:

```
<DerivedData>/Build/Products/Debug-iphonesimulator/Glisten.app
```

Boot the simulator, install the app, and start it. `simctl boot` fails with "current state: Booted" if the device already runs. That error is harmless.

```bash
xcrun simctl boot <UDID>
open -a Simulator
xcrun simctl install <UDID> <DerivedData>/Build/Products/Debug-iphonesimulator/Glisten.app
xcrun simctl launch --terminate-running-process <UDID> net.brianpartridge.Glisten
```

Open a profile with a deep link. The format is `glisten:/profile/<identifier>` (one slash, see `DeepLink.swift`). The identifier is a profile UUID or a profile name. A name match ignores case. Encode a space as `%20`.

```bash
xcrun simctl openurl booted glisten:/profile/Ada
xcrun simctl openurl booted glisten:/profile/<profile UUID>
```

A link with no matching profile does nothing.

### Manual test helpers

Debug menu (`#if DEBUG_MENU`, simulator and device):

- Open it from any screen with a two-finger triple tap. In the simulator, use a one-finger triple tap.
- It shows the version as "v<version> (<build>)".
- It sets the brush duration with a segmented control: 5, 10, or 30 seconds, or Default. Default removes the stored value, so the brush uses `BrushingActivityViewModel.defaultBrushingDuration`. A stored value is kept across launches.
- It sets the brush controls with a segmented control: Legacy or Floating (`BrushingControlStyleOverride`). Legacy removes the stored value. A stored value is kept across launches. Builds without the menu always use Legacy.
- It sets the image generator for generated images (`ImageGeneratorOverride`): Normal, Slow (`CoreImageFilterGenerator` after a 5 s delay, so you can watch the progress), Fail, Hang (never ends, so no image is made until the 120 s timeout), or SD (`StableDiffusionGenerator`). A change removes all cached images. Builds without the menu always use Normal.
- It selects the Stable Diffusion model (`StableDiffusionModelSelection`): SD 1.5, DreamShaper 6-bit, ToonYou 6-bit, ToonYou 16-bit, or DreamShaper 16-bit. A change removes all cached images. It downloads or removes each model (`StableDiffusionModelSection`, `StableDiffusionModelDownloader.shared`), one model at a time. SD 1.5 is about 1.6 GB of separate files. The 16-bit models are about 2.6 GB each, and are too slow on iPhone. The 6-bit models have no download: the debug menu imports a converted model folder from Files, for example from iCloud Drive (`ModelFolderImport`). A download skips files that are already complete. The screen does not lock while it runs.
- For each profile it opens SD Tuning (`StableDiffusionTuningView`, `StableDiffusionTuningViewModel`): one random album photo, a style picker, a Describe Photo switch, prompt and negative prompt fields, sliders for strength and guidance, a steps stepper, and a fixed seed switch. Generate shows the result next to the photo, and the full prompt that the model got. Save stores the settings of the style in `StableDiffusionSettingsOverride`, and SD brushes of all profiles then use them. Reset returns the style to `StableDiffusionSettings.defaults(for:)`.
- For each profile it opens Cached Images (`CachedImagesView`, `CachedImagesViewModel`): the images in the profile's cache, oldest first, with the style, size, and seed of each and a delete button. It also opens Filter Demo (`FilterDemoView`, `FilterDemoViewModel`): 12 photos sampled from the profile's album, with a row of buttons for Original and each `PhotoFilter` of the catalog. Each filter is applied one time and kept. New Photos samples again, and a tap on a photo compares all filters at full width. Both view models are in `GeneratedImageDebugScreens.swift`.
- It opens the export and import sheet.
- It duplicates a profile and its events as "<name> COPY".
- It schedules a test notification for a profile. It asks for permission, then fires after 3 seconds.

`DEBUG_MENU` must be set in two places, because a package target does not see the build settings of the app target:

- The app target: its Debug configuration sets `DEBUG_MENU` in `SWIFT_ACTIVE_COMPILATION_CONDITIONS`. Its Release line is `"$(inherited)"`.
- The package: `Package.swift` defines `DEBUG_MENU` for Debug builds. `let debugMenuInRelease = false` controls Release builds.

A Release build gets the menu only when the Xcode Cloud workflow sets `GLISTEN_DEBUG_MENU=YES`. `ci_scripts/ci_pre_xcodebuild.sh` then turns on both Release values for that build. Any value other than `YES`, `NO`, or unset fails the build. The script also fails the build when a committed Release value is on, so a store build never ships the menu. Never commit `debugMenuInRelease = true` or a Release line with `DEBUG_MENU`. To get the same result locally, run `GLISTEN_DEBUG_MENU=YES ci_scripts/ci_pre_xcodebuild.sh` before the build, then discard the changes to both files.

`DebugMenuViewModel.swift` (with `BrushingDurationOverride` and `BrushingControlStyleOverride`) and its tests are inside `#if DEBUG_MENU`. `swift test` builds Debug, so the tests run.

Simulator only (`#if targetEnvironment(simulator)`):

- A brush takes 5 seconds, not 2 minutes, when the debug menu sets no duration (`BrushingActivityViewModel.defaultBrushingDuration`). Tests always pass `brushingDuration: 5` explicitly to `BrushingActivityViewModel` for environment independence.

Debug builds (`#if DEBUG`, simulator and device):

- Long-press a brushing event row for 0.8 seconds to delete that event. This works on the profile detail screen and in the history.

### Warning: when the simulator erases the database

In the simulator, `bootstrapDatabase()` sets `eraseDatabaseOnSchemaChange = true` (`Schema.swift`). A migration that is only appended at the end keeps the simulator data. The database is erased when you run an older branch after a branch with a newer migration ran, or when an applied migration was edited, renamed, or removed.

## Project Layout

```
Glisten.xcworkspace          ← Open this, not the .xcodeproj
GlistenPackage/              ← Local SPM package; all logic and tests
  Sources/GlistenCore/       ← Models, schema, ViewModels, calculations, services
  Tests/GlistenCoreTests/    ← All unit tests (headless)
Glisten/                     ← Xcode app target (views + UIKit glue only)
  GlistenApp.swift           ← App entry point, AppDelegate, wires real services into VMs
  *View.swift                ← SwiftUI views (one per screen, plus shared components)
  PhotoService.swift         ← RealPhotoService (Photos framework)
  MadeFromPhotoView.swift    ← "Made from this photo" row on the completion card for a generated image
  SoundManager.swift         ← RealSoundManager (AVFoundation, system sound fallback)
  Mute.swift                 ← Detects the hardware mute switch (plays mute.aiff)
  MuteWarningButton.swift    ← Yellow mute bar button and its popover (MuteWarningToolbarItem)
  FloatingBrushingControl.swift ← Floating brushing control: glass pause button, progress ring, drag to a corner
  DebugMenu/                 ← DEBUG_MENU only: DebugMenuView, DebugMenuPresenter (window gesture), GeneratedImageDebugSection
  GlistenTips.swift          ← TipKit tips and their parameters
  Profile+UIKit.swift        ← avatarImage: UIImage? extension on Profile
  Reveals/                   ← One file per reveal effect, plus the shared pieces:
    RevealEffect.swift       ← RevealEffect protocol, RevealConfiguration, RevealCadence,
                               the ImageRevealStyle.effect registry, and RevealView
    *RevealEffect.swift      ← One effect type per style
    RevealPreviewHarness.swift ← DEBUG previews: scrub, play, reseed, and compare styles
```

The Xcode project uses file-system-synchronized groups — adding `.swift` files to `Glisten/` auto-includes them in the app target.

### GlistenCore (package) contains

Data:

- `Models.swift` — `@Table` structs `Profile`, `BrushingEvent`, `TokenLedgerEntry`; `@Selection` struct `BrushingReminder`; enums `ImageRevealStyle`, `TokenLedgerReason`, `RewardError`
- `Schema.swift` — `bootstrapDatabase()` (migrations), `bootstrapGlisten()` (throwing app entry helper), and the frozen `Legacy*` Codable types used for the UserDefaults migration and for import/export
- `ProfileManager.swift` — `@MainActor @Observable`; the only type that reads and writes the database
- `ProfileColor.swift` — `ProfileColor` enum with SwiftUI `Color` properties
- `RewardItem.swift` — Catalog of purchasable items (title, icon, cost)

Navigation:

- `NavigationStore.swift` — `selectedProfileId` and the onboarding hand-off flag
- `DeepLink.swift` — parses `glisten:/profile/<uuid-or-name>`
- `AppRouter.swift` — turns URLs and notification `userInfo` into `NavigationStore` changes; holds a pending link until connected

ViewModels (`@MainActor @Observable`, one per screen):

- `ProfileListViewModel.swift` — Root list, profile selection, child VM creation
- `ProfileDetailViewModel.swift` — Profile hub: today prompt, streak, token balance, Streak Keeper prompt, recent events, milestone celebration
- `ProfileCreationViewModel.swift` — Create/edit profile form, closure-based dismiss, reminder scheduling
- `BrushingActivityViewModel.swift` — Timer, state machine, milestones, sound, photo loading, event + token save. Also defines the `SoundManager` protocol, `SoundEffect`, and `FakeSoundManager`
- `BrushingHistoryViewModel.swift` — Grouped history, add/edit/delete events behind the parental gate
- `RewardsShopViewModel.swift` — Token storefront, item availability, purchase confirmation
- `ProfileTransferViewModel.swift` — JSON export/import of all profiles (opened from the debug menu)
- `DebugMenuViewModel.swift` — The debug menu: version text, the stored brush duration (`BrushingDurationOverride`), the stored brush control style (`BrushingControlStyleOverride`), export and import, duplicate profile, test notification
- `MuteWarningViewModel.swift` — `DeviceMuteMonitor`, the one shared mute state, and `MuteWarningViewModel`, the mute button and popover state for one screen

Pure logic (enum namespaces, injectable dates and calendars):

- `BrushingState.swift` — `.none` → `.countdown` → `.brushing` → `.completed`
- `BrushingCalculations.swift` — progress, time format, 25/50/75% milestones
- `BrushingControlStyle.swift` — `.legacy` or `.floating` playback controls on the brushing screen
- `FloatingControlCalculations.swift` — Floating control layout: the center of each `FloatingControlCorner` in the safe area, the nearest corner to the predicted end of a drag, the countdown diameter, and the accessibility percent
- `RevealEffectCalculations.swift`, `GridCalculations.swift` — reveal effect math
- `SeededRandomNumberGenerator.swift` — SplitMix64 generator. One seed gives one sequence on every device. Use it for any reveal layout
- `BubbleRevealLayout.swift` — Bubbles reveal: bubble positions, sizes, and pop order from (size, seed), and the pop phase of each bubble for (progress, duration)
- `FlipRevealLayout.swift` — Flip reveal: a fixed grid near 120 tiles (`targetTileCount`, through `GridCalculations`) and a seeded reveal order from (aspect ratio, seed), the flip phase of each tile for (progress, duration), and the tile pose (rotation, face) for a phase. The tile count does not depend on the brush duration
- `SlidingTileRevealLayout.swift` — Sliding Tiles reveal: a grid near 18 cells (3 x 6 on a phone, at least 3 x 3), a seeded solvable start with no tile at home and no home neighbors side by side, and the move list that solves it (breadth-first search one region at a time). Maps (progress, duration) to the board, the sliding tile, and the last-tile fade. The effect caches the layout, because the solver is too slow to run on each frame
- `PuzzlePieceRevealLayout.swift` — Puzzle Pieces reveal: a grid near 48 pieces (5 x 10 on a phone), a seeded tab or blank on each shared edge (flat on the border), a mostly random placement order with some runs of connected pieces (`runs`), and the flight pose of each piece (from below the screen to home) for (progress, duration). `PuzzlePieceShape` in `PuzzlePieceRevealEffect.swift` draws a piece outline from its four edges
- `StreakCalculations.swift` — daily goal (2 brushes), current and longest streak
- `StreakMilestoneCalculations.swift` — 3/7/14/30-day celebrations
- `StreakKeeperCalculations.swift` — Finds the most recent repairable streak gap and builds synthetic events
- `RelativeDayCalculations.swift` — Localized "Today", "Yesterday", or medium date for a day, relative to an injected `now` in a calendar. The words come from the calendar's locale. `dayPhrase` gives the middle-of-sentence form with its English preposition: "for today", "for yesterday", or "on Nov 8, 2026"
- `TokenCalculations.swift` — Ledger entries to credit after a brush
- `NotificationCalculations.swift` — reminder identifiers, time-of-day helpers, message copy
- `ParentalGateCalculations.swift` — division challenge for the parental gate
- `EventGrouping.swift`, `BirthdayCheck.swift`

Service boundaries:

- `PhotoService.swift` — `PhotoService` protocol + `FakePhotoService`. `FakePhotoService.savedImages` records each `saveImageToLibrary` call, and `savedPhotoIdentifier` sets its result
- `GeneratedImageStyle.swift` — `GeneratedImageStyle`. The raw values (Animation, Illustration, Sketch, Mix) are stored. The app shows `title`: Cartoon, Comic, Sketch, Mix
- `GeneratedImagePreparer.swift` — `GeneratedImagePreparer` (`@Observable`: `log` and `progress`) and `PreparationProgress`
- `PreparedImageStore.swift` — `PreparedImage` and `PreparedImageStore` (`@Dependency(\.preparedImageStore)`)
- `ImageGeneration.swift` — `SeedPhotoSelection`, and `ImageGeneration` (generation with a timeout, and the error text)
- `GenerationLog.swift` — `GenerationLogEntry` and the log store in `keyValueStore` (`generatedImages.log`, the newest 50 entries)
- `GeneratedImageDebugViewModel.swift` — the generated images tools of the edit screen's Debug section
- `GeneratedImageDebugScreens.swift` — DEBUG_MENU only: `CachedImagesViewModel` and `FilterDemoViewModel`, the Cached Images and Filter Demo screens of the debug menu
- `ImageGenerator.swift` — `ImageGenerator` protocol + `FakeImageGenerator` + `ImageGenerationError`. The protocol is the one point where an image engine plugs in
- `CoreImageFilterGenerator.swift` — the live `ImageGenerator`: it maps each `GeneratedImageStyle` to a `PhotoFilter` (`filter(for:)`) and renders it off the main actor
- `StableDiffusionGenerator.swift` — the experimental `ImageGenerator` that runs Apple's Stable Diffusion 1.5 (6-bit, Neural Engine) from the `ml-stable-diffusion` package: image-to-image from a 512 × 512 center square of the seed, with the `StableDiffusionSettings` of the style, and the safety checker on. When `describesPhoto` is on, `PhotoDescriber` describes the 512 × 512 square first, and the description goes in front of the style words. A failed description is not an error: the log says "no description" and the reason, and the generation uses the style words only. It uses the model that `StableDiffusionModelSelection` stores. `generate(from:settings:)` is the entry point for SD Tuning. It loads the model for each generation and unloads it after. Its timeout is 600 s, because the first load compiles the model. Its `lastDetail` adds the load time, the step time, and the peak memory to the log
- `PhotoDescriber.swift` — describes the seed photo in one short phrase with the on-device `SystemLanguageModel` and an image `Attachment` (iOS 27, `vision` capability). It throws `unavailable` on other devices
- `StableDiffusionSettings.swift` — `StableDiffusionSettings` (prompt, negative prompt, strength, guidance, steps, seed, `describesPhoto`), `fullPrompt(description:)`, the defaults of each style, and `StableDiffusionSettingsOverride`, the settings that SD Tuning saved
- `StableDiffusionTuningViewModel.swift` — DEBUG_MENU only: the SD Tuning screen
- `StableDiffusionModel.swift` — the model catalog (`StableDiffusionModel.all`, `Key`), the parts of each download, the model folders in Application Support (`Models/<Key raw value>`, not in the backup), and `StableDiffusionModelSelection`. SD 1.5 is Apple's 6-bit model, as separate files. ToonYou beta 5 and DreamShaper 8 are 16-bit `coreml-community` models in zips. Their zips have no safety checker, so each download adds Apple's SD 1.5 safety checker, and skips `ControlledUnet.mlmodelc` until the app uses ControlNet
- `StableDiffusionModelDownloader.swift` — downloads one model at a time. From a zip it reads the directory at the end of the zip, then downloads each needed entry with an HTTP range request and inflates it in the model folder
- `ModelFolderImport.swift` — copies a converted model folder, or its `Resources` folder, into the model folder, one file at a time with a coordinated read so that iCloud Drive downloads each file. It copies to `<folder>.import`, then replaces the model folder
- The 6-bit models come from Apple's `ml-stable-diffusion` converter on a Mac: `torch2coreml --convert-unet --convert-text-encoder --convert-vae-decoder --convert-vae-encoder --convert-safety-checker --attention-implementation SPLIT_EINSUM_V2 --quantize-nbits 6 --min-deployment-target iOS16 --bundle-resources-for-swift-cli`, from `Lykon/dreamshaper-8` and `frankjoshua/toonyou_beta6`. Use Python 3.11, torch 2.4.1, diffusers 0.30.2, transformers 4.44.2, numpy below 2, scikit-learn 1.5.1, pytest, and diffusionkit 0.4.0. The output `Resources` folder is the model folder to import. Use the iOS16 target, not iOS17, and use the SafetyChecker from Apple's SD 1.5. With iOS17, the iPhone runs the U-Net on the CPU, and iOS stops the app at about 3.3 GB. The debug Storage screen (`StorageUsage.swift`, `StorageView.swift`) shows the disk space by folder and removes the caches, the temporary files, and model folders that are not installed. Core ML keeps the compiled Neural Engine form of each model in `Library/Caches`, also after a model is removed.
- `RemoteZip.swift` — zip parsing (end record, zip64, central directory, local header) and raw deflate with the Compression framework. iOS has no zip API
- `PhotoFilter.swift` — the catalog of built-in Core Image filters: Cartoon, Comic, Sketch, Pixel Art, Crayon, Mosaic, Pop Art, Retro, Twirl, Bulge, Kaleidoscope, Thermal, and X-Ray. Size settings are fractions of the image size. The debug Filter Demo shows all of them. To make a filter a style, change `CoreImageFilterGenerator.filter(for:)`
- `NotificationScheduler.swift` — `NotificationScheduler` protocol + `FakeNotificationScheduler` + `RealNotificationScheduler`
- `KeyValueStore.swift` — `KeyValueStore` protocol + `RealKeyValueStore` (over `UserDefaults`) + `FakeKeyValueStore` (in memory), registered as `@Dependency(\.keyValueStore)`

Package dependencies: `sqlite-data` (SQLiteData, StructuredQueries, GRDB) and `swift-dependencies`.

## Architecture

**MVVM** with `@Observable` ViewModels and nested `ViewState` structs.

Each screen has a corresponding `@MainActor @Observable` ViewModel that owns business logic and a `ViewState: Equatable, Sendable` struct. Views read `viewModel.state.*` and call action methods. Parent ViewModels create child ViewModels for navigation and sheet presentation.

Day changes: `@Dependency(\.refreshSignal)` (`RefreshSignal.swift`) gives an `AsyncStream<Void>` of "refresh now" signals. The live value merges the calendar day change, system clock and time zone changes, and on iOS `didBecomeActive` and `significantTimeChange`. The test value finishes at once, so a test sends signals only when it overrides the dependency. `ProfileDetailViewModel.viewAppeared()` refreshes all day-based state and starts one listener for the life of the view model. The listener holds the view model weakly and is cancelled at `deinit`. A view model that keeps state from "today" for a long time must do the same.

### Persistence

`ProfileManager` is the single source of truth. It stores data in SQLite through SQLiteData and reaches the database with `@Dependency(\.defaultDatabase)`.

Tables (all `STRICT`, UUID text primary keys):

| Table | Purpose | Notes |
|---|---|---|
| `profiles` | One row per child | `BrushingReminder` is stored as six flat columns. `lastCelebratedMilestone` (INTEGER, NOT NULL, default 0) and `celebratedStreakStart` (TEXT, nullable) are the milestone record: the largest celebrated streak milestone and the first day of the streak that celebrated it. `usesGeneratedImages` (INTEGER, NOT NULL, default 0) and `generatedImageStyle` (TEXT, NOT NULL, default 'Animation') are the experimental image generation settings |
| `brushingEvents` | One row per brush | FK to `profiles`, cascade delete. `isStreakKeeper` marks synthetic events. `generatedPhotoLocalIdentifier` (TEXT, nullable) is the saved generated image of the brush |
| `tokenLedgerEntries` | Token credits and debits | FK to `profiles`, cascade delete. `brushingEventID` is set to NULL when the event is deleted |

Rules:

- `ProfileManager.profiles` is an in-memory array that the manager reloads after each profile write. Events and ledger entries are queried on demand; they are not observed. ViewModels must call their refresh method after a write.
- Add a schema change as a new `registerMigration` at the end of `bootstrapDatabase()`. Never edit a migration that has shipped. Update the `@Table` struct in the same change.
- A data migration must name its columns, for example `Profile.insert { ($0.id, $0.name) } values: { (id, name) }`. Do not insert a full-row `@Table` value in a migration. A full-row insert names every current column, so it fails when a later migration adds a column.
- Milestone record: read and write it with `ProfileManager.milestoneRecord(for:)` and `setMilestoneRecord(_:for:)`. A profile edit does not change the record. The record counts only while its start day is a day of the current streak. The migration "Add lastCelebratedMilestone to profiles" adds both columns and copies the old `streakMilestone.<profile UUID>` defaults value one time, with the start of the most recent run of complete days. `StreakMilestoneCalculations` holds the celebration rule. Export and import carry the record.
- A write to an existing row must name only the columns that the caller owns, with `Table.find(id).update { ... }`. Do not upsert a full `@Table` value that the caller built or read earlier. A full-row upsert resets each column that the caller does not know and undoes a change that another write made after the read. The edit screen uses `ProfileManager.updateProfile(id:with:)` with a `ProfileEdit`. It writes only the form columns and does not create a deleted profile again.
- `bootstrapGlisten()` and `bootstrapDatabase()` throw when the database cannot be opened or a migration fails. `defaultDatabase` is set only after all migrations succeed. Each migration runs in its own transaction, so a failed migration changes nothing. The internal `bootstrapDatabase(_:)` takes the database to migrate, so a test can force a failure.
- `bootstrapDatabase()` opens a file only in the live app. In a test or a preview (`context` is `.test` or `.preview`) it opens an in-memory `DatabaseQueue`, so nothing is written to disk.
- The simulator sets `eraseDatabaseOnSchemaChange`. A migration that you append keeps the simulator data. The simulator database is erased when an older branch runs after a newer migration was applied, or when an applied migration was edited, renamed, or removed. A device never erases the database.
- The second migration imports the old UserDefaults JSON (`brushing.profiles`) one time. It reads the key from `@Dependency(\.keyValueStore)`, so a test can give it legacy JSON in a `FakeKeyValueStore`. `LegacyProfile` is frozen for that purpose. Do not change its coding keys.
- Export and import (`exportData`, `importProfiles`) are in `ExportFormat.swift`. The export writes format version 3: a JSON object with `formatVersion: 3` and `profiles`. Each profile holds all its data columns, the milestone record, the generated image settings, its `brushingEvents` (with `isStreakKeeper` and `generatedPhotoLocalIdentifier`), and its `tokenLedgerEntries` (with `brushingEventID`). Version 3 uses the encoder, decoder, and date rules of `ExportV2`. Dates are ISO 8601 strings with milliseconds.
- The `ExportV2` and `ExportV3` types are frozen. Do not encode the `@Table` structs in an export. For a new field, add a version 4 with its own types and keep the older decoders. An import changes a version 2 file into version 3 (`ExportV3.File.init(_:)`) with the database defaults for the new fields, then inserts version 3. A new column that the format does not carry gets its database default on import.
- Import reads versions 2 and 3 and the legacy format (a bare array of `LegacyProfile`, with profiles and events only). `ExportFile.decode` checks the top-level JSON value: an array is legacy, and an object must name a known `formatVersion`. Use `ProfileManager.exportProfileCount(in:)` to count the profiles in a file.
- Import replaces all profiles, events, and ledger entries in one write transaction, so an error changes nothing. Each insert names its columns.
- Export reads all tables in one read transaction and throws on a read error, so a failed read never gives a partial file.

Key-value data: package code reads and writes defaults only through `@Dependency(\.keyValueStore)`. The live value is `RealKeyValueStore` over `UserDefaults.standard`. Tests and previews get a new, empty `FakeKeyValueStore`. Package code must not name `UserDefaults.standard` outside `RealKeyValueStore`. The package now only reads old keys from the store, in migrations. The app target still keeps `hasCompletedOnboarding` in `@AppStorage`.

### Navigation

`WelcomeView` (first launch) → `ProfileListView` → `ProfilePagerView` (horizontal page `TabView`, one `ProfileDetailView` per profile, swipe to switch kids) → `BrushingActivityView`. The pager owns the per-profile `ProfileDetailViewModel`s, draws the single ambient background and the shared toolbar (pages pass `isEmbeddedInPager: true` so they draw neither), and syncs the visible page to `NavigationStore` via `ProfileListViewModel.pageSelected(id:)`.

Toolbar: `ProfileDetailToolbarItems` holds the profiles, mute, and edit buttons. Declare it only once, in the view that owns the navigation bar. The pager declares it. An embedded page must not, or the buttons show two times while you swipe. The pager's mute button reads `ProfileListViewModel.muteWarningViewModel`. A stand-alone `ProfileDetailView` reads its own `muteWarningViewModel`.

Mute warning: the yellow `speaker.slash.fill` button is in the top right of the pager and of `BrushingActivityView`, only while the device is muted. A tap opens a popover that says how to turn sound on. `GlistenApp` makes one `DeviceMuteMonitor` with the `Mute.shared` callback and passes it to `ProfileListViewModel`. `ProfileDetailViewModel.viewAppeared()` calls `start()`, which registers only one time. Each screen has its own `MuteWarningViewModel`, so a popover opens only on its own screen. Mute is not a status message, so the profile layout does not shift.

With exactly one profile, `ProfileListViewModel` selects it automatically at launch.

Sheets from the profile detail screen: parental gate → edit profile, and the Rewards Shop. `BrushingHistoryView` is pushed from "view all activity".

Deep links: the `glisten` URL scheme and reminder notifications (`userInfo["url"]`) both go through `AppRouter` and open a profile's detail screen. A notification that arrives before the router exists is held by `AppDelegate` and replayed.

### Brushing flow

State: `.none` → `.countdown(remaining:)` → `.brushing(elapsed:)` → `.completed`

`BrushingActivityViewModel` drives the countdown (1 s ticks) and the brush (0.1 s ticks) with a `Task` that iterates `clock.timer(interval:)` from `@Dependency(\.continuousClock)`. `viewDisappeared()` and completion cancel the task. The task holds the view model weakly, so it does not keep the view model alive.

`BrushingTimeline` (pure value, in `ViewState.timeline`) holds all elapsed-time math: `start(at:)`, `pause(at:)`, `resume(at:)`, `elapsed(at:)`, `progress(at:)`. It never reads a clock. On each tick the view model reads `@Dependency(\.date.now)`, asks the timeline for the elapsed time, and publishes `.brushing(elapsed:)`. A view can call `state.timeline.progress(at:)` with a frame date for smooth progress. `ViewState.seed` is a random `UInt64` from `@Dependency(\.withRandomNumberGenerator)`. It is set one time when the countdown starts, for repeatable reveal layouts.

The view model runs `handleBrushingStateChange` itself on each state change. The view does not forward `onChange(of: brushingState)`. A second call for `.completed` does nothing, so a brush is never saved two times. Pause only has an effect during `.brushing`.

`BrushingActivityView` draws the reveal with `TimelineRevealView` (`Glisten/Reveals/`). It passes `state.seed`, `state.brushingState`, and `state.timeline`. A `.tick` effect gets the 10 Hz progress from `.brushing(elapsed:)` and no `TimelineView` runs. An `.everyFrame` effect gets `state.timeline.progress(at: context.date)` from `TimelineView(.animation(paused:))`. The schedule is paused when the brush is paused or not in `.brushing`. The progress is 0 before the brush starts and 1 after completion. The view reads `context.date` directly because in the app it and `@Dependency(\.date.now)` are both the real clock.

Every reveal is complete at progress 1, so no style reports its end from a view. On completion `BrushingActivityViewModel` shows the full image (`imagePresentation = .scaledFullScreenImage`) for every style, saves a `BrushingEvent`, asks `TokenCalculations` for ledger entries and saves them, builds the completion summary, reschedules notifications, and calls `onBrushingCompleted` so the detail screen refreshes and checks for a streak milestone. The event timestamp and the token and streak calculations use `@Dependency(\.date.now)` and `@Dependency(\.calendar)`. The view model pauses itself when the app resigns active.

Floating control (issue #72): when `state.controlStyle` is `.floating`, `BrushingActivityView` shows `FloatingBrushingControl` in place of the countdown card and the bottom bar. The control is large in the center during the countdown, then moves to `state.floatingControlCorner`, which starts at `.bottomTrailing` for each brush and is not stored. During a drag the control follows the finger. The drag is a high priority gesture in the global coordinate space, so the button does not take the touch and the translation does not change as the control moves. A tap still goes to the button. When the finger lifts, the control snaps to the corner nearest the predicted end of the drag, with a light haptic. With Reduce Motion on, the control cross-fades in place of a move. The control is 156 pt wide, the height of the legacy bar. The ring has flat ends. The track is Liquid Glass with a 35% black tint, so it shows on light and dark photos. The track has a tick at 12 o'clock and at each milestone sound (`BrushingCalculations.milestonePercents`), and a tick turns white when the ring reaches it. Only the `ProgressRing` subview runs a `TimelineView`. On completion the control calls `confettiOriginChanged(to:)` with its center in the `BrushingScreen` coordinate space, and `completionCardCentered(at:)` does nothing. At completion the view model also sets `isFloatingControlVisible = false`, so the control fades out at once and shows no icon.

Photo choice (`RealPhotoService.getRandomPhotoIdentifier`): prefer a photo this profile has never seen; otherwise avoid the most recently used half of the album.

Generated images (experimental): when `Profile.usesGeneratedImages` is true and the profile has an album, a brush can reveal an image that `ImageGenerator` made from a random album photo, the seed. Generated images are best effort: a brush never waits for a generation.

- `GeneratedImagePreparer` makes the images. There is one for the app, in `BrushingActivityServices.imagePreparer`. It runs at most one preparation for each profile. It keeps the images in `@Dependency(\.preparedImageStore)`: one JSON file for each image, in a folder for each profile (`Caches/PreparedImages/<profile UUID>/`), so the system can delete them when it needs space. Tests and previews keep them in memory. All file reads and writes run off the main actor.
- Cache rules: each profile has at most `GeneratedImagePreparer.maximumCachedImages` (3) images, in use or not. A preparation makes no image when the cache is full. An image counts only while its `style` is the profile's current `generatedImageStyle`, and a preparation removes images of an old style that no brush uses. A generation that takes longer than `GeneratedImagePreparer.generationTimeout` (120 s) is cancelled.
- A preparation starts only when brushing starts (`startBrushing()`), so the next image is made during the brush. The first brush of a profile has no cached image, so it reveals an album photo.
- Loading: `state.isLoadingImage` is true for each brush with an album until `loadPhoto()` ends. The view shows a spinner, and `viewAppeared()` does not start the countdown. `loadPhoto()` takes the oldest cached image with `takeImage(for:)`, or else loads an album photo. Then the countdown starts, unless the view disappeared.
- Images in use: a taken image is in use, so no other brush gets it. A brush that closes before completion calls `releaseImage`, so the next brush can use the image. A view that closed during the load releases the image at once.
- Seed choice: `SeedPhotoSelection` uses the usual photo choice rules and passes the saved generated images of the profile's events as `excludedIdentifiers`. `RealPhotoService` also adds each saved image to the "Glisten Pictures" album (its identifier is in `UserDefaults`), skips all photos of that album as seeds, and does not list that album in the album picker. So a generated image is never a seed, also when the database has no link to it.
- Style: the generator gets the profile's `generatedImageStyle`. For `.mix`, the preparer picks one of `drawableStyles` with `@Dependency(\.withRandomNumberGenerator)`.
- Completion: the event stores the seed in `photoLocalIdentifier`, so the photo choice rules still apply. The view model saves the generated image to the photo library with `PhotoService.saveImageToLibrary`, writes the new identifier to `generatedPhotoLocalIdentifier`, then calls `finishImage`, which deletes the cache file (`generatedImageSaveTask`). A failed save deletes the file too, so the next brush does not show it again. After a save, `state.isGeneratedImageSaved` is true. Views that show the photo of a brush use `BrushingEvent.displayPhotoLocalIdentifier`, the saved image or else the seed. There is no Save or Share button: the save is automatic, and a parent can share the image from the Photos app.
- The completion card shows `MadeFromPhotoView`: a thumbnail of the seed (`seedImageData`) and "Saved to Photos" after the save.
- Engine: all code uses the `ImageGenerator` protocol. `BrushingActivityServices.makeImageGenerator` picks the implementation. To add an engine, add a conforming type and return it from `makeImageGenerator` in `BrushingActivityServices.live`. Each engine has a `name`, which the log shows.
- `CoreImageFilterGenerator` is the live engine. It needs no model and no download, and it runs on each iPhone. It filters the seed off the main actor and returns a JPEG at the seed size: Cartoon (median smoothing, more saturation, posterize, and outlines), Comic (`CIComicEffect`), and Sketch (outlines on a light gray copy). Apple's `ImageCreator` is not used, because it throws `notSupported` on iOS 27 and later.
- Form: the Image Style picker shows only when the toggle is on. The footer says that the pictures are made on the device, that Glisten sends no photos anywhere, and that each picture goes to the photo library. Turning the setting off and a style change remove all cached images of the profile. In DEBUG_MENU builds, the edit screen has a Generated Images section (`GeneratedImageDebugSection`, `GeneratedImageDebugViewModel`, made by `ProfileDetailViewModel`). It shows the cache count, the step and elapsed time of a running preparation, and the newest log entries of the profile. Generate Now starts a preparation with the saved profile. Clear Cached Images and Clear Log remove that profile's images and entries.
- Log: the preparer adds a `GenerationLogEntry` for each generation (with its duration), each failure (with the generator's error text, or a timeout), each skip (full cache, no seed photo, seed load failure), and each `takeImage` (`used`, or `missed` with the counts of cached images, images of another style, and images in use). An engine puts its error text in `ImageGenerationError.failed`, so the log shows the real reason. A `generated` entry names the engine.
- Delete: `ProfileManager.deleteProfile` removes the cache folder of the profile, so each delete path clears it. A generation that ends after a delete can still write a file, so `ProfileManager.removeOrphanedImageCaches()` removes each cache folder that has no profile. `GlistenApp` calls it at launch, and `importProfiles` calls it after an import. It does nothing when the database read fails, so a read error never deletes a cache.

### Tokens and rewards

`TokenCalculations` decides what to credit after a brush. `ProfileManager` owns the ledger (`tokenBalance`, `addLedgerEntries`) and redemption (`redeemStreakKeeper`, transactional). The balance is `max(0, SUM(amount))`. The shop is reached from the token panel on `ProfileDetailView` → `RewardsShopView`. See `Rewards.md` for product rules. Only the Streak Keeper is implemented; badges are a design only.

Events added by hand in history do not earn tokens. Deleting an event does not remove its ledger entries.

### Reminders

Each profile has an optional morning and evening reminder (`BrushingReminder`). `RealNotificationScheduler.rescheduleAll` removes all pending requests and adds one repeating `UNCalendarNotificationTrigger` per enabled reminder. It runs when the app becomes active, after a brush completes, and after a profile save. A reminder is never skipped because of a recent brush.

`FakeNotificationScheduler` records its calls (`rescheduleAllCallCount`, `removedProfileIds`, `permissionRequestCount`, `testNotifications`), so tests can check that a view model uses the injected scheduler.

### Dependency injection at UIKit boundaries

Types that need UIKit or system services are injected into ViewModels as protocols/closures rather than accessed directly. This keeps the package headless-compatible:

- `SoundManager` — injected into `BrushingActivityViewModel`; `RealSoundManager` conforms in the Xcode target; `FakeSoundManager` is the default (used in tests/previews)
- `NotificationScheduler` — injected into all VMs that schedule notifications; `FakeNotificationScheduler` is the default (used in tests); `RealNotificationScheduler.shared` is passed from `GlistenApp`
- `PhotoService` — protocol in package; `RealPhotoService` in Xcode target; `FakePhotoService` in package for tests
- UIKit closures — `onSetIdleTimerDisabled`, `onObserveBackground`, `onUpdateTipParameters`, etc. are injected as optional closures; views or `GlistenApp` provide them, tests omit them
- `BrushingActivityServices` — the sound manager factory, the image generator factory, the one `GeneratedImagePreparer`, UIKit closures, and the brush duration and control style providers for the brushing screen. Both values are read when a brush starts, so debug menu changes apply to the next brush. `GlistenApp` passes `.live` to `ProfileListViewModel`, which passes it to each `ProfileDetailViewModel`
- `DeviceMuteMonitor` — made once by `GlistenApp` with an `onRegisterMuteCallback` closure over `Mute.shared`. `Mute.shared.notify` holds one callback, so never register it from a screen. Pass the monitor down: `ProfileListViewModel` → `ProfileDetailViewModel` → `BrushingActivityViewModel` (`deviceMuteMonitor:`). The default is a monitor that is never muted
- The brushing screen's view model: `ProfileDetailViewModel.startBrushingButtonTapped()` creates the `BrushingActivityViewModel` from the current profile, with the parent's `BrushingActivityServices`, `DeviceMuteMonitor`, `notificationScheduler`, and photo service. The navigation destination only shows it, and `brushingActivityDisappeared(_:)` releases it

The scheduler default is a fake, so a missed argument fails silently in the app. When a parent ViewModel creates a child, pass `notificationScheduler`, `deviceMuteMonitor`, and the other injected services through explicitly.

### UIImage boundary

`Profile.avatarImageData: Data?` stores avatar image bytes. `Profile+UIKit.swift` (Xcode target only) adds `var avatarImage: UIImage?`. ViewModels work with `Data`; views convert with `UIImage(data:)`.

### Debug-only affordances

- `#if DEBUG_MENU`: the debug menu (`Glisten/DebugMenu/`). `DebugMenuPresenter` adds a tap gesture to the window and presents `DebugMenuView` on the top view controller
- `#if DEBUG`: long-press an event row to delete it
- `#if targetEnvironment(simulator)`: 5-second brushing when the debug menu sets no duration
- The floating brushing control, only when the debug menu selects it

## Naming conventions

### Protocols and implementations

- **Protocol**: plain noun — `SoundManager`, `NotificationScheduler`, `PhotoService`
- **Real implementation**: `Real` prefix — `RealSoundManager`, `RealNotificationScheduler`, `RealPhotoService`
- **Test/preview/stub implementation**: `Fake` prefix — `FakeSoundManager`, `FakeNotificationScheduler`, `FakePhotoService`

Do not use `Protocol` or `ing` suffixes for protocol names (`SoundManagerProtocol`, `NotificationScheduling` are wrong). Do not use `NoOp`, `Test`, or `Mock` prefixes for test implementations.

## Conventions

- **Swift Testing** framework (`@Test`, `#expect`), not XCTest
- `ProfileManager` and all ViewModels are `@MainActor` — test structs must be `@MainActor` too
- Test suites that touch `ProfileManager` use `@Suite(.dependencies { try $0.bootstrapDatabase() })`, which gives each test a fresh in-memory database with all migrations applied
- Tests never touch real persistent state. Each test gets a fresh in-memory database and a fresh `FakeKeyValueStore`. To seed defaults, set `$0.keyValueStore` before `bootstrapDatabase()` in the `.dependencies` trait, because the legacy migration reads the store
- No default argument reads the wall clock. Do not write `Date()`, `.current`, or `Calendar.current` as a default argument in `GlistenPackage`. Calculation enums and `ProfileManager` take `referenceDate` / `now` and `calendar` as required parameters, and the model initializers require `timestamp` (`BrushingEvent`, `TokenLedgerEntry`) and `birthday` (`Profile`). Do not call `Date()` inside new logic. Only a `Real` type or a dependency live value may read the wall clock
- ViewModels read time from `@ObservationIgnored @Dependency(\.date.now)`, `@Dependency(\.calendar)`, and `@Dependency(\.continuousClock)`. Do not use `Date()`, `Calendar.current`, or `Timer` in a ViewModel. Keep elapsed-time math in a pure value that takes dates as parameters, such as `BrushingTimeline`
- No test reads the wall clock, the current calendar, or the local time zone. Do not use `Date()`, `Calendar.current`, `TimeZone.current`, or a `Calendar(identifier:)` without a time zone in a test, and do not set `$0.date = DateGenerator { Date() }` or `$0.calendar = .current`. Use `testNow`, `testCalendar`, `testBirthday`, and `Calendar.fixed(_:)` from `TestSupport.swift`, and pass them through the `.dependencies` trait or the explicit `now` / `calendar` parameters. Do not use `DateFormatter.doesRelativeDateFormatting`, because it compares with the system clock. Use `RelativeDayCalculations.dayName(for:now:calendar:)` instead. Before an array index in a test, check the count with `try #require`
- Timer tests use `TestClock` and a controlled date that move together. See `BrushTime` in `TestSupport.swift`. Wrap each timer test in `withMainSerialExecutor` and mark the suite `.serialized`
- A `@Dependency` value set in a suite `.dependencies` trait overrides the value that a ViewModel captured at init, also inside the ViewModel's own tasks. For a per-test clock or date, do not set `date` or `continuousClock` in the suite trait. Create the ViewModel inside `withDependencies` instead
- `FakeSoundManager` records its calls (`calls`, `playedSounds`), so tests can check sound cues
- Dates and calendars: package code does not call `Date()` or `Calendar.current` directly. ViewModels read `@ObservationIgnored @Dependency(\.date.now)` and `@ObservationIgnored @Dependency(\.calendar)` and pass them to calculation enums (see `ProfileCreationViewModel`). App-target code outside a view model passes `Date()` and `.current` explicitly, for example in previews. Tests set both with the `.dependencies` trait or `withDependencies`, and use a calendar with an explicit time zone
- Random values: a function that picks a random value takes `using generator: inout some RandomNumberGenerator`, plus a convenience that uses `SystemRandomNumberGenerator` (see `ParentalGateCalculations.generateChallenge` and `NotificationCalculations.randomMessage`). Tests pass the `GlistenCore` `SeededRandomNumberGenerator`. The test target has no generator of its own. For `@Dependency(\.withRandomNumberGenerator)`, tests set `WithRandomNumberGenerator(SeededRandomNumberGenerator(seed: 0))`
- File reads: package code reads user files only through an injected seam with a real default (see the `readFile` parameter of `ProfileTransferViewModel`). Tests give the data in memory and never write to the temporary folder
- `ProfileColor` raw values are capitalized (`"Blue"`) and `ImageRevealStyle` uses display strings (`"Slide Up"`). Both are stored in the database and in export files, so do not rename them
- `LegacyProfile` decoding is backward-compatible — `birthday` and `brushingReminder` use `decodeIfPresent` with fallbacks
- All public types in `GlistenCore` conform to `Sendable` where required by Swift 6 strict concurrency

## Adding a Reveal Style

A reveal is a pure function of the image, size, progress, duration, and seed in `RevealConfiguration`. It owns no clock, no timer, and no `withAnimation`. At progress 0 the image is hidden. At progress 1 it is fully visible. See issue #22 for the full design.

1. Add a case to `ImageRevealStyle` in `GlistenPackage/Sources/GlistenCore/Models.swift`. Do not rename existing raw values.
2. Put the math in a calculation enum in `GlistenCore`, for example `RevealEffectCalculations`. Pass the seed in for any randomness.
3. Add `Glisten/Reveals/<Name>RevealEffect.swift` with a type that conforms to `RevealEffect`. Choose a cadence:
   - Keep the default `.tick` (10 Hz) when the look changes slowly and evenly with progress, for example a fade or a blur. This costs one update per brush tick.
   - Set `cadence` to `.everyFrame` only when the style has short motions that must be smooth, for example a tile flip of less than 1 s. A 10 Hz value gives only a few steps in such a motion. The host then evaluates the effect at the display rate for the full brush, so keep the body cheap.
   - Check an `.everyFrame` effect in the "Per-frame host" preview in `TimelineRevealView.swift`. It runs a real `BrushingTimeline` through the same host as the brush screen.
4. Add one line to the `ImageRevealStyle.effect` registry in `Glisten/Reveals/RevealEffect.swift`. This is the only `switch` on the style.
5. Add a `#Preview` that uses `RevealPreviewHarness(style:)` in `RevealPreviewHarness.swift`. Move the slider forward and backward to check it.
6. Add tests in `GlistenPackage/Tests/GlistenCoreTests/RevealEffectCalculationsTests.swift` and `ImageRevealStyleTests.swift`.

For an animated style with many parts, copy Bubbles (`BubbleRevealLayout` and `BubblesRevealEffect`) or Flip (`FlipRevealLayout` and `FlipRevealEffect`):

- Put a layout value in `GlistenCore`. Build it from the size and the seed with `SeededRandomNumberGenerator`. Do not use `shuffled()`, `Double.random(in:using:)`, or other standard library random algorithms, because their output can change between Swift versions.
- Give each part a pop or move start from 0 to 1. Add a pure phase function of (progress, duration). Express the motion length in seconds and divide it by the duration to get the window. Spread the starts over `0 ... (1 - window)`, so all motion is complete at progress 1. Apply the easing curve in the phase function.
- In the effect, build the layout in `makeBody`. Keep the per-frame view work in proportion to the parts in motion, not to all parts. Skip parts that are done, and give each part view `Equatable` inputs. When many parts are idle, draw them in one `Canvas` inside an `Equatable` view, and make real views only for the parts in motion. Flip does this. Use `.everyFrame` when one motion is shorter than about 1 s.
- When a layout is too slow to build on each frame (for example a search), keep the last layout in a `@MainActor` cache keyed by the grid and the seed. Sliding Tiles (`SlidingTileRevealEffect`) does this.
- Do not report the end of the reveal from the view. The view model shows the full image at completion for every style.
- Test in a new test file: the same seed gives the same layout, the layout covers the full size, all parts are in their start state at 0 and done at 1, the phase is monotonic, and the window scales with the duration.

## Adding a Reward Item

1. Add a case to `RewardItem` with title, description, icon, and cost
2. Add its availability and purchase branches in `RewardsShopViewModel`
3. Put the spend in one `database.write` transaction in `ProfileManager`, and re-check eligibility and balance inside it (see `redeemStreakKeeper`)
4. Add a `TokenLedgerReason` case for the debit
5. Update `Rewards.md`

## Pitfalls

- Prefer extracting logic from `BrushingActivityView` into calculation enums rather than adding inline code
- iPhone-only, portrait-locked (except `FullscreenPhotoView`); orientation controlled via `AppDelegate.orientationLock`
- Do not call `RealNotificationScheduler.shared` or `UNUserNotificationCenter` from package code outside `RealNotificationScheduler`. Inject `any NotificationScheduler` instead. `UNUserNotificationCenter.current()` crashes on macOS without an app context. For a new kind of notification, add a requirement to `NotificationScheduler` and record the call in `FakeNotificationScheduler`
- New types added to `GlistenCore` must be `public` for the Xcode app target to use them
- `ProfileManager` reads and writes report errors with `withErrorReporting`. A failed read still returns an empty result, so a screen can look empty. Look for the reported issue in the console or the test output first. In a test, wrap an expected failure in `withKnownIssue`
- `bootstrapGlisten()` throws. Do not use `try!` or `try?` on it in the app. When it throws, `GlistenApp` shows `DatabaseErrorView` and creates no `ProfileManager` or view model. Never fall back to an empty or temporary database: the user could write new data over the data that is still on the device. Previews may use `try! bootstrapGlisten()`. Each preview that creates a `ProfileManager` calls it first, so the preview gets an in-memory database. See the preview in `ProfileDetailView.swift`
