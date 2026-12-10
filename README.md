# Glisten

Glisten is an iPhone app that makes tooth brushing a game for kids.

While a child brushes, a photo from the family's library is revealed bit by bit. At the end of the brush, the whole photo shows.

## Who it is for

Parents and their kids. A parent sets up one profile for each child. The child picks their profile and starts a brush.

## What it does

- One profile for each child, with a name, birthday, avatar, and color.
- A two-minute brush timer that reveals a photo from an album the parent picks.
- Several reveal styles for the photo.
- Morning and evening reminders, sent as notifications.
- A brushing history, daily goals, and streaks.
- Tokens for each brush. Kids spend tokens in the Rewards Shop.
- The Streak Keeper, a reward that repairs one missed day in a streak.

A parental gate protects profile settings. The product rules for tokens and rewards are in [Rewards.md](Rewards.md).

## Requirements

- A Mac with Xcode. The app is developed with Xcode 27.2.
- iOS 27.0 or later. This is the deployment target of the app and of the package.
- The unit tests run on macOS 27.0 or later.
- iPhone only, in portrait.

The package downloads three Swift packages on the first build: `sqlite-data`, `swift-clocks`, and `swift-dependencies` from Point-Free.

## Open and run

1. Open `Glisten.xcworkspace`. Do not open `Glisten.xcodeproj`, because the project alone cannot find the `GlistenCore` package.
2. Select the `Glisten` scheme and an iPhone simulator.
3. Press Run (⌘R).

In the simulator, a brush takes 5 seconds, not 2 minutes. This makes manual tests fast.

To run on a device, set your own development team in the target's Signing settings.

## Run the tests

All tests are in the package and run on the Mac. They need no simulator.

```bash
swift test --package-path GlistenPackage
```

If this fails with `Invalid manifest`, your Mac uses the Command Line Tools and not Xcode. Run `xcode-select -p` to check. See [AGENTS.md](AGENTS.md) for the fix.

## Project structure

```
Glisten.xcworkspace   Open this file
Glisten/              The app: SwiftUI views and UIKit code
GlistenPackage/       Models, view models, logic, and all tests
```

The app follows MVVM. Each screen has a view model in `GlistenPackage`. Data is stored in a local SQLite database.

## More documentation

- [AGENTS.md](AGENTS.md): the full guide for build, run, architecture, and conventions.
- [Rewards.md](Rewards.md): the rules for tokens, the Rewards Shop, and the Streak Keeper.
- [SwiftUI MVVM Architecture.md](<SwiftUI MVVM Architecture.md>): the MVVM pattern this app uses.
