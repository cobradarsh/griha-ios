#!/bin/bash
# Logic tests on the build machine (macOS): the Foundation-only core of the app.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build-tests

echo "== core"
xcrun swiftc -O -parse-as-library -module-name GrihaCore App/Core/*.swift tests/CoreTests.swift -o build-tests/coretests
build-tests/coretests

echo "== backup zip"
unzip -t build-tests/test.zip
