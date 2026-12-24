#!/bin/sh
# Xcode Cloud runs this once it has cloned the repository, before it opens the project.
# Verbinal.xcodeproj is generated from project.yml: git keeps only its shared schemes and
# Package.resolved, which Xcode Cloud reads and does not make itself.
set -eu
cd "${CI_PRIMARY_REPOSITORY_PATH:-$(dirname "$0")/..}"

command -v xcodegen >/dev/null || brew install xcodegen
xcodegen generate

# Xcode 26 and later get Metal's compiler apart; the Cube Viewer's shaders need it.
xcrun metal --version >/dev/null 2>&1 || xcodebuild -downloadComponent MetalToolchain
