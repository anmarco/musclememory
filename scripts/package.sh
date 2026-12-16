#!/bin/zsh
# Empacota o release: app universal (Apple Silicon + Intel), assinado, num DMG
# com atalho para Aplicativos.
#
#   MM_VERSION=0.2.0 scripts/package.sh
#
# Variáveis:
#   MM_VERSION          versão (obrigatória; vai no Info.plist e no nome do DMG)
#   MM_BUILD            número do build (opcional)
#   MM_SIGN_IDENTITY    identidade de assinatura (padrão: a do build.sh)
#   MM_NOTARY_KEY       caminho da chave .p8 da App Store Connect API
#   MM_NOTARY_KEY_ID    id da chave
#   MM_NOTARY_ISSUER    issuer id
# Com as três MM_NOTARY_* (exige certificado Developer ID), o DMG é assinado,
# notarizado e grampeado; sem elas, fica só a assinatura do app.
#
# Saídas: build/dist/MuscleMemory-$MM_VERSION.dmg e .dmg.sha256
set -euo pipefail

ROOT="${0:A:h:h}"
cd "$ROOT"

: "${MM_VERSION:?defina MM_VERSION}"
OUT="$ROOT/build"
DIST="$OUT/dist"
STAGE="$OUT/stage"
APP="$STAGE/MuscleMemory.app"
EXE=Contents/MacOS/MuscleMemory
DMG="$DIST/MuscleMemory-$MM_VERSION.dmg"
rm -rf "$DIST" "$STAGE"
mkdir -p "$DIST" "$STAGE"

echo "== arm64"
MM_ARCH=arm64 scripts/build.sh release
cp -R "$OUT/MuscleMemory.app" "$APP"

echo "== x86_64"
MM_ARCH=x86_64 scripts/build.sh release

echo "== universal"
lipo -create "$STAGE/MuscleMemory.app/$EXE" "$OUT/MuscleMemory.app/$EXE" -output "$STAGE/universal"
mv "$STAGE/universal" "$APP/$EXE"
lipo -archs "$APP/$EXE"

IDENTITY="${MM_SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]]; then
  # Mesma busca do build.sh: reaproveita a identidade que ele usou.
  IDENTITY="$(codesign -dvv "$OUT/MuscleMemory.app" 2>&1 | sed -n 's/^Authority=//p' | head -1)"
fi

NOTARIZE=0
[[ -n "${MM_NOTARY_KEY:-}" && -n "${MM_NOTARY_KEY_ID:-}" && -n "${MM_NOTARY_ISSUER:-}" ]] && NOTARIZE=1

if [[ -n "$IDENTITY" ]]; then
  echo "== assinando com '$IDENTITY'"
  TS=(--timestamp=none)
  (( NOTARIZE )) && TS=(--timestamp)
  codesign --force --options runtime "${TS[@]}" --sign "$IDENTITY" "$APP"
else
  echo "== assinando ad-hoc (sem identidade)"
  codesign --force --sign - "$APP"
fi
codesign --verify --deep --strict "$APP"
codesign -dv "$APP"
codesign -d -r- "$APP"

echo "== DMG"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "MuscleMemory" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG"

if (( NOTARIZE )); then
  echo "== notarização"
  codesign --force --timestamp --sign "$IDENTITY" "$DMG"
  xcrun notarytool submit "$DMG" --key "$MM_NOTARY_KEY" --key-id "$MM_NOTARY_KEY_ID" \
    --issuer "$MM_NOTARY_ISSUER" --wait
  xcrun stapler staple "$DMG"
  spctl -a -t open --context context:primary-signature -v "$DMG"
fi

(cd "$DIST" && shasum -a 256 "${DMG:t}" > "${DMG:t}.sha256")
echo "pronto: $DMG"
