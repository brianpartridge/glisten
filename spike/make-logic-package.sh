#!/usr/bin/env bash
# Spike for issue #101. Makes a throwaway package in $2 with a subset of GlistenCore.
#   pure:   Foundation-only files (plus Dependencies for KeyValueStore) and their tests.
#   models: pure + Models.swift + ProfileColor (SwiftUI Color removed) + the calculations
#           that take model types, with StructuredQueries.
set -euo pipefail
variant=$1
out=$2
src=GlistenPackage/Sources/GlistenCore
tests=GlistenPackage/Tests/GlistenCoreTests

pure_sources=(AppRouter BirthdayCheck BrushingCalculations BrushingControlStyle BrushingState
  BrushingTimeline BubbleRevealLayout DeepLink FlipRevealLayout FloatingControlCalculations
  GridCalculations KeyValueStore MuteWarningViewModel NavigationStore ParentalGateCalculations
  PhotoService PuzzlePieceRevealLayout RelativeDayCalculations RevealEffectCalculations
  RewardItem SeededRandomNumberGenerator SlidingTileRevealLayout SlidingTileSolver)
pure_tests=(BirthdayCheck BrushingCalculations BrushingTimeline BubbleRevealLayout DeepLink
  FlipRevealLayout FloatingControlCalculations GridCalculations ParentalGateCalculations
  PuzzlePieceRevealLayout RelativeDayCalculations RevealEffectCalculations
  SeededRandomNumberGenerator SlidingTileRevealLayout)
model_sources=(Models EventGrouping NotificationCalculations StreakCalculations
  StreakKeeperCalculations StreakMilestoneCalculations TokenCalculations)
model_tests=(EventGrouping StreakCalculations StreakKeeperCalculations
  StreakMilestoneCalculations TokenCalculations NotificationCalculations ImageRevealStyle Profile)

sources=("${pure_sources[@]}")
testfiles=("${pure_tests[@]}")
deps='.product(name: "Dependencies", package: "swift-dependencies")'
pkgdeps='.package(url: "https://github.com/pointfreeco/swift-dependencies", from: "1.17.0"),'
if [[ $variant == models ]]; then
  sources+=("${model_sources[@]}")
  testfiles+=("${model_tests[@]}")
  deps+=', .product(name: "StructuredQueries", package: "swift-structured-queries")'
  pkgdeps+=' .package(url: "https://github.com/pointfreeco/swift-structured-queries", from: "0.39.0"),'
fi

mkdir -p "$out/Sources/GlistenLogic" "$out/Tests/GlistenLogicTests"
for f in "${sources[@]}"; do cp "$src/$f.swift" "$out/Sources/GlistenLogic/"; done
if [[ $variant == models ]]; then
  # Drop the two SwiftUI Color properties. Keep the rest of the enum.
  awk '/Returns the SwiftUI Color/{skip=1} /Emoji that represents/{skip=0} !skip' "$src/ProfileColor.swift" \
    | sed 's/^import SwiftUI$/import Foundation/' > "$out/Sources/GlistenLogic/ProfileColor.swift"
fi
for f in "${testfiles[@]}"; do
  sed 's/import GlistenCore/import GlistenLogic/' "$tests/${f}Tests.swift" > "$out/Tests/GlistenLogicTests/${f}Tests.swift"
done
# The time helpers of TestSupport.swift, up to the BrushTime class.
awk '/^\/\/\/ Drives the brush timer/{exit} {print}' "$tests/TestSupport.swift" \
  | sed -e 's/import GlistenCore/import GlistenLogic/' -e '/^import Clocks/d' -e '/^import ConcurrencyExtras/d' \
  > "$out/Tests/GlistenLogicTests/TestSupport.swift"

cat > "$out/Package.swift" <<EOF
// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "LinuxSpike",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    dependencies: [$pkgdeps],
    targets: [
        .target(name: "GlistenLogic", dependencies: [$deps]),
        .testTarget(name: "GlistenLogicTests", dependencies: ["GlistenLogic"]),
    ]
)
EOF
echo "Made $variant package in $out with ${#sources[@]} sources and ${#testfiles[@]} test files."
