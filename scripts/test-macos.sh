#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
project=App/macOS/specs.xcodeproj
build_root="${SPECS_BUILD_ROOT:-$(mktemp -d "${TMPDIR:-/tmp}/specs-check.XXXXXX")}"
mkdir -p "$build_root"
echo "Build and test evidence: $build_root"
xcodebuild -version
swift test --package-path Packages/SpecsCore --force-resolved-versions
xcodebuild -project "$project" -scheme specs \
  -destination 'platform=macOS,arch=arm64' -configuration Debug \
  -onlyUsePackageVersionsFromResolvedFile \
  -derivedDataPath "$build_root/unsigned" CODE_SIGNING_ALLOWED=NO clean build
if [[ "${1:-}" != --ui ]]; then exit 0; fi
# macOS kills an entirely unsigned XCTest runner before it connects.
# Ad-hoc signing is local only; no certificate, account or team is needed.
xcodebuild -project "$project" -scheme specs \
  -destination 'platform=macOS,arch=arm64' -configuration Debug \
  -derivedDataPath "$build_root/ui" -resultBundlePath "$build_root/UI.xcresult" \
  -onlyUsePackageVersionsFromResolvedFile -collect-test-diagnostics never \
  CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=YES test
