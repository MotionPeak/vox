#!/bin/bash
# Build + install Vox to ~/Applications.
# Run from the project root after changes. Or just hit ⌘R in Xcode for dev.
set -euo pipefail

cd "$(dirname "$0")"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "xcodegen not found. brew install xcodegen"
  exit 1
fi

echo "→ Regenerating project from project.yml"
xcodegen generate

echo "→ Building Release"
xcodebuild -project Vox.xcodeproj \
  -scheme Vox \
  -configuration Release \
  -derivedDataPath build/DerivedData \
  CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO \
  build | tail -3

SRC="build/DerivedData/Build/Products/Release/Vox.app"
DST="$HOME/Applications/Vox.app"

echo "→ Installing to $DST"
rm -rf "$DST"
cp -R "$SRC" "$DST"
codesign --force --deep --sign - "$DST"

echo "✓ Installed."
