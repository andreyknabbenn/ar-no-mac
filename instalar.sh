#!/bin/bash
# ./instalar.sh         compila, instala em ~/Applications e abre
# ./instalar.sh pacote  gera dist/Ar-no-Mac.zip, para Macs Intel e Apple Silicon
set -euo pipefail
cd "$(dirname "$0")"

montar() { # caminho do app, executáveis...
  local app="$1"; shift
  mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
  cp icone/AppIcon.icns "$app/Contents/Resources/"
  lipo -create "$@" -output "$app/Contents/MacOS/ArGree"
  cat > "$app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Ar no Mac</string>
<key>CFBundleIdentifier</key><string>com.andreyknabbenn.argree</string>
<key>CFBundleExecutable</key><string>ArGree</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.2</string>
<key>CFBundleVersion</key><string>3</string>
<key>CFBundleDevelopmentRegion</key><string>pt-BR</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSLocalNetworkUsageDescription</key><string>Para encontrar e controlar o ar-condicionado na sua rede.</string>
</dict></plist>
P
  codesign --force --sign - "$app"
}

if [ "${1:-}" = pacote ]; then
  for a in arm64 x86_64; do swift build -c release --arch $a --scratch-path ".build/$a" & p+=($!); done
  for i in "${p[@]}"; do wait "$i"; done
  montar "dist/Ar no Mac.app" .build/{arm64,x86_64}/release/ArGree
  ditto -c -k --keepParent "dist/Ar no Mac.app" dist/Ar-no-Mac.zip
  echo "Pronto: dist/Ar-no-Mac.zip"
else
  swift build -c release
  pkill -x ArGree 2>/dev/null && sleep 1 || true
  montar "$HOME/Applications/Ar no Mac.app" .build/release/ArGree
  open "$HOME/Applications/Ar no Mac.app"
  echo "Pronto: o ícone do ar está na barra de menus."
fi
