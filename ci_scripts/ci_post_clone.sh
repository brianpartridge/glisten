#!/bin/sh
# Xcode Cloud runs this script after it clones the repository.
# https://developer.apple.com/documentation/xcode/writing-custom-build-scripts

set -eu

# The package uses Swift macros (sqlite-data, swift-dependencies).
# Xcode Cloud cannot show the "Trust & Enable" prompt, so trust them here.
defaults write com.apple.dt.Xcode IDESkipMacroFingerprintValidation -bool YES
defaults write com.apple.dt.Xcode IDESkipPackagePluginFingerprintValidatation -bool YES
