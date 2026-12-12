#!/bin/bash
# Build bundled React UI first, then a local, ad-hoc-signed macOS test application.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DERIVED="${MINIREGNSKAP_BUILD_DIR:-/private/tmp/mini-regnskap-oss-build}"
cd "$ROOT/WebApp"
if [ ! -d node_modules ]; then pnpm install --frozen-lockfile --ignore-scripts; fi
node node_modules/vite/bin/vite.js build
node tools/verify-translations.mjs
node tools/verify-workspace.mjs
node tools/verify-pdf.mjs
cd "$ROOT"
mkdir -p Sources/MiniRegnskapApp/WebUI
if [[ -L Sources/MiniRegnskapApp/WebUI ]]; then
  echo "WebUI must be a local build directory." >&2
  exit 1
fi
rsync -a WebApp/dist/ Sources/MiniRegnskapApp/WebUI/
cp WebApp/src/assets/LICENSE_LIBERATION Sources/MiniRegnskapApp/WebUI/
cp WebApp/src/assets/fonts/OFL.txt Sources/MiniRegnskapApp/WebUI/
python3 Tools/generate_project.py
xcodebuild -project MiniRegnskap.xcodeproj -scheme MiniRegnskap -configuration Release \
  -derivedDataPath "$DERIVED" ARCHS="${MINIREGNSKAP_ARCHS:-arm64}" ONLY_ACTIVE_ARCH=YES \
  CODE_SIGNING_ALLOWED=NO \
  CLANG_MODULE_CACHE_PATH="$DERIVED/ModuleCache" SWIFT_MODULE_CACHE_PATH="$DERIVED/ModuleCache" build
APP="$DERIVED/Build/Products/Release/Mini Regnskap.app"
codesign --force --sign - "$APP/Contents/Frameworks/MiniRegnskapCore.framework"
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
printf '\nTest app: %s\n' "$APP"
