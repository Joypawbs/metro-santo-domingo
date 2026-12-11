#!/usr/bin/env bash
# Empaqueta MetroSD.app (compilada para iphoneos con CODE_SIGNING_ALLOWED=NO) en una IPA para
# AltStore o Sideloadly. Lo usan el release y el CI de cada PR, así la IPA se prueba antes de publicar.
#
# Uso (desde ios/, después de xcodegen generate):  scripts/empaquetar-ipa.sh <MetroSD.app> <salida.ipa>
#
# Comprueba que la extensión de widgets (Live Activity incluida) va dentro y firma ad hoc ("-") la
# extensión y la app con sus entitlements. No es una firma de Apple (la IPA sigue sin firmar para
# instalar); solo deja escrito el App Group para que AltStore o Sideloadly lo pidan al volver a firmar.
set -euo pipefail

APP="${1:?Falta la ruta a MetroSD.app}"
OUT="${2:?Falta la ruta de la IPA}"
IOS="$(cd "$(dirname "$0")/.." && pwd)"
EXT="$APP/PlugIns/MetroSDWidgets.appex"
GROUP="group.com.joypawbs.metrosd"
plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$2" 2>/dev/null || true; }
fail() { echo "::error::$1"; exit 1; }

[ -d "$APP" ] || fail "No existe $APP"
[ -d "$EXT" ] || fail "La app no lleva la extensión de widgets (PlugIns/MetroSDWidgets.appex)"
[ "$(plist NSExtension:NSExtensionPointIdentifier "$EXT/Info.plist")" = "com.apple.widgetkit-extension" ] \
  || fail "MetroSDWidgets.appex no es una extensión de WidgetKit"
[ "$(plist NSSupportsLiveActivities "$APP/Info.plist")" = "true" ] || fail "Falta NSSupportsLiveActivities en la app"

APP_ID=$(plist CFBundleIdentifier "$APP/Info.plist")
EXT_ID=$(plist CFBundleIdentifier "$EXT/Info.plist")
[[ "$EXT_ID" == "$APP_ID".* ]] || fail "El identificador de la extensión ($EXT_ID) debe empezar con $APP_ID."
for KEY in CFBundleShortVersionString CFBundleVersion; do
  [ "$(plist $KEY "$APP/Info.plist")" = "$(plist $KEY "$EXT/Info.plist")" ] \
    || fail "$KEY de la extensión no coincide con la app"
done

# Primero lo de adentro (extensión y frameworks), después la app
if [ -d "$APP/Frameworks" ]; then
  find "$APP/Frameworks" -maxdepth 1 \( -name "*.framework" -o -name "*.dylib" \) -exec codesign --force --sign - --timestamp=none {} \;
fi
codesign --force --sign - --timestamp=none --entitlements "$IOS/MetroSDWidgets/MetroSDWidgets.entitlements" "$EXT"
codesign --force --sign - --timestamp=none --entitlements "$IOS/MetroSD/MetroSD.entitlements" "$APP"
for B in "$EXT" "$APP"; do
  codesign -d --entitlements - "$B" 2>/dev/null | grep -q "$GROUP" || fail "$(basename "$B") quedó sin el App Group $GROUP"
done

mkdir -p "$(dirname "$OUT")"
OUT_ABS="$(cd "$(dirname "$OUT")" && pwd)/$(basename "$OUT")"
WORK=$(mktemp -d)
mkdir -p "$WORK/Payload"
cp -R "$APP" "$WORK/Payload/"
rm -f "$OUT_ABS"
(cd "$WORK" && zip -qry "$OUT_ABS" Payload)
rm -rf "$WORK"

unzip -l "$OUT_ABS" | grep -q "Payload/MetroSD.app/PlugIns/MetroSDWidgets.appex/MetroSDWidgets$" \
  || fail "La IPA no lleva el binario de la extensión de widgets"
echo "IPA: $OUT_ABS ($(du -h "$OUT_ABS" | cut -f1)) · app $APP_ID $(plist CFBundleShortVersionString "$APP/Info.plist") · widgets $EXT_ID · iOS mínimo $(plist MinimumOSVersion "$APP/Info.plist")"
