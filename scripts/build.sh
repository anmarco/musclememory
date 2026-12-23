#!/bin/zsh
# Compila o projeto direto com clang/swiftc (sem SwiftPM).
#
#   scripts/build.sh            compila tudo (debug) em build/
#   scripts/build.sh release    compila otimizado
#   scripts/build.sh test       compila e roda os testes
#
# MM_ARCH escolhe a arquitetura (padrão arm64). Build para Mac Intel:
#   MM_ARCH=x86_64 scripts/build.sh release
#
# Saídas: build/mtspike, build/run-tests, build/MuscleMemory.app
set -euo pipefail

ROOT="${0:A:h:h}"
cd "$ROOT"

MODE="${1:-debug}"
ARCH="${MM_ARCH:-arm64}"
OUT="$ROOT/build"
OBJ="$OUT/obj"
MOD="$OUT/modules"
mkdir -p "$OBJ" "$MOD"

OPT=(-Onone -g)
[[ "$MODE" == "release" ]] && OPT=(-O)

SWIFTC=(swiftc -target "$ARCH-apple-macos14.0" -swift-version 5 "${OPT[@]}" -I Sources/CMultitouch/include -I "$MOD" -L "$OUT")

# Alguns Command Line Tools deixam um module.modulemap antigo ao lado do
# bridging.modulemap, e aí até `import Foundation` falha ("redefinition of
# module 'SwiftBridging'"). Se for o caso, escondemos o arquivo antigo com um
# overlay de VFS em vez de mexer no sistema.
STALE=/Library/Developer/CommandLineTools/usr/include/swift/module.modulemap
if [[ -f "$STALE" && -f "${STALE:h}/bridging.modulemap" ]]; then
  cat > "$OUT/vfs-overlay.yaml" <<EOF
{ "version": 0, "case-sensitive": "false", "roots": [ { "name": "${STALE:h}", "type": "directory",
  "contents": [ { "name": "module.modulemap", "type": "file",
  "external-contents": "$ROOT/scripts/toolchain-fix/empty.modulemap" } ] } ] }
EOF
  SWIFTC+=(-vfsoverlay "$OUT/vfs-overlay.yaml" -Xcc -ivfsoverlay -Xcc "$OUT/vfs-overlay.yaml")
fi

echo "→ CMultitouch"
clang -c -O2 -arch "$ARCH" -mmacosx-version-min=14.0 -I Sources/CMultitouch/include \
  Sources/CMultitouch/CMultitouch.c -o "$OBJ/CMultitouch.o"

lib() { # lib <Modulo>
  echo "→ $1"
  "${SWIFTC[@]}" -parse-as-library -emit-library -static -module-name "$1" \
    -emit-module -emit-module-path "$MOD/$1.swiftmodule" \
    Sources/"$1"/*.swift -o "$OUT/lib$1.a"
}

lib TouchEngine
lib SystemSettings
lib MiddlePaste
lib ClockCalendar

echo "→ run-tests"
"${SWIFTC[@]}" -lTouchEngine -lMiddlePaste -lClockCalendar "$OBJ/CMultitouch.o" Tests/*.swift -o "$OUT/run-tests"

if [[ "$MODE" == "test" ]]; then
  "$OUT/run-tests"
  python3 scripts/check-strings.py
  exit $?
fi

echo "→ mtspike"
"${SWIFTC[@]}" -lTouchEngine "$OBJ/CMultitouch.o" Sources/mtspike/*.swift -o "$OUT/mtspike"

echo "→ MuscleMemory.app"
APP="$OUT/MuscleMemory.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
"${SWIFTC[@]}" -parse-as-library -lTouchEngine -lSystemSettings -lMiddlePaste -lClockCalendar "$OBJ/CMultitouch.o" \
  Sources/MuscleMemory/*.swift -o "$APP/Contents/MacOS/MuscleMemory"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# O CI de release injeta a versão da tag (MM_VERSION) e o número do build (MM_BUILD).
if [[ -n "${MM_VERSION:-}" ]]; then
  plutil -replace CFBundleShortVersionString -string "$MM_VERSION" "$APP/Contents/Info.plist"
fi
if [[ -n "${MM_BUILD:-}" ]]; then
  plutil -replace CFBundleVersion -string "$MM_BUILD" "$APP/Contents/Info.plist"
fi
cp -R Resources/*.lproj "$APP/Contents/Resources/"

# Assina com um certificado local estável (scripts/make-signing-cert.sh) para o
# macOS não esquecer a permissão de Acessibilidade a cada build. Sem ele, usa
# assinatura ad-hoc (vai pedir a permissão de novo depois de cada build).
# Aceita também o certificado do nome antigo do projeto (BetterTouchPad).
# MM_SIGN_IDENTITY força uma identidade (o CI de release usa a dele).
IDENTITY="${MM_SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]]; then
  for name in "MuscleMemory Local Signing" "BetterTouchPad Local Signing"; do
    if security find-identity -p codesigning | grep -q "$name"; then IDENTITY="$name"; break; fi
  done
fi
if [[ -n "$IDENTITY" ]]; then
  codesign --force --deep --options runtime --sign "$IDENTITY" "$APP"
else
  echo "  (certificado 'MuscleMemory Local Signing' não encontrado: assinando ad-hoc)"
  codesign --force --deep --sign - "$APP"
fi

echo "pronto: $APP"
