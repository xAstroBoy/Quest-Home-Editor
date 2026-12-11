#!/usr/bin/env bash
set -euo pipefail

target="${1:?pass linux-x64, macos-arm64, or macos-x64}"
case "$target" in
  linux-x64)
    test "$(uname -s)" = Linux && test "$(uname -m)" = x86_64
    ;;
  macos-arm64|macos-x64)
    test "$(uname -s)" = Darwin
    expected=arm64
    test "$target" = macos-x64 && expected=x86_64
    test "$(uname -m)" = "$expected"
    brew install ninja molten-vk
    ;;
  *) echo "Unsupported target: $target" >&2; exit 2 ;;
esac

mkdir -p ci-logs
if ! bash QuestHomeEditor/scripts/build_physx.sh > ci-logs/physx.log 2>&1; then
  tail -n 120 ci-logs/physx.log
  exit 1
fi
tail -n 15 ci-logs/physx.log
cmake -S QuestHomeEditor -B build -G Ninja \
  -DCMAKE_BUILD_TYPE=Release -DHSR_HAVE_PHYSX=ON -DHSR_AVX2=OFF
if ! cmake --build build --parallel > ci-logs/editor.log 2>&1; then
  tail -n 120 ci-logs/editor.log
  exit 1
fi
tail -n 15 ci-logs/editor.log
ctest --test-dir build -C Release --output-on-failure --no-tests=ignore

for binary in 'build/Quest Home Editor' build/hsl_cook; do
  grep -qa PxTriangleMesh "$binary" || { echo "PhysX missing from $binary" >&2; exit 1; }
done

mkdir -p dist pkg/fonts
if test "$target" = linux-x64; then
  cp 'build/Quest Home Editor' dist/Quest-Home-Editor-linux-x64
  cp 'build/Quest Home Editor' build/hsl_cook pkg/
  cp QuestHomeEditor/third_party/fonts/* pkg/fonts/
  tar -czf dist/Quest-Home-Editor-linux-x64.tar.gz -C pkg .

  mkdir -p AppDir/usr/bin/fonts
  cp 'build/Quest Home Editor' AppDir/usr/bin/questhomeeditor
  cp build/hsl_cook AppDir/usr/bin/hsl_cook
  cp QuestHomeEditor/third_party/fonts/* AppDir/usr/bin/fonts/
  cp QuestHomeEditor/app.png AppDir/questhomeeditor.png
  cat > AppDir/questhomeeditor.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Quest Home Editor
Exec=questhomeeditor
Icon=questhomeeditor
Categories=Graphics;
EOF
  cat > AppDir/AppRun <<'EOF'
#!/bin/sh
HERE="$(dirname "$(readlink -f "$0")")"
exec "$HERE/usr/bin/questhomeeditor" "$@"
EOF
  chmod +x AppDir/AppRun
  curl -sSfL -o appimagetool https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage
  chmod +x appimagetool
  ./appimagetool --appimage-extract-and-run AppDir dist/Quest-Home-Editor-linux-x64.AppImage
else
  arch="${target#macos-}"
  app='Quest Home Editor.app'
  mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/fonts"
  cp 'build/Quest Home Editor' build/hsl_cook "$app/Contents/MacOS/"
  cp "$(brew --prefix molten-vk)/lib/libMoltenVK.dylib" "$app/Contents/MacOS/"
  cp QuestHomeEditor/app.png "$app/Contents/Resources/"
  cp QuestHomeEditor/third_party/fonts/* "$app/Contents/Resources/fonts/"
  cat > "$app/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>Quest Home Editor</string>
  <key>CFBundleIdentifier</key><string>com.xastroboy.questhomeeditor</string>
  <key>CFBundleName</key><string>Quest Home Editor</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
EOF
  hdiutil create -volname 'Quest Home Editor' -srcfolder "$app" -ov -format UDZO "dist/Quest-Home-Editor-macos-$arch.dmg"
fi
