#!/bin/zsh
# Runs FloaTimerTests without Xcode, using the XCTest shim in Tools/XCTestShim.
# With Xcode installed, prefer:  xcodebuild -project FloaTimer.xcodeproj -scheme FloaTimer test
set -euo pipefail
cd "$(dirname "$0")"

# Build outside iCloud Drive (see build.sh for why).
OUT="/tmp/FloaTimer-build/tests"
rm -rf "$OUT"
mkdir -p "$OUT"

# 1. XCTest shim as a module named XCTest.
swiftc -swift-version 6 -target arm64-apple-macos13.0 \
  -emit-module -emit-library -module-name XCTest \
  -emit-module-path "$OUT/XCTest.swiftmodule" -o "$OUT/libXCTest.dylib" \
  Tools/XCTestShim/XCTest.swift

# 2. Core sources as a testable module named FloaTimer (matches @testable import FloaTimer).
swiftc -swift-version 6 -target arm64-apple-macos13.0 -enable-testing \
  -emit-module -emit-library -module-name FloaTimer \
  -emit-module-path "$OUT/FloaTimer.swiftmodule" -o "$OUT/libFloaTimer.dylib" \
  FloaTimer/Core/*.swift

# 3. Generate the test registry by scanning for `final class X: XCTestCase` / `func testY()`.
REGISTRY="$OUT/Registry.swift"
{
  echo "import XCTest"
  echo "@MainActor func registerAllTests() {"
  for f in FloaTimerTests/*.swift; do
    suite=$(grep -oE 'class +[A-Za-z0-9_]+ *: *XCTestCase' "$f" | head -1 | sed -E 's/class +([A-Za-z0-9_]+).*/\1/')
    [ -z "$suite" ] && continue
    grep -oE 'func +test[A-Za-z0-9_]* *\(' "$f" | sed -E 's/func +(test[A-Za-z0-9_]*).*/\1/' | while read -r name; do
      echo "    XCTShimRunner.register(\"$suite\", \"$name\") { let t = $suite(); t.setUp(); try t.$name(); t.tearDown() }"
    done
  done
  echo "}"
} > "$REGISTRY"

# 4. Tests + runner.
swiftc -swift-version 6 -target arm64-apple-macos13.0 \
  -I "$OUT" -L "$OUT" -lXCTest -lFloaTimer \
  -Xlinker -rpath -Xlinker "$OUT" \
  -suppress-warnings \
  FloaTimerTests/*.swift "$REGISTRY" Tools/XCTestShim/main.swift \
  -o "$OUT/FloaTimerTests"

"$OUT/FloaTimerTests"
