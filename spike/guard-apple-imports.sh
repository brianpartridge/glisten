#!/usr/bin/env bash
# Spike for #101: wrap each Apple-only import in #if canImport, so the compiler reports the
# real type errors in place of one "no such module" error per file.
set -euo pipefail
for f in $(grep -rlE '^import (CoreGraphics|CryptoKit|UniformTypeIdentifiers|UserNotifications|CloudKit|OSLog|SwiftUI|UIKit)$' "$@"); do
  perl -i -pe 's/^import (CoreGraphics|CryptoKit|UniformTypeIdentifiers|UserNotifications|CloudKit|OSLog|SwiftUI|UIKit)$/#if canImport($1)\nimport $1\n#endif/' "$f"
done
# Linux Foundation does not re-export Observation.
for f in $(grep -rlE '@Observable|Observations' "$@"); do
  grep -q '^import Observation$' "$f" || perl -i -pe 's/^import Foundation$/import Foundation\nimport Observation/' "$f"
done
