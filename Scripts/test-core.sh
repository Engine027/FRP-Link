#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/ModuleCache
swiftc -target arm64-apple-macos13.0 \
    -module-cache-path .build/ModuleCache -module-name FRPLinkCoreChecks \
    Sources/FRPLink/Core/*.swift Tests/Core/CoreChecks.swift \
    -o .build/FRPLinkCoreChecks
.build/FRPLinkCoreChecks
