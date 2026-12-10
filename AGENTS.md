# Glisten — Agent Guide

SwiftUI iOS app that gamifies tooth brushing for kids by revealing a photo as they brush.

`CLAUDE.md` is a symlink to this file. Edit `AGENTS.md` only.

Related docs:

- `Rewards.md` — product rules for tokens, the Rewards Shop, and the Streak Keeper
- `SwiftUI MVVM Architecture.md` — the MVVM pattern this app follows (ViewState, action naming, child ViewModels, testing)

## Picking an issue

Issue #107 has the planned order of the open issues. The milestones are its waves. The project board at https://github.com/users/brianpartridge/projects/2/views/1 shows each issue and its status. Brian keeps the board, because an agent session cannot read or change it. Before you start work on an issue, check each of these:

1. The issue has the `ready-for-agent` label. Do not start an issue with `needs-decision` or `on-hold`. Ask Brian.
2. The issue is not blocked. GitHub shows "Blocked" on the issue while an issue that it depends on is open. To check from a shell:

   ```bash
   gh api repos/brianpartridge/glisten/issues/<number>/dependencies/blocked_by --jq '.[] | select(.state == "open") | .number'
   ```

   No output means that the issue is not blocked.
3. The issue is in the earliest milestone that still has an open issue that is ready and not blocked. Brian can say otherwise.
4. Read the "Order" section of the plan on the issue. It names the work that must not run at the same time, for example two PRs that edit the same view model. A "Blocked by" link holds only a hard dependency. This soft order is only in the plan and in #107.

If a check fails, do not start. Tell Brian which check failed and which issue is in the way.

When a PR for an issue merges, tick the item in #107.

## Build & Test

### Package tests (headless, no simulator needed — run this first)

```bash
swift test --package-path GlistenPackage
```

All models, ViewModels, calculations, persistence, and business logic live in `GlistenPackage` and run on macOS without a simulator. The unit tests need no simulator and no booted device.

No test reads the wall clock, so a test run gives the same result at any time of day. See the Conventions section for the rules that keep it so.

### Tools

`mise.toml` pins the versions of SwiftLint and `asc`. `mise.lock` holds the checksum of each download for macOS and Linux. Xcode, Swift, `gh`, and `jq` are not in mise.

- Install mise with `brew install mise`. Then run `mise install` in the checkout.
- Run a tool through mise, for example `mise exec -- swiftlint lint --strict --quiet`, or activate mise in your shell. A tool from Homebrew can have a different version.
- To change a version, edit `mise.toml`, run `mise lock --platform macos-arm64,linux-x64`, and commit both files.
- The TestFlight PR job installs `asc` with `jdx/mise-action`, pinned to a commit. It reads `mise.toml` and `mise.lock` from the base branch, so a PR cannot change the tools of a job that holds the App Store Connect key. A version change takes effect in that job only after it merges.

### Lint

Run SwiftLint from the repository root before each commit. It must give no violations.

```bash
mise exec -- swiftlint lint --strict --quiet
```

- mise installs the pinned version. See "Tools" above.
- `.swiftlint.yml` holds the rules. `GlistenPackage/Tests/.swiftlint.yml` turns off `identifier_name`, `type_body_length`, `file_length`, `function_body_length`, and `force_unwrapping` for the tests.
- Use `swiftlint lint --fix` only for format rules, for example `trailing_comma` or `trailing_whitespace`. Fix other rules by hand.
- In the sources, `force_try` and `force_unwrapping` are on. For an invariant, use `guard let` with `preconditionFailure("<reason>")`. A preview may use `try!` with `// swiftlint:disable:next force_try` and a reason on the line above.
- Do not add a disable comment to make new code pass. Split the type or the function. Each disable needs a reason.
- These are too long and have a disable comment. A later PR splits them. Do not make them longer:
  - `BackupPackage.stage` (`function_body_length`)
  - `ProfileDetailViewModel` (`type_body_length`, `file_length`)
  - `ExportFormat.swift` (`file_length`) and `ExportFile.replaceAll(in:)` (`cyclomatic_complexity`, `function_body_length`)
  - `ProfileDetailView` (`type_body_length`, `file_length`) and `AmbientPalette.make` (`function_body_length`)
- `GlistenSchema.makeMigrator` has a `function_body_length` disable that stays: it lists all migrations, and a shipped migration never changes.
- CI and Xcode Cloud do not run the lint. A lint failure must not block a TestFlight build.

### CI

Each PR gets one test check, `tests`, from GitHub Actions (`.github/workflows/tests.yml`). It runs `swift test --package-path GlistenPackage` on the `xcode-27` macOS runner with Xcode 27.2, and proves that the full suite passes on a clean machine for this commit.

Rule for agents: before each push to a PR branch, commit all changes and run the full suite locally. Push only when it passes. A draft PR runs no CI, so the local run is the only test evidence until the PR is ready for review. Do not post a commit status for the local run.

To share one build folder and one build lock between worktrees, run the tests with a shared scratch path and `lockf`:

```bash
lockf -k -t 7200 ~/Library/Caches/glisten-build.lock \
  swift test --package-path GlistenPackage --scratch-path ~/Library/Caches/glisten-spm-build
```

The `tests` workflow:

- Runs on a PR that is not a draft (opened, new push, reopened, or ready for review), and on each push to `main`. A draft PR runs nothing. Mark the PR ready for review to start it.
- Runs for each change, with no paths filter. `tests` is a required check on `main` (the ruleset "Copilot review for default branch"), and a required check that never runs blocks the PR. Do not add a paths filter to the workflow trigger.
- A draft PR gets a skipped `tests` job. A skip counts as a pass, but a draft cannot merge. Auto-merge is allowed on the repository. The branch does not need to be up to date with `main` before it merges.
- Stops the run of an older commit when a new commit arrives.
- Caches `GlistenPackage/.build` and the SwiftPM manifest cache (`~/Library/Caches/org.swift.swiftpm/manifests`), keyed by `GlistenPackage/Package.resolved` and the Xcode version. A dependency update gives one cold run. The cache is about 660 MB. GitHub keeps 10 GB for each repository and removes a cache that no run used for 7 days. With no manifest cache, a fresh runner compiles each dependency manifest again. A warm run then took 4 min 25 s.
- A cache saved by a PR is only for that PR. Other PRs restore the cache of `main`. A push to `main` that changes the package saves it.
- Has three steps, resolve, build, and test, so the job log shows the time of each phase.

Measured on 2026-12-03: a cold run takes 6 min 37 s and bills 7 macOS minutes. A warm run takes 2 min 17 s and bills 3. In a warm run, the restore takes 18 s, the resolve 17 s, the build 46 s, and the tests 44 s.

Minute budget: the repository is public, so the standard GitHub-hosted runners, macOS included, cost no minutes. If the repository becomes private, GitHub Free gives 2,000 Actions minutes each month, and a macOS minute counts as 10, so the budget is about 200 macOS minutes. The workflow does not use the Xcode Cloud hours, which are for TestFlight builds only. If the repository is private and the macOS minutes run out in a normal month, move the job to a self-hosted runner on Brian's Mac. Only the `runs-on` line changes. To change the Xcode version, change `DEVELOPER_DIR`, the cache key, and the runner label together.

### CI and TestFlight

Xcode Cloud builds, signs, and uploads every TestFlight build. GitHub only starts the PR builds. The Xcode Cloud workflows live in App Store Connect, not in this repository. Read them with `asc xcode-cloud workflows --app 6762302646`.

| Xcode Cloud workflow | Start | `GLISTEN_DEBUG_MENU` | Result |
|---|---|---|---|
| `TestFlight - main` | Each change to `main`, and by hand on `main`. A newer change cancels a running build | `YES` | Internal TestFlight build with the debug menu |
| `TestFlight - PR - Manual` | By hand only, any branch | `YES` | Internal TestFlight build with the debug menu |

- To build a PR branch, add the `testflight` label to the PR. `.github/workflows/testflight-pr.yml` starts the PR workflow for the head branch, comments on the PR with the build number, and removes the label. Add the label again for a new build. The Actions tab can also start a build of any branch ("TestFlight PR build", "Run workflow").
- A PR from a fork gets no secrets, so the label starts nothing. Another label starts nothing.
- The GitHub job runs on Linux for a few seconds, with `contents: read` and `pull-requests: write`. It installs `asc` with mise. See "Tools".
- Secrets in GitHub Actions: `ASC_KEY_ID`, `ASC_ISSUER_ID`, and `ASC_PRIVATE_KEY` (the contents of the `.p8` file of a team API key with the App Manager role). Never print them in a log.
- `ci_scripts/ci_post_xcodebuild.sh` writes `TestFlight/WhatToTest.en-US.txt` for an App Store signed archive: the branch, the PR number when Xcode Cloud has one, the commit, the workflow, and the build number. TestFlight shows it as "What to Test".
- Each build uses Xcode Cloud compute hours. The Apple Developer Program gives 25 hours each month. A build takes 5 to 13 minutes.
- To start a build from a shell: `asc xcode-cloud run --app 6762302646 --workflow "TestFlight - main" --branch main`.

Warnings:

- **A PR build installs over the real app.** It has the same bundle ID, so it uses the real data on the tester's phone. A branch with a new migration changes that database, and an older build that is installed later sees a newer schema.
- **A TestFlight build uses the CloudKit Production environment.** Deploy each new field to Production before testers get a build that sends it, or sync fails for that record. A new column on a synced table sends a change time field with the next save of any row, also when the column is NULL. So a build that adds such a column needs the deploy first. A new table needs its record type only when a build writes its first row. See "CloudKit schema deploy" in "iCloud sync". The PR comment warns when the PR changes `Schema.swift` or `SyncController.swift`.
- Each change to an Xcode Cloud workflow through the API replaces all its start conditions. Send every start condition in each update.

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

Platform versions: the app target (`IPHONEOS_DEPLOYMENT_TARGET`) and the package both require iOS 27.0. The package also declares macOS 27.0, the version that pairs with iOS 27, so the tests run on the Mac with the same API availability. Keep these values the same when you change one.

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
- It opens the backup and restore sheet. "Back Up All Data" writes a backup package. "Restore from Backup" reads a package or an old JSON export. "Force all rows to iCloud" is on that sheet. See "Developer snapshot and revert".
- It shows the iCloud sync lines: the account status, the engine state ("Running", "Running, Syncing", or "Not Running"), the last sync end, a start error, and the last account change with its backup file. The engine state comes from the `isRunning` value of the engine, so an engine that exists but is stopped shows "Not Running". "Sync Now" sends the local changes, then fetches the remote changes. It is off when the engine is not running.
- It duplicates a profile and its events as "<name> COPY".
- It schedules a test notification for a profile. It asks for permission, then fires after 3 seconds.

`DEBUG_MENU` must be set in two places, because a package target does not see the build settings of the app target:

- The app target: its Debug configuration sets `DEBUG_MENU` in `SWIFT_ACTIVE_COMPILATION_CONDITIONS`. Its Release line is `"$(inherited)"`.
- The package: `Package.swift` defines `DEBUG_MENU` for Debug builds. `let debugMenuInRelease = false` controls Release builds.

A Release build gets the menu only when the Xcode Cloud workflow sets `GLISTEN_DEBUG_MENU=YES`. Both TestFlight workflows set it, by Brian's choice. A future App Store workflow must not. See "CI and TestFlight". `ci_scripts/ci_pre_xcodebuild.sh` then turns on both Release values for that build. Any value other than `YES`, `NO`, or unset fails the build. The script also fails the build when a committed Release value is on, so a store build never ships the menu. Never commit `debugMenuInRelease = true` or a Release line with `DEBUG_MENU`. To get the same result locally, run `GLISTEN_DEBUG_MENU=YES ci_scripts/ci_pre_xcodebuild.sh` before the build, then discard the changes to both files.

`DebugMenuViewModel.swift` (with `BrushingDurationOverride` and `BrushingControlStyleOverride`) and its tests are inside `#if DEBUG_MENU`. `swift test` builds Debug, so the tests run.

Simulator only (`#if targetEnvironment(simulator)`):

- A brush takes 5 seconds, not 2 minutes, when the debug menu sets no duration (`BrushingActivityViewModel.defaultBrushingDuration`). Tests always pass `brushingDuration: 5` explicitly to `BrushingActivityViewModel` for environment independence.

Debug builds (`#if DEBUG`, simulator and device):

- Long-press a brushing event row for 0.8 seconds to delete that event. This works on the profile detail screen and in the history.

### Warning: when the simulator erases the database

In the simulator, `bootstrapDatabase()` sets `eraseDatabaseOnSchemaChange = true` (`Schema.swift`). A migration that is only appended at the end keeps the simulator data. The database is erased when you run an older branch after a branch with a newer migration ran, or when an applied migration was edited, renamed, or removed.

The erase does not erase the CloudKit metadatabase (`.SQLiteData.metadata-iCloud.net.brianpartridge.Glisten.sqlite` next to the database). The stale metadata then does not match the rows. After an erase, delete the app from the simulator and install it again. Sign in to iCloud in the simulator to test sync. With no account, the engine runs and sends nothing.

## Project Layout

```
Glisten.xcworkspace          ← Open this, not the .xcodeproj
GlistenPackage/              ← Local SPM package; all logic and tests
  Sources/GlistenCore/       ← Models, schema, ViewModels, calculations, services
  Tests/GlistenCoreTests/    ← All unit tests (headless)
Glisten/                     ← Xcode app target (views + UIKit glue only)
  GlistenApp.swift           ← App entry point, AppDelegate. Makes the AppModel with the real services after the bootstrap
  PrivacyInfo.xcprivacy      ← Privacy manifest for the app and GlistenCore. See "Privacy manifest"
  *View.swift                ← SwiftUI views (one per screen, plus shared components)
  PhotoService.swift         ← RealPhotoService (Photos framework)
  SoundManager.swift         ← RealSoundManager (AVFoundation, system sound fallback)
  Mute.swift                 ← Detects the hardware mute switch (plays mute.aiff)
  MuteWarningButton.swift    ← Yellow mute bar button and its popover (MuteWarningToolbarItem)
  FloatingBrushingControl.swift ← Floating brushing control: glass pause button, progress ring, drag to a corner
  DebugMenu/                 ← DEBUG_MENU only: DebugMenuView and DebugMenuPresenter (window gesture)
  GlistenTips.swift          ← TipKit tips and their parameters
  Profile+UIKit.swift        ← avatarImage: UIImage? extension on Profile
  AmbientBackgroundView.swift ← The ambient background: gradient, glow circles, and symbols. One TimelineView at 30 Hz. Positions from AmbientBackgroundLayout
  ParallaxMotion.swift       ← Parallax tilt: ParallaxTiltSource (environment), ParallaxMotionReader, TiltReportingMotionEffect (a UIMotionEffect)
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
- `StoredEnum.swift` — `StoredEnum`, the protocol of an enum whose text is stored in a synced column. See "Stored enums"
- `Schema.swift` — `bootstrapDatabase()`, `GlistenSchema.makeMigrator(keyValueStore:dependencies:eraseOnSchemaChange:)` (all migrations) and `GlistenSchema.migrationIdentifiers`, `bootstrapGlisten(syncController:)` (throwing app entry helper, starts sync in the live app), and the frozen `Legacy*` Codable types used for the UserDefaults migration and for import/export
- `QueryTrace.swift` — `Configuration.traceQueriesInDebug(context:)`: the DEBUG SQL trace
- `BackupPackage.swift` — The `.glistenbackup` package: `UTType.glistenBackup`, the frozen `BackupManifest`, `BackupSummary`, `BackupPackageError`, write, stage, and restore
- `BackupRetention.swift` — The safety backups, the automatic backups, their names, and the prune, as an extension of `BackupPackage`. `restoreWithSafetyBackup` is here
- `RestoreComparison.swift` — Helpers for the diff restore: row compare with dates rounded to the millisecond, and the delete of rows that a backup does not have
- `SyncController.swift` — `GlistenSync` (container identifier, synced tables) and `SyncController`: the sync engine, its status, and the account change prompt
- `ReminderSync.swift` — Reschedules reminders when a profile id, name, or reminder changes. `run()` watches a `@FetchAll` of the profiles with `Observations`
- `ExportFormat.swift` — The JSON export formats (legacy and version 2) and their import
- `DataTransfer.swift` — `DataTransfer`: the JSON export and import (`exportData(from:)`, `importExport(_:into:…)`, `exportProfileCount(in:)`) and the backup packages (`writeBackup(of:to:…)`, `inspectBackup(at:workDir:)`, `importBackup(at:into:…)`). Each function takes the database. Each import returns an `ImportResult`: the safety backup URL and the profile count of the file
- `AutomaticBackup.swift` — `AutomaticBackup.writeIfDue(of:in:now:appVersion:appBuild:)` and `defaultDirectory` (`Documents/Automatic Backups`). `AppModel` calls it. The internal `writeIfDue(in:now:fileSystem:writePackage:)` holds the rules, so a test can give a writer of fake packages
- `ProfileWrites.swift` — The profile writes as `static` functions that take a `Database`: `ProfileWrites.insert(_:albumSelection:in:)`, `update(id:with:in:)` (only the columns of a `ProfileEdit`, returns the stored profile or nil), and `delete(_:in:)`. Also `ProfileEdit`, the fields that the edit screen owns
- `EventWrites.swift`, `LedgerWrites.swift`, `StreakKeeperWrites.swift`, `StreakMilestoneWrites.swift` — The event, ledger, and milestone record writes as `static` functions that take a `Database`: `EventWrites.insert`, `setTimestamp(_:of:in:)`, `setPhotoCloudIdentifier(_:of:localIdentifier:in:)`, and `delete`, `LedgerWrites.insert`, `StreakKeeperWrites.redeem(for:now:calendar:log:in:)` (it returns a `Redemption`: the opportunity and `isGapDayComplete`), and `StreakMilestoneWrites.record(for:in:)`, `setRecord(_:for:in:)`, and `evaluate(profileID:now:calendar:repairedGap:in:)`. `BrushSave.write` uses them. An insert takes a draft and returns the stored row. An update names its columns. The caller owns the transaction
- `AlbumSelectionWrites.swift` — The album entry writes (issue #96): `apply(_:to:in:)` (the profile save), `setCloudIdentifier`, and `insertForAlbumColumn` (the backfill). The caller owns the transaction
- `DatabaseWriter+Logging.swift` — `database.write(logging:_:_:)`: one write transaction that logs an error in the `database` category and returns nil
- `AppModel.swift` — `@MainActor @Observable`, the root model. `GlistenApp` makes it one time, only after `bootstrapGlisten` succeeds. It owns `hasProfiles` (a `@FetchOne` of the profile count, for the onboarding checks), the one `ProfileListViewModel` (made with a factory from the app), `ReminderSync` (`task()` runs it), and the app-active work: `appBecameActive()` writes the automatic backup, calls `ReminderSync.appBecameActive()`, then runs the photo identifier backfill (`PhotoIdentifierBackfillRunner`, nil in tests that do not pass one). The backup folder is an init argument, so a test gives a temporary folder
- `Queries.swift` — The shared queries: `Profile.inListOrder` (the row order, with no `ORDER BY`), `BrushingEvent.forProfile(_:)` and `TokenLedgerEntry.forProfile(_:)` (the newest first). Also `TokenLedger.balance(of:log:)`, the balance math
- `ProfileActivityRequest.swift` — The `FetchKeyRequest` for one profile, its events, and its token balance. The profile screen, the history, and the Rewards Shop use it
- `ProfileColor.swift` — `ProfileColor` enum with SwiftUI `Color` properties
- `RewardItem.swift` — Catalog of purchasable items (title, icon, cost)

Navigation:

- `NavigationStore.swift` — `selectedProfileId` and the onboarding hand-off flag
- `DeepLink.swift` — parses `glisten:/profile/<uuid-or-name>`
- `AppRouter.swift` — turns URLs and notification `userInfo` into `NavigationStore` changes; holds a pending link until connected

ViewModels (`@MainActor @Observable`, one per screen):

- `ProfileListViewModel.swift` — Root list (rows from one `@Fetch` of the profiles and their events), profile selection (from its `@FetchAll` `profiles`), child VM creation
- `ProfileDetailViewModel.swift` — Profile hub: today prompt, streak, token balance, Streak Keeper prompt, recent events (all from one `@Fetch` of `ProfileActivityRequest`, computed in `summary`), milestone celebration. `ProfileDetailViewModel+Photos.swift` holds the photo tap and the album check (`albumCheckKey`, `albumCheckNeeded()`)
- `ProfileCreationViewModel.swift` — Create/edit profile form, closure-based dismiss, reminder scheduling
- `BrushingActivityViewModel.swift` — Timer, state machine, milestones, sound, photo loading, event + token save
- `BrushingHistoryViewModel.swift` — Grouped history (from one `@Fetch` of `ProfileActivityRequest`, computed in `summary`), add/edit/delete events behind the parental gate
- `RewardsShopViewModel.swift` — Token storefront, balance and item availability (from one `@Fetch` of `ProfileActivityRequest`, computed in `summary`), purchase confirmation
- `ProfileTransferViewModel.swift` — Back up all data to a package, and restore from a package or a JSON export (opened from the debug menu). It shows a profile count only in its result messages, so it reads no live data. Also `GlistenBackupDocument`, the document for the file exporter
- `DebugMenuViewModel.swift` — The debug menu: version text, the stored brush duration (`BrushingDurationOverride`), the stored brush control style (`BrushingControlStyleOverride`), export and import, duplicate profile, test notification
- `MuteWarningViewModel.swift` — `DeviceMuteMonitor`, the one shared mute state, and `MuteWarningViewModel`, the mute button and popover state for one screen

Pure logic (enum namespaces, injectable dates and calendars):

- `BrushingState.swift` — `.none` → `.countdown` → `.brushing` → `.completed`
- `BrushingCalculations.swift` — progress, time format, 25/50/75% milestones
- `BrushingControlStyle.swift` — `.legacy` or `.floating` playback controls on the brushing screen
- `AmbientBackgroundLayout.swift` — Ambient background: the three glow circles and the six symbols, and the position and rotation of each for (size, time, parallax tilt). With `animated` false (Reduce Motion), each element is at its base position and the tilt has no effect
- `FloatingControlCalculations.swift` — Floating control layout: the center of each `FloatingControlCorner` in the safe area, the nearest corner to the predicted end of a drag, the countdown diameter, and the accessibility percent
- `RevealEffectCalculations.swift`, `GridCalculations.swift` — reveal effect math
- `SeededRandomNumberGenerator.swift` — SplitMix64 generator. One seed gives one sequence on every device. Use it for any reveal layout
- `ParallaxCalculations.swift` — Parallax background (issue #66): `ParallaxTilt` (two values in -1...1, from the viewer offset of a `UIMotionEffect`), `ParallaxDepth` (the depth groups `far`, `middle`, `near`), `ParallaxConfiguration` (16 points at most for `near`, and a factor for each group), and the offset of a group for a tilt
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

- `SoundManager.swift` — `SoundManager` protocol + `FakeSoundManager`, and `SoundEffect`
- `PhotoService.swift` — `PhotoService` protocol + `FakePhotoService`, and `AlbumAvailability` (`.available`, `.notFound`, `.noAccess`)
- `PhotoIdentifierMapping.swift` — The result of one Photos identifier mapping: `.found`, `.multipleFound`, `.notFound`, or `.failed`. Plain strings, so the package does not import Photos
- `AlbumResolution.swift` — `AlbumResolver` finds the album of a profile on this device from its `profileAlbumSelections` entries, then from `profiles.selectedAlbumIdentifier` (issue #96). `AlbumSelectionChange` is a picked album and the entries it replaces
- `EventPhotoIdentifiers.swift`, `BrushPhotoPicker.swift` — The photo of an event on this device (local identifier first, then the cloud identifier), the no-repeat rule, and the photo pick of a brush
- `PhotoIdentifierBackfill.swift` — The backfill and refresh of the cloud identifiers (issue #96): `PhotoIdentifierBackfill.updates` (pure), `run(database:photoService:log:)`, and `PhotoIdentifierBackfillRunner`, which `AppModel` runs when the app becomes active
- `PhotoIdentifierCache.swift` — `PhotoIdentifierCache`, the device-only memory cache of resolved local identifiers, and `CachingPhotoService`, the `PhotoService` wrapper that uses it
- `SyncController+FirstFetch.swift` — `SyncController.waitForFirstFetchEnd(timeout:)` and `firstFetchTimeLimit` (60 s). The backfill waits on it
- `NotificationScheduler.swift` — `NotificationScheduler` protocol + `FakeNotificationScheduler` + `RealNotificationScheduler`
- `KeyValueStore.swift` — `KeyValueStore` protocol + `RealKeyValueStore` (over `UserDefaults`) + `FakeKeyValueStore` (in memory), registered as `@Dependency(\.keyValueStore)`
- `FileSystem.swift` — `FileSystem` protocol + `RealFileSystem` (over `FileManager`) + `FakeFileSystem` (in memory), registered as `@Dependency(\.fileSystem)`. See "File system seam" in "Backup packages"
- `GlistenLog.swift` — `GlistenLog`, the runtime error log on `os.Logger`, registered as `@Dependency(\.glistenLog)`. See "Errors: log or report"

Package dependencies: `sqlite-data` (SQLiteData, StructuredQueries, GRDB) and `swift-dependencies`.

## Architecture

**MVVM** with `@Observable` ViewModels and nested `ViewState` structs.

Each screen has a corresponding `@MainActor @Observable` ViewModel that owns business logic and a `ViewState: Equatable, Sendable` struct. Views read `viewModel.state.*` and call action methods. Parent ViewModels create child ViewModels for navigation and sheet presentation.

Day changes: `@Dependency(\.refreshSignal)` (`RefreshSignal.swift`) gives an `AsyncStream<Void>` of "refresh now" signals. The live value merges the calendar day change, system clock and time zone changes, and on iOS `didBecomeActive` and `significantTimeChange`. The test value finishes at once, so a test sends signals only when it overrides the dependency. `ProfileDetailViewModel.task()` refreshes all day-based state, then refreshes again at each signal. `ProfileListViewModel.task()` does the same for the brusher picker rows. A view model that keeps state from "today" for a long time must do the same.

Listener tasks (issue #93): a view model that listens for a long time has `func task() async`. The view runs it with `.task { await viewModel.task() }`, and SwiftUI cancels it when the view goes away. The view model keeps no stored `Task`, no `nonisolated(unsafe)` property, and no `deinit` cancel. Get the stream at the start of `task()`, before the first `await`, so no signal is lost.

- `ProfileDetailViewModel.task()`: refresh, start the mute monitor, load the thumbnails after 0.4 s on `@Dependency(\.continuousClock)`, then listen. A pager page off the screen stops listening. When it shows again, `task()` refreshes first. A page next to the selected page can stay alive, so the pager calls `pageSelected()`, a synchronous refresh, when the selection changes.
- `ProfileListViewModel.task()`: set the "now" of the rows, then load the profiles and select the only profile one time (the first appearance), then listen. The list task stops while the pager is pushed.
- `ReminderSync.run()`: the loop of `Observations`. `AppModel.task()` runs it. The root view of `GlistenApp` runs `AppModel.task()` with `.task(id:)` keyed by the app model, so a model from a retry of the bootstrap starts its own task. The base fingerprint comes from the read at init, so a change before the run starts reschedules when it starts.
- Tests: `let task = Task { await viewModel.task() }`, then `try await nextValue(of: signal.starts)` before the first `signal.send()`, and `task.cancel()` at the end. With the test refresh signal, which finishes at once, `await viewModel.task()` returns after the first refresh. The detail task sleeps on the clock, so a suite that runs it sets `$0.continuousClock = ImmediateClock()`, or a `TestClock` in a serialized suite.

### Persistence

The data is in SQLite through SQLiteData. Code reaches the database with `@Dependency(\.defaultDatabase)`. A view model writes profiles, events, and ledger entries with the write functions (see "Writes" below).

Tables (all `STRICT`, UUID text primary keys):

| Table | Purpose | Notes |
|---|---|---|
| `profiles` | One row per child | `BrushingReminder` is stored as six flat columns. `imageRevealStyle` and `tintColor` (TEXT) allow NULL. A NULL reads as `.bubbles` and `.blue` (issue #91). `lastCelebratedMilestone` (INTEGER, NOT NULL, default 0) and `celebratedStreakStart` (TEXT, nullable) are the milestone record: the largest celebrated streak milestone and the first day of the streak that celebrated it |
| `brushingEvents` | One row per brush | FK to `profiles`, cascade delete. `isStreakKeeper` marks synthetic events. `photoCloudIdentifier` (nullable) is the Photos cloud identifier of the photo (issue #96). The brush save writes it |
| `tokenLedgerEntries` | Token credits and debits | FK to `profiles`, cascade delete. `brushingEventID` is set to NULL when the event is deleted |
| `profileAlbumSelections` | Album choices of a profile, one for each device or library (issue #96) | FK to `profiles`, cascade delete. `localIdentifier`, `cloudIdentifier` (nullable), `smartAlbumSubtype` (nullable), `createdAt` (nullable, the newest entry that resolves wins). No account or device column. The profile save writes an entry when the user picks an album. `AlbumSelectionWrites`. The backfill adds an entry for a profile from before #96 |

Rules:

- No type keeps a cached copy of the rows. Screens read with a fetch wrapper and need no refresh. A decision right after a write never reads a fetch value, because it can still hold the value from before the write. The write returns what the decision needs, or the decision runs in its own write transaction. For example, the milestone check after a brush runs `StreakMilestoneWrites.evaluate`. See "Fetch strategy" below, and "iCloud sync" for the observation.
- Add a schema change as a new `registerMigration` at the end of `GlistenSchema.makeMigrator`. Never edit a migration that has shipped. Update the `@Table` struct in the same change. Also obey the sync rules for the schema in "iCloud sync" below.
- A data migration must name its columns, for example `Profile.insert { ($0.id, $0.name) } values: { (id, name) }`. Do not insert a full-row `@Table` value in a migration. A full-row insert names every current column, so it fails when a later migration adds a column. The one exception is the backup restore. See "Backup packages" below.
- Milestone record: read and write it with `StreakMilestoneWrites.record(for:in:)` and `setRecord(_:for:in:)`. The milestone check after a brush or a purchase calls `StreakMilestoneWrites.evaluate` in one write transaction: it reads the events and the record, and stores a changed record, so no sync write commits between the read and the write. After a purchase it counts the broken streak as celebrated only for its days that the current streak still holds in its own read. A profile edit does not change the record. The record counts only while its start day is a day of the current streak. The migration "Add lastCelebratedMilestone to profiles" adds both columns and copies the old `streakMilestone.<profile UUID>` defaults value one time, with the start of the most recent run of complete days. `StreakMilestoneCalculations` holds the celebration rule. Export and import carry the record.
- A write to an existing row must name only the columns that the caller owns, with `Table.find(id).update { ... }`. Do not upsert a full `@Table` value that the caller built or read earlier. A full-row upsert resets each column that the caller does not know and undoes a change that another write made after the read. The edit screen uses `ProfileWrites.update(id:with:in:)` with a `ProfileEdit`. It writes only the form columns and does not create a deleted profile again.
- `bootstrapGlisten()` and `bootstrapDatabase()` throw when the database cannot be opened or a migration fails. `defaultDatabase` is set only after all migrations succeed. Each migration runs in its own transaction, so a failed migration changes nothing. The internal `bootstrapDatabase(_:)` takes the database to migrate, so a test can force a failure.
- `bootstrapDatabase()` opens a file only in the live app. In a test or a preview (`context` is `.test` or `.preview`) it opens an in-memory `DatabaseQueue`, so nothing is written to disk.
- The simulator sets `eraseDatabaseOnSchemaChange`. A migration that you append keeps the simulator data. The simulator database is erased when an older branch runs after a newer migration was applied, or when an applied migration was edited, renamed, or removed. A device never erases the database.
- The second migration imports the old UserDefaults JSON (`brushing.profiles`) one time. It reads the key from `@Dependency(\.keyValueStore)`, so a test can give it legacy JSON in a `FakeKeyValueStore`. `LegacyProfile` is frozen for that purpose. Do not change its coding keys.
- JSON export and import: `DataTransfer.exportData(from:)` and `DataTransfer.importExport(_:into:…)` call the formats in `ExportFormat.swift`. The app no longer shows a JSON export button. Keep `exportData(from:)` and the encoders, because tests use them. The export writes format version 2: a JSON object with `formatVersion: 2` and `profiles`. Each profile holds all its data columns, the milestone record, its `brushingEvents` (with `isStreakKeeper`), and its `tokenLedgerEntries` (with `brushingEventID`). Dates are ISO 8601 strings with milliseconds.
- The `ExportV2` types are frozen. Do not encode the `@Table` structs in an export. For a new field, add a version 3 with its own types and keep the version 2 decoder. A new column that the format does not carry gets its database default on import.
- The JSON formats do not carry `profileAlbumSelections` or `brushingEvents.photoCloudIdentifier` (issue #96, Brian's choice: no version 3). An import keeps the album entries of each profile that stays, and the foreign key deletes the entries of a deleted profile. A backup package carries both.
- Import keeps an enum text of a version 2 file that this version does not know (see "Stored enums"). The legacy format keeps its old fallbacks, Bubbles and Blue.
- Import reads version 2 and the legacy format (a bare array of `LegacyProfile`, with profiles and events only). `ExportFile.decode` checks the top-level JSON value: an array is legacy, and an object must name a known `formatVersion`. Use `DataTransfer.exportProfileCount(in:)` to count the profiles in a file.
- Import makes the database hold exactly the rows of the file, in one write transaction, so an error changes nothing. It is a diff restore: a new row is inserted with its columns named. A row that is already in the database gets `find(id).update` of only the columns that the format carries, and only when a value differs. Then it deletes the live rows that the file does not have: ledger entries, then events, then profiles. A column that the format does not carry keeps its live value on an existing row, and gets its database default on a new row. The legacy format has no ledger, so all ledger entries are deleted. Before a write, the import rejects a version 2 file when a ledger entry links to an event that the file does not have (`ExportV2.validateLinks`). Otherwise the restore deletes that live event, and the foreign key clears the link with no error. Before a write, the import also rejects a file, legacy or version 2, that has one profile, event, or ledger entry id more than one time across all its profiles (`ExportFile.validateUniqueIDs`). A second copy of a row that is already in the database would update that row with no error.
- Export reads all tables in one read transaction and throws on a read error, so a failed read never gives a partial file.
- Query trace: a DEBUG build traces each SQL statement (`QueryTrace.swift`, `Configuration.traceQueriesInDebug`). The live app logs to the `SQL` category of subsystem `net.brianpartridge.Glisten`. The log shows the SQL as `<private>` unless Xcode is attached. A preview prints to the console. Tests and Release builds trace nothing. The trace skips the sync engine (`SyncEngine.isSynchronizing`) and trigger statements (they start with `--`). A new database configuration for the app or for previews must call `traceQueriesInDebug`.
- Direct GRDB calls: use StructuredQueries and SQLiteData first. For raw SQL, use `#sql`, with `as:` for a typed result, for example `#sql("PRAGMA integrity_check", as: String.self).fetchAll(db)`. Do not use `execute(sql:)` or `fetchAll(db, sql:)`. Use a GRDB API only when SQLiteData has no equal, and put a `GRDB call:` comment with the reason above it. The kept calls are in `BackupPackage`: `vacuum(into:)`, `Database.backup(to:)`, `writeWithoutTransaction` with `inTransaction(.deferred)`, and the plain `DatabaseQueue` of the staged copy.

Fetch strategy (issue #84):

- Use `@Fetch` unless there is a good reason not to. A good reason is a real behavior need. Write the reason in a code comment and in the list below.
- A screen that shows database data must update on each committed change to each table that it shows, also a change from iCloud sync. A plain `database.read` does not update. Do not call one from a view `body`.
- Use the SQLiteData fetch wrappers in the view model, marked `@ObservationIgnored`. The default is `@Fetch` with a `FetchKeyRequest`. A `@Fetch` reads all its queries in one transaction and observes each table that they read. Use `@FetchAll` or `@FetchOne` only where one query is enough and that is simpler.
- The wrappers start with a synchronous read at init. Later changes arrive asynchronously, also after a write of the same view model. So a screen never reads again after its own write.
- Put the math in a `nonisolated static` function in `GlistenCore` that takes the fetched value, `now`, and `calendar`. Do not compute it in the view. When a screen also has stored state, for example a sheet, keep the stored values in a private `storedState` and make `state` a computed `get`/`set` that applies the fetched summary (see `ProfileDetailViewModel.state`). Cache the summary by its inputs, because a view reads `state` many times.
- Shared queries: a read of the profiles in list order, of the events of one profile, or of the ledger of one profile uses the query in `Queries.swift`. Do not write the filter or the order again. A new query that two or more readers need goes in `Queries.swift`.
- Use a `@Selection` type when a screen needs only some columns (see `DebugMenuViewModel.profiles`).
- Writes: see "Writes" below. A write never reads a fetch value for its decision.
- Day-based state: `ProfileDetailViewModel` keeps the "now" of the last refresh (`refreshedAt`). The init, `task()`, `pageSelected()`, each refresh signal, and each action of the screen set it. A database change does not set it. `ProfileListViewModel` keeps its own `refreshedAt` for the picker rows. Its init, `task()`, and each refresh signal set it. The Rewards Shop reads `now` when it computes.

Readers:

| Reader | Read | Reason |
|---|---|---|
| `ProfileListViewModel.rows` (brusher picker) | `@Fetch` (`RowsRequest`) | |
| `ProfileDetailViewModel` (profile, today prompt, streak, balance, Streak Keeper prompt, recent events) | `@Fetch` (`ProfileActivityRequest`) | |
| `BrushingHistoryViewModel` (grouped history) | `@Fetch` (`ProfileActivityRequest`) | |
| `RewardsShopViewModel` (balance, item availability) | `@Fetch` (`ProfileActivityRequest`) | |
| `DebugMenuViewModel.profiles` | `@FetchAll` of a `@Selection` | One query |
| `ReminderSync` | `@FetchAll` of the profiles, watched with `Observations` | One query. It is not a screen, so it waits on `Observations` |
| `ProfileListViewModel.profiles`, the selection, `ProfilePagerView` | `@FetchAll` (`Profile.inListOrder`) | After the create sheet saves a profile, `profileCreated` calls `await $profiles.load()`, then selects the profile. So the pager has its page when the selection changes |
| `GlistenApp` onboarding checks | `AppModel.hasProfiles`, a `@FetchOne` of the profile count | The app makes its state before `bootstrapGlisten` opens the database, so a fetch wrapper on the app would read no database. The app model exists only after a good bootstrap |
| `AppRouter` deep links | One `database.read` of `Profile.inListOrder` at each link, then `DeepLink.profileID(in:)` | A decision in the same run loop as the link |
| The guards of the profile screen, the history, and the Rewards Shop actions, and the profile for Edit and Start Brushing | `activity.profile` of the screen `@Fetch` | The profile that the screen shows. A write for a profile that was just deleted fails on the foreign key and is logged. After the edit sheet saves, `ProfileDetailViewModel.profileEdited()` calls `await $activity.load()` before the sheet closes, so a brush right after uses the new values |
| `DebugMenuViewModel` duplicate, after the transfer sheet closes | The duplicate reads the profile in its write transaction. The close reads the selected profile one time with `database.read` | A decision right after a write. The close stays synchronous, so the sheet state is nil before the view reads it again |
| `rescheduleAll` after a create, a brush, or a restore | `NotificationScheduler.rescheduleAll(readingFrom:log:)`: one `database.read` of `Profile.inListOrder` after the write | A decision right after a write |
| `ProfileDetailViewModel.state.tipParameters` (TipKit rules) | `@Fetch` (`ProfileActivityRequest`), in `summary` | The view sends a change with `tipParametersChanged()`. In the pager, only the selected page sends, because a page next to it can stay alive. A change from iCloud sync also updates the tips |
| `ProfileDetailViewModel` milestone check | `StreakMilestoneWrites.evaluate` in its own write transaction | A decision right after a write. The fetch can still hold the value from before the write |
| `ProfileDetailViewModel` Streak Keeper gap after a purchase | The `StreakKeeperWrites.Redemption` in `RewardPurchase` | Computed in the redeem transaction. The fetch can still hold the value from before the purchase |
| `ProfileTransferViewModel.state.profileCount` | The backup manifest, or the `DataTransfer.ImportResult` of a restore | The screen shows the count only in a result message about its own action |
| `PhotoIdentifierBackfill.run` | One `database.read` of the album entries and the events with a photo, then one write transaction | Not a screen. The Photos mapping runs between the read and the write, so each write checks again that the row still has the local identifier and another cloud identifier |

- Tests: after a write, call `try await viewModel.$property.load()` before the check, for example `viewModel.$activity.load()`. To check the live path with no `load()`, wait on `Observations` for the expected value with `try await waitUntil { viewModel.state.x == value }`. The wait has a 2-second timeout. Do not sleep, and do not poll. See `ProfileListViewModelTests` and `ProfileDetailFetchTests`.

Writes (issue #93):

- A profile, event, ledger, or milestone record write is a `static` function that takes a `Database`, in a small enum: `ProfileWrites`, `EventWrites`, `LedgerWrites`, `StreakKeeperWrites`, `StreakMilestoneWrites`, and `BrushSave.write`. An insert takes a `Draft` and inserts it with `RETURNING`, so the caller gets the stored row and its id. A write to an existing row uses `find(id).update` of only the columns that the caller owns. For example, the history edit calls `EventWrites.setTimestamp`, so it changes no other column and does not create an event that another device deleted.
- The view model owns the transaction: `database.write(logging: log, "<message>") { db in try EventWrites.delete(id, in: db) }`, with `@ObservationIgnored @Dependency(\.defaultDatabase) private var database` and the captured `log`. A write that the caller must handle, such as the brush save or the Streak Keeper purchase, uses `try database.write { … }` and catches the error itself.
- A multi-row write is one transaction. The debug duplicate inserts the profile and its events in one write, so a failure leaves no partial copy.
- A write function runs on the database queue. It gets `now`, `calendar`, and `log` as arguments, never from `@Dependency`.
- Ids (issue #93): the database gives the id of each new row. Each `id` column is `TEXT PRIMARY KEY NOT NULL ON CONFLICT REPLACE DEFAULT (uuid())`, the form that SQLiteData documents. The migration "Add uuid() defaults to the id columns" rebuilt the four tables to add the default (`SchemaIDDefaults.swift`). Insert a new row as a `Draft` with no id: `BrushingEvent.Draft(profileID:timestamp:)`, `TokenLedgerEntry.Draft(…)`, `ProfileAlbumSelection.Draft(…)`, or `Profile.Draft(name:birthday:)`. Each draft init in `Models.swift` has the defaults of the model init. The write function returns the stored row, so the caller reads the new id from it. A calculation that makes rows returns drafts (`TokenCalculations.entries`, `StreakKeeperCalculations.syntheticEvents`). The model inits keep a required `id`, so a model value is always a stored row or a test value with a known id. Feature code does not read `@Dependency(\.uuid)` for a row id. Only a folder name, for example in `BackupPackage` or `ProfileTransferViewModel`, keeps `UUID()`, because it is not a row id.
- The live app and previews use the SQLite built-in `uuid()`. A test database replaces it on each connection with the `@Dependency(\.uuid)` generator that `bootstrapDatabase()` captures (`Configuration.addTestUUIDFunction`). So a test that inserts a draft sets `$0.uuid = .incrementing` before `bootstrapDatabase()` in its trait, and the first new row gets `UUID(0)`. A test database that does not use `bootstrapDatabase()`, for example `SyncedDatabase`, uses the built-in.
- A new synced table gets the same `id` column. `SyncSchemaTests.everyTableHasAnIDWithTheUUIDDefault` fails when a table does not. A rebuild of a synced table changes the schema that the sync engine stores. When only the primary key column changes, the engine changes no row and sends nothing. `IDDefaultSyncTests` checks this. Any other change in a rebuild needs its own check.
- One-time reads for a decision, such as the photo choice before a brush, use `database.read` with a shared query from `Queries.swift`.
- A preview seeds profiles with `ProfileWrites.insertForPreview(_:)` and events with `EventWrites.insertForPreview(_:)` (DEBUG only), because the app target does not import SQLiteData. Each takes drafts, and the profile insert returns the stored profile.
- Tests seed rows with `insertProfile(_:)` (a draft, which returns the stored row, or a model with a known id), `updateProfile(id:with:)`, `deleteProfile(_:)`, `insertEvent(_:)` and `insertLedgerEntries(_:)` (drafts or models, as `insertProfile`), `deleteEvent(_:)`, and `setMilestoneRecord(_:for:)` in `TestSupport.swift`, which call the write functions. Tests read rows with `allProfiles()`, `storedProfile(_:)`, `storedEvents(for:)`, `storedLedgerEntries(for:)`, `storedTokenBalance(for:)`, `streakKeeperOpportunity(for:now:calendar:)`, and `milestoneRecord(for:)` there. `saveBrush` and `redeemStreakKeeper` there run the writes in one transaction, as the view models do.

Backup packages (`BackupPackage.swift`):

- A backup is a package folder with the extension `glistenbackup`. Its type is `net.brianpartridge.glisten.backup` (`UTType.glistenBackup`). It conforms to `com.apple.package` and `public.composite-content`. `Glisten/Info.plist` exports the type and sets `UIFileSharingEnabled` and `LSSupportsOpeningDocumentsInPlace`, so the Files app shows the app's Documents folder. The app declares no document types.
- The package holds `Glisten.sqlite` and `manifest.json`. `BackupPackage.write(from:)` with a database writer makes the database with `VACUUM INTO`. With a `Database` inside a transaction, it uses the SQLite online backup API (`Database.backup(to:)`) into a new `DatabaseQueue`, sets the copy to a rollback journal, and removes any `-wal` or `-shm` file. Both copy only the main database. It reads the counts and the migrations from the copy, not from the live database. It writes the manifest last, so a package with no manifest is not complete.
- The manifest is frozen at format version 1: `formatVersion`, `createdAt` (ISO 8601 with milliseconds, UTC), `appVersion`, `appBuild`, `migrations` (the applied identifiers, in order), `profileCount`, `brushingEventCount`, `tokenLedgerEntryCount`, `databaseFilename` (always `Glisten.sqlite`), and `databaseSHA256` (lowercase hexadecimal). Do not change these fields. For a new field, add a new format version and keep the version 1 reader.
- Import stages the package first (`BackupPackage.stage`). It never changes the picked package. It copies the database into a new folder in the work folder and checks the hash and `PRAGMA integrity_check`. A migration that this app does not know gives `newerSchema`. Applied migrations that are not the first migrations of this app, in order, give `divergentHistory`. Then it migrates the copy to the current schema, runs `PRAGMA foreign_key_check` (so each ledger link points to an event in the backup), reads all rows as `@Table` values, checks the counts against the manifest, rejects a profile, event, or ledger id that is in the backup more than one time (`ExportFile.validateUniqueIDs`), and checks the ledger. SQLite keeps two TEXT ids that differ only in letter case as two rows, but they decode to one UUID, and the upserts would merge them. An enum text that the app does not know reads as `.unknown(text)` and does not reject the file (see "Stored enums"). A row that cannot be read for another reason, for example a bad date, rejects the file. The staged copy is removed before `stage` returns.
- The staged copy uses `GlistenSchema.makeMigrator` with `eraseOnSchemaChange` false and an empty `FakeKeyValueStore`, so the data migrations never copy live defaults into a restored file.
- Never open a staged copy with a `SyncEngine`.
- The restore (`BackupPackage.replaceAll(with:in:)`) is a diff restore in one write transaction. It reads the live rows. Then it upserts each new or changed staged row: profiles, then album entries (`profileAlbumSelections`, with the delete of each live entry that the backup does not have), then events, then ledger entries. It skips a row that is equal to its live row after the dates are rounded to the millisecond (`RestoreComparison`). Then it deletes the live rows that the backup does not have: ledger entries, then events, then profiles. So iCloud sync sends only real changes. The full-row `@Table` upsert is the one exception to the "name your columns" rule: the rows come from a copy that is migrated to the current schema, so a full-row upsert carries every column, also a column that a later version adds. The dates go through `ExportV2.storedDate`, so they keep their millisecond. `BackupPackageTests` compares every column of every table (from `PRAGMA table_info`) before and after a round trip. `BackupDiffRestoreTests` counts the writes with temporary triggers. When you add a table, add it to the restore.
- Safety backups: each import (package or JSON) first writes a package of the current data to `Documents/Pre-Import Backups/` (`ProfileTransferViewModel.defaultSafetyBackupDirectory`). The name is `Glisten-Pre-Import-<UTC time>.glistenbackup`, so the names sort in time order. Only the newest 5 safety backups are kept. Other files in the folder are not touched. If the safety backup fails, the import stops and changes nothing. If the restore fails after the backup, the transaction rolls back and the backup file stays. The result message names the safety backup file and the profile count from the `ImportResult`. After a restore, `ProfileTransferViewModel` reads the profiles one time and reschedules the reminders. When the transfer sheet closes, the debug menu goes back to the profile list if the selected profile is gone.
- Restore with sync running: the safety backup and the restore (package or JSON) run in one write transaction (`BackupPackage.restoreWithSafetyBackup`). The backup comes first, before the restore writes. GRDB runs one write at a time on the writer connection, so no sync write can commit between the backup and the restore. A change from such a gap would be in neither, and the restore would remove it. The engine keeps running, so the restore changes go to iCloud through the normal live path. Do not stop the engine for a restore. See "Sync pause" in "iCloud sync" below for the reason.
  - The transaction is `DEFERRED`. GRDB starts a plain `write` with `BEGIN IMMEDIATE`, and the SQLite backup API returns `SQLITE_BUSY` while its source is in a write transaction. A deferred transaction takes no write lock until its first write. So the backup copies the committed state. A backup after the first write fails, so a safety backup can never hold restored rows. `RestoreSafetyBackupTests` checks this, also with a sync-style write that commits just before the restore.
  - `VACUUM INTO` cannot run inside a transaction, so the safety backup of a restore uses the page copy.
- Before a restore, `ProfileTransferViewModel` calls its injected `syncBeforeRestore` closure. The debug menu passes `SyncController.syncNow()`. If the sync fails, the restore still runs, and the result message says that other devices can add back recent changes. `ViewState.isRestoring` is true from the confirmation until the restore ends. While it is true, the view model ignores Done, Back Up, Restore, a new pick, and Cancel, and the view turns off its buttons and sets `interactiveDismissDisabled`. The restore takes the folder of its picked copy when it starts, and its cleanup removes only that folder.
- "Force all rows to iCloud" (issue #95): a toggle on the restore screen of the debug menu. It is off by default, and a new sheet starts with it off. It applies only to a package restore, not to a JSON import. With it on, `BackupPackage.replaceAll(with:forceAllRows:in:)` also upserts each staged row that is equal to its live row, album selections included. In SQLiteData 1.13.0 each update of a synced row gives the row a change time of now and queues it for upload, also when no value changes. On a conflict, the engine merges field by field, and the newer change time wins. So the backup wins over a change from another device that is older, also a change on the server that was not fetched. The cost: every row uploads again, and an older edit on another device that did not sync yet is lost. `BackupDiffRestoreTests` and `ProfileTransferViewModelTests` count the writes with the toggle off and on.
- Automatic backups: when the app becomes active, `AppModel.appBecameActive()` calls `AutomaticBackup.writeIfDue(of:in:now:appVersion:appBuild:)`, which writes `Documents/Automatic Backups/Glisten-Automatic-<UTC time>.glistenbackup` if the newest one is 24 hours old or older. The time comes from the file name. Only a complete package counts: it has a valid manifest and its database. A name with a time after now does not count. So an interrupted write or a wrong clock cannot stop the backups. Only the newest 7 complete packages are kept. An incomplete package is not counted, so it cannot push out a complete backup. The prune removes each incomplete package with the same prefix, because it cannot be restored. The prune never removes the new backup (`keeping`). The same rule applies to pre-import backups. Account change backups pass `keep: nil` and are never pruned, so an incomplete one stays. A database with no profiles gets no automatic backup, so empty backups never push out good ones. The decision uses the `profileCount` in the manifest of the new backup, not an earlier read, because a sync delete can commit just before the backup. An empty backup is removed. The old backups are pruned only after a backup with profiles is kept. These backups are the safety net if the iCloud data is deleted.
- A backup holds only app data. `VACUUM INTO` and the page copy copy only the main database. The CloudKit metadatabase is a separate attached file, and the sync triggers are `TEMPORARY`. `BackupWithSyncTests` checks this for both kinds.
- File system seam (issue #120): each file operation of the backup, prune, and import code goes through the `FileSystem` protocol (`FileSystem.swift`): exists, folder exists, regular file, read, write, list, make a folder, copy, and remove. No code moves a file, so the seam has no move.
  - The live value of `@Dependency(\.fileSystem)` is `RealFileSystem`. The test and preview values are a new, empty `FakeFileSystem`.
  - The entry points read the dependency: `DataTransfer` and `AutomaticBackup.writeIfDue` at the start of each function, and `SyncController` and `ProfileTransferViewModel` at init. They pass it as the `fileSystem:` argument to each `BackupPackage` function. A `BackupPackage` function never reads `@Dependency`, because the safety backup runs on the database queue.
  - SQLite opens its own files. `VACUUM INTO`, the page copy, the facts read from the copy, and the open of the staged copy always need a real file. With `FakeFileSystem`, a package write fails, and the stage stops with "cannot be opened" after the hash check.
  - The fake follows a symbolic link only as the last component of a path. `createSymbolicLink(at:withDestinationURL:)` and `node(at:)` are for tests.
  - The code that writes a package takes a `writePackage` closure where a test needs the rules without SQLite: `BackupPackage.writeSafetyBackup(in:now:prefix:keep:fileSystem:writePackage:)` and `AutomaticBackup.writeIfDue(in:now:fileSystem:writePackage:)`. Tests give `writeFakePackage(at:in:…)` from `TestSupport.swift`.

Key-value data: package code reads and writes defaults only through `@Dependency(\.keyValueStore)`. The live value is `RealKeyValueStore` over `UserDefaults.standard`. Tests and previews get a new, empty `FakeKeyValueStore`. Package code must not name `UserDefaults.standard` outside `RealKeyValueStore`. The package now only reads old keys from the store, in migrations. The app target still keeps `hasCompletedOnboarding` in `@AppStorage`.

### iCloud sync

Glisten syncs all data to the private database of the CloudKit container `iCloud.net.brianpartridge.Glisten` with the SQLiteData `SyncEngine`. Sync is always on. There is no toggle. Sharing (issue #12) is not built yet. The engine uses `tables:`, not `privateTables:`, so sharing can come later.

- Synced tables: `profiles`, `brushingEvents`, `tokenLedgerEntries`, and `profileAlbumSelections` (`GlistenSync.tableNames`). `avatarImageData` syncs as a `CKAsset`. A new table goes into the `SyncEngine` tables list in `SyncController.start`, into `GlistenSync.tableNames`, and into the restore.
- Bootstrap: `bootstrapDatabase()` has no sync. In the live app only, the database attaches the metadatabase in `prepareDatabase` (`GlistenSync.databaseConfiguration`). A failed attach does not throw, because a damaged metadatabase must not block good app data. `MetadatabaseAttachment` keeps the first attach error. `bootstrapGlisten(syncController:)` then starts the engine through `SyncController.start(database:metadatabaseAttachment:)`. When the attach failed, the controller makes no engine and keeps the reason in `startError`. Never delete or replace the metadatabase file automatically, and never open a different main database. A database error still throws, and `GlistenApp` shows `DatabaseErrorView`. A sync error does not throw: `SyncController.startError` keeps it, the error is logged, and the app keeps working with the same database. A second start makes no second engine. Tests and previews start no engine.
- Account changes ("Back up, then ask"): on a sign out or an account switch, `SyncController` first writes a backup to `Documents/Account Change Backups/` (`Glisten-Account-Change-<UTC time>.glistenbackup`). It keeps all local rows and sets `accountChangePrompt`. `GlistenApp` shows the prompt in an alert. The delegate never calls `deleteLocalData()` itself. The default delegate of the engine deletes all local rows with no question, so always give the engine a delegate. The engine holds its delegate strongly, so the delegate is `SyncControllerDelegate`, which holds the controller weakly and forwards the account change. When the controller is gone, the delegate does nothing. These backups are never pruned. A sign in writes no backup and asks nothing.
  - The alert has two choices. "Use New Account" (for a sign out, "Remove from This iPhone") opens the parental gate. Only a pass of the gate calls `deleteLocalData()`. Just before the delete, the controller writes a new account change backup (`AccountChange.removalBackupURL`), because a brush or an edit saved while the prompt was open is not in the first backup. The backup and the delete run inside `withSyncPaused(_:)`, so no sync change commits between them. If that backup fails, nothing is deleted, the resolution is `removeFailed`, the error is logged, and the engine starts again. A cancel of the gate shows the alert again. "Keep on This iPhone" keeps the rows. The message names the backup file and tells the parent what each choice does.
  - If the backup fails, the alert shows the reason and offers only "Keep on This iPhone". Never remove local data without a backup.
  - Each new account change, also a sign in, first closes an open prompt and its gate, and clears a pass of the gate. Then a sign out or a switch shows its own prompt. So a parent never removes data under the words of an older change.
  - `AccountChange.resolution` records the choice. The debug menu shows it.
  - A kid can tap the alert. "Keep" changes no data, so it has no gate. The destructive choice has the gate.
  - The alert and the gate are on the root view of `GlistenApp`. While another sheet or the debug menu is open, the alert may not show. No test covers this.
- After `deleteLocalData()`, the metadatabase is empty. A restore of the account change backup then inserts each row as new, so each row uploads to the new account. `SyncControllerTests.useNewAccountThenRestoreUploadsEachRow` checks this with the mock CloudKit container that SQLiteData uses in tests. The restore is a diff restore: it also deletes rows that came down from the new account and are not in the backup. The restore UI is only in the debug menu.
- Known limit when the parent keeps the data (SQLiteData 1.13.0): the kept rows keep the sync metadata of the previous account. A row that synced to that account and does not change later is not sent to the new account. A row that changes later is sent. Version 1.13.0 has no public API that resets only the metadata. Issue #86 stays open for this limit. Do not write to `SyncMetadata`, and do not do a no-op update of each row: that marks each field as changed now and can overwrite newer edits from other devices. A restore of the backup with the kept rows does not fix it, because the diff restore skips rows that are equal. `SyncControllerTests.switchAccountsChangesNoRowAndNoMetadataBeforeTheParentChooses` pins that the delegate changes no row and no metadata before the choice.
- Sync pause (`SyncController.withSyncPaused(_:)`): the account change removal is the one use. Its backup only reads, and `deleteLocalData()` drops the triggers before it deletes the rows. A restore does not use it: the restore runs in one write transaction with the engine running, so its changes go to iCloud through the live path. The pause does this:
  1. If the engine runs, it calls `stop()`.
  2. It runs the work: the removal backup, then `deleteLocalData()`.
  3. It starts the engine again after the work, also after a thrown error, but only if the engine ran before. A start error is logged with `GlistenLog.withErrorLogging`.
  When there is no engine, or the engine is stopped, the work runs with no pause. While the engine is stopped, changes from other devices wait in iCloud and come down after the start.
  Known limit: a brush or an edit that commits after the removal backup and before the delete is not in the backup, and the delete removes it. No test covers it.
- Engine facts (SQLiteData 1.13.0): `stop()` does nothing when the engine is stopped. It does not wait for an event that the engine already handles, so a fetch that started before the stop can still write. `start()` does nothing when the engine runs. `isRunning` is true from `start()` until `stop()`. A local write is never lost. The sync triggers write a `PendingRecordZoneChange` in the same transaction as the row. At commit, a running engine takes the change. A stopped engine leaves it in the table, and the next `start()` or send takes it. No unstructured task is involved, so no change waits for a second start. `SyncPauseTests.aWriteWhileTheEngineIsStoppedUploadsAfterTheStart` checks this. `deleteLocalData()` calls `stop()`, drops the triggers, erases the metadatabase, deletes the rows of the synced tables, makes the triggers again, and always calls `start()` at the end. So after a removal the engine runs, also when it was stopped before. `SyncPauseTests` checks the pause with the mock CloudKit container. Version 1.13.0 also adds `syncEngine(_:quotaExceeded:scope:)` to `SyncEngineDelegate`. `SyncControllerDelegate` keeps the default, which does nothing.
- A deleted iCloud zone deletes the local rows, and no hook can stop it. The automatic backups are the safety net.
- Observation: the screens read with the SQLiteData fetch wrappers, which observe the database themselves. See "Fetch strategy" above. `ReminderSync` watches a `@FetchAll` of the profiles with `Observations`. `ProfileListViewModel.profiles` is a `@FetchAll`, so navigation follows a profile from iCloud sync. A fetch wrapper reads its first value and starts to observe in one step, so no commit between them is lost. There is no change stream: do not add one, use a fetch wrapper.
- Side effects of a remote change: a remote change reaches a screen only through its fetch. It never checks for a streak milestone. Only `brushingCompleted()` and `rewardPurchased()` check, so a brush from another device shows no celebration. `ProfileDetailFetchTests` checks this. `ReminderSync` reschedules reminders. A synced profile skips the create screen, so nothing asked for notification permission. In the foreground, a change that leaves a profile with an enabled reminder first calls `requestPermissionIfNeeded()`, then reschedules. A change in the background asks at the next `ReminderSync.appBecameActive()`. The request asks only when the permission is not determined, so a denial is never asked again. The onboarding create sheet opens only when there are no profiles (`NavigationStore.onboardingCompleted(hasProfiles:)`). If profiles arrive by sync before onboarding is done, `GlistenApp` sets `hasCompletedOnboarding` and opens no create sheet.
- Album and photo identifiers (issue #96): a local identifier is local to one device. A cloud identifier is the same on each device with iCloud Photos on. A smart album is stored by its subtype. A save of a picked album writes the album column, for older app versions, and a new `profileAlbumSelections` entry in one transaction. It removes only the entries that resolve on this device, so each device or library keeps its own album. A read uses the newest entry that resolves here, then the album column. The brush save writes `photoCloudIdentifier`. The no-repeat rule and the event thumbnails use the cloud identifier when the local identifier does not resolve. The cloud mapping is async, so the profile screen runs the album check in `.task(id: albumCheckKey)`. When `AlbumResolver` gives `.notFound`, the profile screen shows "Choose <name>'s album on this iPhone". A tap opens the parental gate, then the edit screen. The edit screen shows "Album not found on this iPhone" with the picker. `.notFound` needs full photo access. With limited or no access the answer is `.noAccess`, and no message shows. Never clear a stored identifier automatically, because the album is still on the other device.
- Backfill and refresh (issue #96, phase 4, `PhotoIdentifierBackfill.swift`): a migration cannot call Photos, so the app fills the cloud identifiers. `AppModel.appBecameActive()` runs `PhotoIdentifierBackfillRunner` each time the app becomes active. The runner clears the cache, waits for the first fetch of this launch to end (`SyncController.waitForFirstFetchEnd`, at most 60 s, no wait when sync does not run). It watches `SyncEngine.isFetchingChanges` through `SyncController.lastFetchEnded`, because a send alone brings no rows, then runs one pass. A pass that still runs blocks a second pass. A pass:
  1. Does nothing without full or limited photo access (`PhotoService.hasPhotoLibraryAccess()`). It never asks for access.
  2. Reads the album entries that are not smart albums, and the events with a `photoLocalIdentifier`.
  3. Maps all their local identifiers to cloud identifiers in one batch.
  4. Writes each `.found` cloud identifier that differs from the stored value: a NULL value is filled, and a changed value is refreshed. A cloud identifier made with iCloud Photos off can change after the library uploads. Only a device where the local identifier resolves writes, so the value does not change back and forth.
  5. Writes with `AlbumSelectionWrites.setCloudIdentifier` and `EventWrites.setPhotoCloudIdentifier`, in one transaction. Each is `find(id)` with a check of the local identifier and of a different value, and an update of only the cloud identifier column. So a second run writes nothing and sync sends nothing.
  6. Adds one album entry for a profile from before #96: a profile with an album column and no entry, when the album column resolves here. The entry gets the cloud identifier, or the smart album subtype, and no `createdAt`. `AlbumSelectionWrites.insertForAlbumColumn` adds it only while the profile has no entry and still has that album column. A NULL cloud identifier from a failed mapping is filled by a later pass. Two devices that both resolve the album can each add one entry. The next album save on a device removes each entry that resolves there.
  It never clears a cloud identifier, never changes a local identifier, and skips each mapping that is not `.found`.
- Photos facts from the #96 spike (`docs/spikes/96-photo-cloud-identifiers.md`, sections 6 and 7). The spike used one Apple Account with iCloud Photos on, an iPhone on iOS 27.2.1, and an iPad on iPadOS 26.5:
  - The stored cloud identifier is the `archivalStringValue` of a `PHCloudIdentifier`. iOS 27 deprecates `stringValue`. Do not use it.
  - A photo cloud identifier has the form `<uuid>:001:<hash>`. An album cloud identifier has the form `<uuid>:040:` or `<uuid>:260:`. The text is the same on each device. Do not parse it.
  - A smart album has no shared cloud identifier. Its cloud identifier is its local identifier, which is different on each device. Some smart albums are on only one device. So the app stores a smart album by its subtype.
  - Photos, user albums, and most shared albums resolve on another device. One shared album with an `FS-` cloud identifier did not resolve on the other device. The "Choose album" message covers it.
  - A cloud identifier that does not resolve gives error `3201`. No cloud identifier resolved to a wrong item. Error `3202` comes from media content matching, which applies only to photos.
  - With iCloud Photos off, only a photo can match on another device, by its media content. An album cannot match, so each device keeps its own album entry. `RealPhotoService` uses `localIdentifierMappings(for:)`, not `forSynced:`, so the content match stays.
  - One batch of 94 cloud identifiers resolved in 47 ms. Apple says that a mapping call can be expensive, so map all identifiers of a screen in one batch.
- CloudKit: the record type `profileAlbumSelections` and the field `brushingEvents.photoCloudIdentifier` are in the Production schema since 2026-12-07.
- Cache of resolved local identifiers (`PhotoIdentifierCache.swift`): `GlistenApp` makes one `PhotoIdentifierCache` and wraps each `RealPhotoService` of the screens (`makePhotoService`) in a `CachingPhotoService`. The wrapper answers cloud-to-local mappings from the cache and maps only the misses, in one batch. The cache keeps only `.found` and `.multipleFound` results, in memory, for one launch. The backfill clears it each time the app becomes active, because Photos can change in the background. A clear increments `generation`. A mapping that started before a clear stores nothing, so an older result never comes back into the cache. Before the wrapper uses a hit, it checks that each local identifier of the hit still names a photo or an album on this device (`photoExists`, then `albumAvailability`). A hit that fails the check is removed and mapped again, so a photo or an album that is deleted while the app stays open does not stay in the cache. Never write the cache to the database, a synced column, or a file: a local identifier is local to one device.

Schema rules for sync (`SyncSchemaTests` checks them):

- There is no sync migration. The schema is the same as before sync.
- An added column is nullable, or `NOT NULL ON CONFLICT REPLACE DEFAULT <value>`. A record from an older app version does not have the column, so a plain `NOT NULL` column fails.
- Never remove or rename a column or a table. Older app versions on other devices still send them.
- No unique index other than the primary key. Every `NOT NULL` column that is not a primary key or a foreign key has a default.
- `profiles.imageRevealStyle` and `profiles.tintColor` are in the baseline with no `NOT NULL`. Do not rebuild the table to add it, because a rebuild changes the synced schema. iCloud sync writes NULL for a new record that lacks a field. So the `init(decoder:)` of `ImageRevealStyle` and `ProfileColor` reads NULL as the default. An unknown text reads as `.unknown(text)` (see "Stored enums"). The migration "Set NULL imageRevealStyle and tintColor in profiles to defaults" repairs the rows that were stored before. A NULL from sync after it stays NULL in the row and reads as the default. Do not use either enum for an optional column: a NULL would read as the default, not as nil.
- Do not use CloudKit system field names (for example `recordName` or `creationDate`) or the `sqlitedata` prefix.
- The frozen column list in `SyncSchemaTests.frozenBaseline` is the schema at the start of sync. Do not change it. A table that a later migration creates goes into `SyncSchemaTests.tablesAddedAfterTheBaseline` with its columns as created. Do not change an entry there either.

CloudKit schema deploy:

- CloudKit adds a record type or a field to the Development environment only when a save sends it. A Production build cannot add one, and its save fails.
- SQLiteData 1.13.0 writes each column value to `encryptedValues`, and a second Int64 field per column for its last change time, named `<sqliteDataCloudKitSchemaName>_userModificationTime_<column>`. For a NULL column it sends no value field, but it still sends the change time field the first time (`removeValue` in `CloudKit+StructuredQueries.swift`).
- So a new column on a synced table (for example `brushingEvents.photoCloudIdentifier`) sends a new change time field with the next save of any row of that table, also with no write path for the column. Deploy that field to Production before testers get the build.
- A new table sends nothing until a build writes its first row. Deploy its record type before testers get the build with that write path.
- Never create a record type or a field by hand in the CloudKit Console. A wrong name or type breaks sync.
- The steps:
  1. In Xcode, run a Debug build on a device or simulator that is signed in to iCloud. A Debug build uses Development.
  2. Save at least one row of each changed table. For a new column, any new row sends its change time field. For a value field, make a row where the column is not NULL.
  3. Open the debug menu and tap "Sync Now".
  4. In the CloudKit Console, open `iCloud.net.brianpartridge.Glisten`, Development, Record Types. Check each new field and record type. If one is missing, make more data that sends it.
  5. Click "Deploy Schema Changes…". Check that the list holds only the new record types and fields, then deploy.
  6. Only then give testers the TestFlight build.
- A deploy to Production is permanent. A record type or a field cannot be removed from Production.

Manual steps for the owner (not done in code):

1. In Xcode, add the iCloud capability with CloudKit and the container `iCloud.net.brianpartridge.Glisten`, and the Background Modes capability with Remote notifications. The entitlements file (`Glisten/Glisten.entitlements`) and `UIBackgroundModes` are already in the project. A device build fails until the provisioning profile has these capabilities.
2. Check that Xcode Cloud can sign with the new capabilities.
3. For each schema change, follow "CloudKit schema deploy" below. A Production build cannot create record types or fields.
4. Never reset the Development environment while a device with real data uses it. The reset deletes the zone, and then the engine deletes the local rows.

### Developer snapshot and revert

Issue #95. Customers have no backup or restore UI. iCloud sync is not a backup: a delete, a bad restore, or a deleted zone goes to every device. The automatic backups (`Documents/Automatic Backups`) are the safety net. A developer uses the debug menu to take a snapshot of all data and to revert all devices to it later. A parent who needs data back contacts support: the parent sends a backup from the Files app, or installs a TestFlight build with the debug menu.

#### Environment rule

- A Debug build from Xcode syncs to the CloudKit Development environment.
- A TestFlight build syncs to the Production environment. Both TestFlight workflows set `GLISTEN_DEBUG_MENU=YES`, so a TestFlight build has the debug menu. To revert Production data, use such a TestFlight build. An App Store build has no debug menu.
- Take the snapshot and do the revert in the same environment. A restore in the other environment copies the data into that environment.
- Revert Production data only after the same steps work in Development.

#### Other devices rule

Before a revert, do one of these on each other device that syncs the same iCloud account:

- Make it online, open Glisten, and wait until the sync ends. The debug menu shows the time of the last sync end. Then keep Glisten closed on that device until the revert ends.
- Or remove Glisten from that device first. Install it again after the revert.

An offline device keeps its rows and its edits. When it comes online, it sends them. Its edits can then win over the snapshot, field by field, and an edit of a row that the revert deleted can add the row back. "Force all rows to iCloud" makes the snapshot win over each edit that is older than the revert, but not over an edit that is newer.

#### Take a snapshot

1. Open the debug menu: a two-finger triple tap, or a one-finger triple tap in the simulator.
2. Tap "Export and Import". Then tap "Back Up All Data".
3. Save the `.glistenbackup` package in the Files app, or send it to the Mac with AirDrop. Keep a copy off the device.

The backup needs no sync pause. The package copy reads one consistent snapshot in one read transaction.

#### Revert to a snapshot

1. Obey the other devices rule.
2. Put the package on the device in the Files app.
3. Open the debug menu. Tap "Export and Import".
4. Choose "Force all rows to iCloud". Leave it off for a normal revert. Turn it on when another device can have changes that this device did not fetch, or when the snapshot must win over each older edit. With it on, every row uploads again. See "Force all rows to iCloud" in "Backup packages".
5. Tap "Restore from Backup" and pick the package. Read the confirmation: it names the profile count and the date of the backup. Tap "Replace".
6. The restore first syncs. Then one write transaction writes a safety backup to `Pre-Import Backups` and makes the data equal the snapshot. The result message names the safety backup.
7. Tap "Done". In the debug menu, tap "Sync Now" and check that the time of the last sync end changes.
8. On each other device, open Glisten, tap "Sync Now" in the debug menu, and check the profiles, the events, and the token balances.

To undo a revert, restore the safety backup from `Pre-Import Backups` in the same way. Only the newest 5 safety backups are kept.

#### Zone reset (not tested)

The zone reset is the strongest reset. It deletes the CloudKit zone, so each device removes its local rows. Then one device restores the snapshot, and the snapshot uploads as new records. Brian tests these steps with two devices in Development first. Do not use them in Production before that test passes, and update these steps with the result.

Facts from SQLiteData 1.13.0: all records are in the zone `co.pointfree.SQLiteData.defaultZone` of the private database. When a device fetches the deletion of that zone, the engine deletes the local rows of the zone with no upload, and it saves the zone again. The reminders of the deleted profiles go away through `ReminderSync`.

1. On device A, take a snapshot. Also keep the snapshot that you want to revert to. Copy both packages to the Mac.
2. On each device, tap "Sync Now" in the debug menu, and wait until the sync ends.
3. In the CloudKit Console, open `iCloud.net.brianpartridge.Glisten`, Development, and sign in as the iCloud account of the devices. In the private database, delete the zone `co.pointfree.SQLiteData.defaultZone`.
4. On each device, open Glisten and tap "Sync Now". Check that the profile list is empty. Do not add data on any device.
5. Only when each device shows no profiles: on device A, restore the snapshot. Leave "Force all rows to iCloud" off. Each row is new, so each row uploads.
6. On device A, tap "Sync Now".
7. On device B, tap "Sync Now". Check that the profile, event, and token counts are the same as on device A.

Things to check in the test, and to write here:

- A device that is offline in step 3 and comes online after step 5. Does it fetch the zone deletion before it sends its own rows?
- The time from the zone deletion to the empty profile list on each device.
- The album identifiers. They are local to one device, so device B can show "Choose <name>'s album on this iPhone". That is expected.

### Navigation

`WelcomeView` (first launch) → `ProfileListView` → `ProfilePagerView` (horizontal page `TabView`, one `ProfileDetailView` per profile, swipe to switch kids) → `BrushingActivityView`. The pager owns the per-profile `ProfileDetailViewModel`s, draws the single ambient background and the shared toolbar (pages pass `isEmbeddedInPager: true` so they draw neither), and syncs the visible page to `NavigationStore` via `ProfileListViewModel.pageSelected(id:)`.

Toolbar: `ProfileDetailToolbarItems` holds the profiles, mute, and edit buttons. Declare it only once, in the view that owns the navigation bar. The pager declares it. An embedded page must not, or the buttons show two times while you swipe. The pager's mute button reads `ProfileListViewModel.muteWarningViewModel`. A stand-alone `ProfileDetailView` reads its own `muteWarningViewModel`.

Mute warning: the yellow `speaker.slash.fill` button is in the top right of the pager and of `BrushingActivityView`, only while the device is muted. A tap opens a popover that says how to turn sound on. `GlistenApp` makes one `DeviceMuteMonitor` with the `Mute.shared` callback and passes it to `ProfileListViewModel`. `ProfileDetailViewModel.task()` calls `start()`, which registers only one time. Each screen has its own `MuteWarningViewModel`, so a popover opens only on its own screen. Mute is not a status message, so the profile layout does not shift.

With exactly one profile, `ProfileListViewModel` selects it automatically at launch.

Sheets from the profile detail screen: parental gate → edit profile, and the Rewards Shop. `BrushingHistoryView` is pushed from "view all activity".

Deep links: the `glisten` URL scheme and reminder notifications (`userInfo["url"]`) both go through `AppRouter` and open a profile's detail screen. A notification that arrives before the router exists is held by `AppDelegate` and replayed.

### Brushing flow

State: `.none` → `.countdown(remaining:)` → `.brushing(elapsed:)` → `.completed`

`BrushingActivityViewModel` drives the countdown (1 s ticks) and the brush (0.1 s ticks) with a `Task` that iterates `clock.timer(interval:)` from `@Dependency(\.continuousClock)`. `viewDisappeared()` and completion cancel the task. The task holds the view model weakly, so it does not keep the view model alive.

`BrushingTimeline` (pure value, in `ViewState.timeline`) holds all elapsed-time math: `start(at:)`, `pause(at:)`, `resume(at:)`, `elapsed(at:)`, `progress(at:)`. It never reads a clock. On each tick the view model reads `@Dependency(\.date.now)`, asks the timeline for the elapsed time, and publishes `.brushing(elapsed:)`. A view can call `state.timeline.progress(at:)` with a frame date for smooth progress. `ViewState.seed` is a random `UInt64` from `@Dependency(\.withRandomNumberGenerator)`. It is set one time when the countdown starts, for repeatable reveal layouts.

The view model runs `handleBrushingStateChange` itself on each state change. The view does not forward `onChange(of: brushingState)`. A second call for `.completed` does nothing, so a brush is never saved two times. Pause only has an effect during `.brushing`.

`BrushingActivityView` draws the reveal with `TimelineRevealView` (`Glisten/Reveals/`). It passes `state.seed`, `state.brushingState`, and `state.timeline`. A `.tick` effect gets the 10 Hz progress from `.brushing(elapsed:)` and no `TimelineView` runs. An `.everyFrame` effect gets `state.timeline.progress(at: context.date)` from `TimelineView(.animation(paused:))`. The schedule is paused when the brush is paused or not in `.brushing`. The progress is 0 before the brush starts and 1 after completion. The view reads `context.date` directly because in the app it and `@Dependency(\.date.now)` are both the real clock.

Every reveal is complete at progress 1, so no style reports its end from a view. On completion `BrushingActivityViewModel` shows the full image (`imagePresentation = .scaledFullScreenImage`) for every style, saves the brush with `BrushSave.write(_:now:calendar:in:)` in one `database.write`, builds the completion summary from the rows that the save wrote, reschedules notifications, and calls `onBrushingCompleted` so the detail screen refreshes and checks for a streak milestone. `BrushSave.write` inserts the `BrushingEvent`, asks `TokenCalculations` for the ledger entries, and inserts them in one write transaction, so an event with no tokens or tokens with no event cannot occur. When the save throws, the view model logs the error and sets `ViewState.saveFailed`. The completion card then says "This brush was not saved." and shows no token, day, or streak line and no confetti. The full photo still shows. The view model does not call `onBrushingCompleted`, so no milestone check runs. The event timestamp and the token and streak calculations use `@Dependency(\.date.now)` and `@Dependency(\.calendar)`. The view model pauses itself when the app resigns active.

Floating control (issue #72): when `state.controlStyle` is `.floating`, `BrushingActivityView` shows `FloatingBrushingControl` in place of the countdown card and the bottom bar. The control is large in the center during the countdown, then moves to `state.floatingControlCorner`, which starts at `.bottomTrailing` for each brush and is not stored. During a drag the control follows the finger. The drag is a high priority gesture in the global coordinate space, so the button does not take the touch and the translation does not change as the control moves. A tap still goes to the button. When the finger lifts, the control snaps to the corner nearest the predicted end of the drag, with a light haptic. With Reduce Motion on, the control cross-fades in place of a move. The control is 156 pt wide, the height of the legacy bar. The ring has flat ends. The track is Liquid Glass with a 35% black tint, so it shows on light and dark photos. The track has a tick at 12 o'clock and at each milestone sound (`BrushingCalculations.milestonePercents`), and a tick turns white when the ring reaches it. Only the `ProgressRing` subview runs a `TimelineView`. On completion the control calls `confettiOriginChanged(to:)` with its center in the `BrushingScreen` coordinate space, and `completionCardCentered(at:)` does nothing. At completion the view model also sets `isFloatingControlVisible = false`, so the control fades out at once and shows no icon.

Photo choice (`BrushPhotoPicker.pick`, then `RealPhotoService.getRandomPhotoIdentifier`): prefer a photo this profile has never seen; otherwise avoid the most recently used half of the album. The picker gives the photo of each event on this device: the local identifier that the cloud identifier maps to, else the stored local identifier (`EventPhotoIdentifiers`).

### Tokens and rewards

`TokenCalculations` decides what to credit after a brush. `LedgerWrites` inserts ledger entries. The brush save (`BrushSave.write`) and the redemption (`StreakKeeperWrites.redeem`) each run in one write transaction. The redemption reads the balance for its decision in its own transaction. The balance is `max(0, SUM(amount))`. `TokenLedger.balance(of:log:)` (`Queries.swift`) computes it. It gives 0 and logs an error when the sum overflows, so each reader gives it the entries of `TokenLedgerEntry.forProfile(_:)`, the newest first. The shop is reached from the token panel on `ProfileDetailView` → `RewardsShopView`. See `Rewards.md` for product rules. Only the Streak Keeper is implemented; badges are a design only.

Events added by hand in history do not earn tokens. Deleting an event does not remove its ledger entries.

### Reminders

Each profile has an optional morning and evening reminder (`BrushingReminder`). `RealNotificationScheduler.rescheduleAll(profiles:)` removes all pending requests and adds one repeating `UNCalendarNotificationTrigger` per enabled reminder. It runs when the app becomes active (through `ReminderSync.appBecameActive()`), after a brush completes, and after a profile save. `ReminderSync` also runs it after a database change that changes a profile id, name, or reminder, for example a change from iCloud sync or a deleted profile. A brushing event or a ledger change does not reschedule. `AppModel` makes one `ReminderSync`, and `AppModel.task()` runs it. A reminder is never skipped because of a recent brush.

`FakeNotificationScheduler` records its calls (`rescheduleAllCallCount`, `removedProfileIds`, `permissionRequestCount`, `testNotifications`), so tests can check that a view model uses the injected scheduler.

### Dependency injection at UIKit boundaries

Types that need UIKit or system services are injected into ViewModels as protocols/closures rather than accessed directly. This keeps the package headless-compatible:

- `SoundManager` — injected into `BrushingActivityViewModel`; `RealSoundManager` conforms in the Xcode target; `FakeSoundManager` is the default (used in tests/previews)
- `NotificationScheduler` — injected into all VMs that schedule notifications; `FakeNotificationScheduler` is the default (used in tests); `RealNotificationScheduler.shared` is passed from `GlistenApp`
- `PhotoService` — protocol in package; `RealPhotoService` in Xcode target; `FakePhotoService` in package for tests
- UIKit closures — `onSetIdleTimerDisabled`, `onObserveBackground`, `onUpdateTipParameters`, etc. are injected as optional closures; views or `GlistenApp` provide them, tests omit them
- `BrushingActivityServices` — the sound manager factory, UIKit closures, and the brush duration and control style providers for the brushing screen. Both values are read when a brush starts, so debug menu changes apply to the next brush. `GlistenApp` passes `.live` to `ProfileListViewModel` in the factory that it gives to `AppModel`. The list passes it to each `ProfileDetailViewModel`
- `DeviceMuteMonitor` — made once by `GlistenApp` with an `onRegisterMuteCallback` closure over `Mute.shared`. `Mute.shared.notify` holds one callback, so never register it from a screen. Pass the monitor down: `ProfileListViewModel` → `ProfileDetailViewModel` → `BrushingActivityViewModel` (`deviceMuteMonitor:`). The default is a monitor that is never muted
- The brushing screen's view model: `ProfileDetailViewModel.startBrushingButtonTapped()` creates the `BrushingActivityViewModel` from the current profile, with the parent's `BrushingActivityServices`, `DeviceMuteMonitor`, `notificationScheduler`, and photo service. The navigation destination only shows it, and `brushingActivityDisappeared(_:)` releases it

The scheduler default is a fake, so a missed argument fails silently in the app. When a parent ViewModel creates a child, pass `notificationScheduler`, `deviceMuteMonitor`, and the other injected services through explicitly.

### Parallax background

The ambient background moves with the tilt of the phone (issue #66).

- The tilt comes from the system motion effects, not from Core Motion. `ParallaxMotionReader` adds `TiltReportingMotionEffect` to an invisible view. The effect changes no property. It writes the viewer offset to `ParallaxTiltSource.tilt` as a `ParallaxTilt`. So the app needs no usage key and shows no permission prompt. Do not add Core Motion for this effect.
- `GlistenApp` makes one `ParallaxTiltSource`, adds the reader as a background of the root view, and puts the source in the environment (`\.parallaxTiltSource`). Sheets get it from the environment. With no source, for example in a preview, the tilt is zero.
- The tilt is not observed. `AmbientBackgroundView` reads it one time for each frame of its 30 Hz `TimelineView`, so a new tilt causes no view update of its own.
- `AmbientBackgroundLayout` moves each depth group by `ParallaxCalculations.offset`: the glow circles are `far`, the blurred symbols are `middle`, and the sharp symbols are `near`. The gradient and the foreground do not move. Do not add foreground movement or a new layer without a decision from Brian.
- Screens: the profile list, the pager, and the Rewards Shop. The brush screen passes `isParallaxEnabled: false`. Welcome has its own background with no parallax.
- Reduce Motion: the background draws one time with no timeline, so it does not move. UIKit also stops motion effects with Reduce Motion and in Low Power Mode. There is no app check and no app setting.
- The simulator gives no motion. Use the "Parallax tilt sliders" preview in `AmbientBackgroundView.swift`, and check on a device.

### UIImage boundary

`Profile.avatarImageData: Data?` stores avatar image bytes. `Profile+UIKit.swift` (Xcode target only) adds `var avatarImage: UIImage?`. ViewModels work with `Data`; views convert with `UIImage(data:)`.

### Debug-only affordances

- `#if DEBUG_MENU`: the debug menu (`Glisten/DebugMenu/`). `DebugMenuPresenter` adds a tap gesture to the window and presents `DebugMenuView` on the top view controller
- `#if DEBUG`: long-press an event row to delete it
- `#if targetEnvironment(simulator)`: 5-second brushing when the debug menu sets no duration
- The floating brushing control, only when the debug menu selects it

## Errors: log or report

- Log a runtime error. A runtime error can occur in a correct app: a failed read or write, a failed backup, a damaged metadatabase, a sync engine that does not start, or bad data from iCloud sync or a restore, for example a token ledger that overflows. Each of these has a safe result or an alert.
- Use `@Dependency(\.glistenLog)` (`GlistenLog.swift`). `withErrorLogging(_:_:operation:)` logs at `.error` and returns nil, so the caller gives the safe result. `error(_:_:error:privateDetail:)` logs one error. The live value writes to `os.Logger` with the subsystem `net.brianpartridge.Glisten` and the category `database`, `sync`, `backup`, or `photos`. App target code uses `GlistenLog.live`.
- Capture the log at init (`@ObservationIgnored @Dependency(\.glistenLog) private var log`). Before a closure that runs on a database queue, copy it to a local (`let log = log`). A `@Dependency` read on another queue can get the default value.
- Call `reportIssue` only for a programmer error: an impossible state or a wrong argument. In a test, a reported issue fails the test unless `withKnownIssue` wraps it. Do not use `withErrorReporting` for a runtime error.
- Log no personal data. The message is public in the log, so it is a fixed text with no name, no file path, and no ID. Give an ID in `privateDetail`. The error description is always private.
- In a test, check the safe result. The test value (`GlistenLog.none`) drops each entry, so a test that does not check a log sets nothing. To check that an error was logged, create the object inside `withDependencies { $0.glistenLog = recorder.log }` with a `LogRecorder`. Do not read the system log.

## Stored enums

Three columns hold the text of an enum: `profiles.imageRevealStyle` (`ImageRevealStyle`), `profiles.tintColor` (`ProfileColor`), and `tokenLedgerEntries.reason` (`TokenLedgerReason`). A newer app version can add a case, and iCloud sync brings its text to an older version. Issue #118.

Rule: a stored text that this version does not know never fails a read. The app shows a fallback. No write replaces the stored text with the fallback.

- Each of these enums conforms to `StoredEnum` (`StoredEnum.swift`) and has `case unknown(String)`. `init(rawValue:)` never fails: a text that this version does not know gives `.unknown(text)`, and `rawValue` gives the text back. `init?(knownRawValue:)` is nil for it. `isKnown` is false for it.
- `allCases` holds only the known cases. A picker and a preview list never show `unknown`.
- Equality and the hash compare the stored text, so `.unknown("Fade") == .fade`. Only `init(rawValue:)` makes `unknown`. Do not write `.unknown(...)` in app code.
- `Codable` and the database binding use `rawValue`, so the JSON export, the backup, a full-row upsert, and a named-column write keep the text.
- Show `resolved` or the display properties. An unknown style plays Bubbles (`ImageRevealStyle.fallback`). An unknown color shows Blue (`ProfileColor.fallback`). Nothing shows a ledger reason, and the balance counts the amount of each entry. No message asks the parent to update the app.
- Write the value as it is, never `resolved`. The edit form loads the stored value, so a save that does not change the picker writes the same text. The picker and the color grid then show no selection. A parent who picks a known value replaces the text. That is a real choice.
- The backup stage, the restore, and the version 2 JSON import keep the text. The legacy migration and the legacy JSON import use `init?(knownRawValue:)` with the old fallbacks, because those formats are older than any new case.
- The sync engine reads the full row before it sends a change and before it merges a remote change. A read that fails drops the change, so this rule also keeps sync working.
- Tests: `UnknownStoredValueTests.swift` and `UnknownStoredValueSyncTests` in `SyncTests.swift`.

### Adding a case to a stored enum

1. The first release with tolerant reads is version `<X>`. Brian writes the real number here when #118 ships.
2. Ship a new case of `TokenLedgerReason`, `ImageRevealStyle`, or `ProfileColor` only when every device that syncs the data runs version `<X>` or later. A device with an older version cannot read the table after it gets the new text. Brian checks the version on each device in the debug menu.
3. Add the case, add it to `allCases`, add its text to `rawValue`, and add it to each `switch`. Never change the text of a known case.
4. A new stored enum conforms to `StoredEnum` from its first release.

## Privacy manifest

`Glisten/PrivacyInfo.xcprivacy` is the privacy manifest of the app. `GlistenCore` is a static library in the app, so this manifest also covers the package code.

Contents:

- `NSPrivacyTracking` is false, and `NSPrivacyTrackingDomains` is empty. The app has no network code of its own, no analytics, no ads, and no tracking.
- `NSPrivacyCollectedDataTypes` is empty. The data stays on the device and in the user's private CloudKit database, which the developer cannot read. The App Store privacy label is "Data Not Collected". The label and the manifest must agree.
- `NSPrivacyAccessedAPITypes` has one entry: `NSPrivacyAccessedAPICategoryUserDefaults` with reason `CA92.1`. The app reads and writes its own defaults: `@AppStorage("hasCompletedOnboarding")` and `RealKeyValueStore`.

Rules:

- A new use of a required reason API needs a manifest entry in the same PR. Apple lists the categories: file timestamp, system boot time, disk space, active keyboards, and user defaults. Use the reason code from Apple's list that matches the real use.
- Examples of file timestamp APIs: `creationDate`, `modificationDate`, `.contentModificationDateKey`, `attributesOfItem(atPath:)`, and `stat`. The backup code reads only `.isSymbolicLinkKey` and `.isRegularFileKey` (in `RealFileSystem.isRegularFile`), and takes the backup time from the file name, so it needs no entry.
- A new collected data type, a tracking domain, or a third-party SDK that sends data needs a manifest change and a change of the App Store privacy label. Ask Brian first.
- Dependencies: GRDB and swift-sharing ship their own manifests in their resource bundles (`GRDB_GRDB.bundle` and `swift-sharing_Sharing.bundle` in the app). The other packages use no required reason API. After a dependency update, check the new version again.
- To check: archive the app, then use "Generate Privacy Report" on the archive in the Xcode Organizer.

## Naming conventions

### Protocols and implementations

- **Protocol**: plain noun — `SoundManager`, `NotificationScheduler`, `PhotoService`
- **Real implementation**: `Real` prefix — `RealSoundManager`, `RealNotificationScheduler`, `RealPhotoService`
- **Test/preview/stub implementation**: `Fake` prefix — `FakeSoundManager`, `FakeNotificationScheduler`, `FakePhotoService`

Do not use `Protocol` or `ing` suffixes for protocol names (`SoundManagerProtocol`, `NotificationScheduling` are wrong). Do not use `NoOp`, `Test`, or `Mock` prefixes for test implementations.

## Conventions

- **Swift Testing** framework (`@Test`, `#expect`), not XCTest
- `AppModel` and all ViewModels are `@MainActor` — test structs must be `@MainActor` too
- Test suites that touch the database use `@Suite(.dependencies { try $0.bootstrapDatabase() })`, which gives each test a fresh in-memory database with all migrations applied
- Tests never touch real persistent state. Each test gets a fresh in-memory database and a fresh `FakeKeyValueStore`. To seed defaults, set `$0.keyValueStore` before `bootstrapDatabase()` in the `.dependencies` trait, because the legacy migration reads the store
- No default argument reads the wall clock. Do not write `Date()`, `.current`, or `Calendar.current` as a default argument in `GlistenPackage`. Calculation enums and write functions take `referenceDate` / `now` and `calendar` as required parameters, and the model initializers require `id`, `timestamp` (`BrushingEvent`, `TokenLedgerEntry`), and `birthday` (`Profile`). Do not call `Date()` inside new logic. Only a `Real` type or a dependency live value may read the wall clock
- ViewModels read time from `@ObservationIgnored @Dependency(\.date.now)`, `@Dependency(\.calendar)`, and `@Dependency(\.continuousClock)`. Do not use `Date()`, `Calendar.current`, or `Timer` in a ViewModel. Keep elapsed-time math in a pure value that takes dates as parameters, such as `BrushingTimeline`
- No test reads the wall clock, the current calendar, or the local time zone. Do not use `Date()`, `Calendar.current`, `TimeZone.current`, or a `Calendar(identifier:)` without a time zone in a test, and do not set `$0.date = DateGenerator { Date() }` or `$0.calendar = .current`. Use `testNow`, `testCalendar`, `testBirthday`, and `Calendar.fixed(_:)` from `TestSupport.swift`, and pass them through the `.dependencies` trait or the explicit `now` / `calendar` parameters. Do not use `DateFormatter.doesRelativeDateFormatting`, because it compares with the system clock. Use `RelativeDayCalculations.dayName(for:now:calendar:)` instead. Before an array index in a test, check the count with `try #require`
- No test sleeps for a fixed time, and no test polls with a loop of `Task.yield()` or `Task.sleep`. Wait on a signal: `Observations`, a database observation, a `TestClock` advance, or an `AsyncStream` from a fake. `waitUntil(timeout:_:)` in `TestSupport.swift` waits on `Observations` of a condition. `nextValue(of:timeout:)` waits for the next value of an `AsyncStream`. The condition must read only observable state, so a fake that a test waits on is `@Observable` (see `FakeNotificationScheduler`)
- Each wait has a timeout. The default is `defaultWaitTimeout`, 2 seconds. At the timeout the wait throws `WaitTimeoutError` with the file and line of the wait, so the test fails in seconds. Parallel tests can keep the main actor busy past the deadline, so a wait does not drop a signal that was sent in time. At the timeout, the wait first lets the jobs that are already in the main actor queue run. Then it cancels its operation and waits for the result. `nextValue` keeps a stream value that came before the cancel. `waitUntil` then checks its condition one more time on the main actor. Pass a longer `timeout` only for a real reason, and write the reason in a comment. Do not use `.timeLimit` for a wait: its minimum is 1 minute. A test should take no more than a few seconds
- A test writes a file only when the file is the subject of the test, for example `VACUUM INTO`, the page copy, the package layout, a staged copy that SQLite opens, or the `SyncEngine` metadatabase. Such a test is an IO test: it has the `.io` tag (`Tag.io` in `TestSupport.swift`), and its suite or test sets the real file system with `$0.fileSystem = RealFileSystem()` in `.dependencies`, or `.dependency(\.fileSystem, RealFileSystem())`. A JSON import writes a safety backup with the page copy, so a test of a JSON import that must succeed is an IO test too. Each other test uses `FakeFileSystem`, the test value, and an in-memory database. Test the manifest checks, the names, and the prune rules on the fake, as `BackupRetentionTests` does
- Each test runs headless: no app, no simulator, no real Documents folder, no real `UserDefaults`, and no network
- A slow calculation runs once for each input in a test run. Share the result between the tests of a suite in a `static let`, check the cheap part on its own, and check a rule on the smallest input that proves it. See `SlidingTileRevealLayoutTests`
- Timer tests use `TestClock` and a controlled date that move together. See `BrushTime` in `TestSupport.swift`. Wrap each timer test in `withSerialTestExecutor` and mark the suite `.serialized`. Do not call `withMainSerialExecutor`. It sets one global executor hook and puts the old value back at its end, so a test in another suite that ends turns the hook off while this test runs. `withSerialTestExecutor` counts its users and keeps the hook on until the last one ends. A SwiftLint custom rule in `GlistenPackage/Tests/.swiftlint.yml` blocks the direct call
- A `@Dependency` value set in a suite `.dependencies` trait overrides the value that a ViewModel captured at init, also inside the ViewModel's own tasks. For a per-test clock or date, do not set `date` or `continuousClock` in the suite trait. Create the ViewModel inside `withDependencies` instead
- `FakeSoundManager` records its calls (`calls`, `playedSounds`), so tests can check sound cues
- Dates and calendars: package code does not call `Date()` or `Calendar.current` directly. ViewModels read `@ObservationIgnored @Dependency(\.date.now)` and `@ObservationIgnored @Dependency(\.calendar)` and pass them to calculation enums (see `ProfileCreationViewModel`). App-target code outside a view model passes `Date()` and `.current` explicitly, for example in previews. Tests set both with the `.dependencies` trait or `withDependencies`, and use a calendar with an explicit time zone
- Random values: a function that picks a random value takes `using generator: inout some RandomNumberGenerator`, plus a convenience that uses `SystemRandomNumberGenerator` (see `ParentalGateCalculations.generateChallenge` and `NotificationCalculations.randomMessage`). Tests pass the `GlistenCore` `SeededRandomNumberGenerator`. The test target has no generator of its own. For `@Dependency(\.withRandomNumberGenerator)`, tests set `WithRandomNumberGenerator(SeededRandomNumberGenerator(seed: 0))`
- Test ids: a test that sets an id uses `UUID(-n)` from Dependencies, for example `UUID(-1)`. Do not use `UUID()` or `UUID(uuidString:)!` for a test id. A negative id never matches an id from `UUIDGenerator.incrementing`, the test generator for `@Dependency(\.uuid)`, which starts at `UUID(0)`. Ids that must differ get different numbers. In a loop, compute the number, for example `UUID(-(100 + index))`, or use `testID(site:day:hour:)` from `TestSupport.swift` with a `site` number of its own. A suite that inserts drafts sets `$0.uuid = .incrementing` before `bootstrapDatabase()` in its `.dependencies` trait, so a test can check an exact id, for example `UUID(0)`. The test value of `uuid` reports an issue when an insert uses the default without this. Prefer a draft over a known id when the test does not need the id before the insert. An id in a JSON fixture string can keep its literal text. `TemporaryDirectory` keeps `UUID()`, because it makes a folder name, not a row id
- File reads: package code reads picked user files only through an injected seam with a real default (see the `readFile` and `copyPickedItem` parameters of `ProfileTransferViewModel`). JSON tests give the data in memory
- IO tests write files only in a per-test temporary folder (`TemporaryDirectory` in `TestSupport.swift`) and remove it in a `defer`. Pass that folder as the work folder and the safety backup folder. Never write to a real Documents folder in a test. A fake test uses paths under `/Fake`, so a SQLite open there fails and writes nothing
- `ProfileColor` raw values are capitalized (`"Blue"`) and `ImageRevealStyle` uses display strings (`"Slide Up"`). Both are stored in the database and in export files, so do not rename them. See "Stored enums"
- `LegacyProfile` decoding is backward-compatible — `birthday` and `brushingReminder` use `decodeIfPresent` with fallbacks
- All public types in `GlistenCore` conform to `Sendable` where required by Swift 6 strict concurrency

## Adding a Reveal Style

A reveal is a pure function of the image, size, progress, duration, and seed in `RevealConfiguration`. It owns no clock, no timer, and no `withAnimation`. At progress 0 the image is hidden. At progress 1 it is fully visible. See issue #22 for the full design.

1. Read "Adding a case to a stored enum" first. Add a case to `ImageRevealStyle` in `GlistenPackage/Sources/GlistenCore/Models.swift`, to its `allCases`, and to its `rawValue`. Do not rename existing raw values.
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
3. Put the spend in a write function that takes a `Database`, like `StreakKeeperWrites.redeem`, and re-check eligibility and balance inside it. The view model runs it in one `database.write`
4. Add a `TokenLedgerReason` case for the debit. Read "Adding a case to a stored enum" first
5. Update `Rewards.md`

## Pitfalls

- Prefer extracting logic from `BrushingActivityView` into calculation enums rather than adding inline code
- iPhone-only, portrait-locked (except `FullscreenPhotoView`); orientation controlled via `AppDelegate.orientationLock`
- Do not call `RealNotificationScheduler.shared` or `UNUserNotificationCenter` from package code outside `RealNotificationScheduler`. Inject `any NotificationScheduler` instead. `UNUserNotificationCenter.current()` crashes on macOS without an app context. For a new kind of notification, add a requirement to `NotificationScheduler` and record the call in `FakeNotificationScheduler`
- New types added to `GlistenCore` must be `public` for the Xcode app target to use them
- View model reads and writes log errors with `GlistenLog.withErrorLogging` or `database.write(logging:_:_:)` (category `database`). A failed read still returns an empty result, so a screen can look empty. Look for the error in the log first: Console.app or `log stream --predicate 'subsystem == "net.brianpartridge.Glisten"'`. The error description is private, so attach a debugger or install a logging profile to see it. A logged error does not fail a test. To check it, give the object a `LogRecorder` (`TestSupport.swift`)
- Never read `@Dependency(\.defaultSyncEngine)` directly. It has no live value, so a read crashes when the engine did not start. Use `SyncController.engine` and `SyncController.syncNow()`. A stopped engine is not nil: check `SyncController.isRunning`. `syncNow()` throws `notRunning` for a stopped engine, because the engine then returns with no fetch
- Never open a staged backup copy or a test database that other tests share with a `SyncEngine`. A test that makes an engine uses a file database in its own `TemporaryDirectory`, so the metadatabase is a file next to it, and the suite is `.serialized`. Stop each engine that a test starts, with `defer { engine.stop() }`.
- `bootstrapGlisten()` throws. Do not use `try!` or `try?` on it in the app. When it throws, `GlistenApp` shows `DatabaseErrorView` and creates no `AppModel` or view model. Never fall back to an empty or temporary database: the user could write new data over the data that is still on the device. Previews may use `try! bootstrapGlisten()`. Each preview that creates a view model calls it first, inside the `@Previewable @State` initializer of the view model, so the preview gets an in-memory database and seeds it one time. See the preview in `ProfileDetailView.swift`
