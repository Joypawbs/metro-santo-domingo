#!/bin/bash
# El mismo simulador, datos y hora para comparar cambios de diseño.
set -euo pipefail
appearance=$1
bundle=com.joypawbs.metrosd
out="capturas/$appearance"
mkdir -p "$out"
xcrun simctl ui "$UDID" appearance "$appearance"
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryLevel 100 || true
shot() {
  local name=$1
  shift
  xcrun simctl launch --terminate-running-process "$UDID" "$bundle" \
    -reiniciar -sinRed -hora 2026-12-14T08:15:00-04:00 -idioma es "$@"
  # Las teselas de MapKit se cargan de forma asíncrona en el simulador.
  if [[ "$name" == mapa ]]; then sleep 40; else sleep 4; fi
  xcrun simctl io "$UDID" screenshot "$out/$name.png"
}
if [[ "${2:-}" == mapa ]]; then
  shot mapa -tab mapa
  exit 0
fi
shot ruta -tab ruta
shot billetera -tab billetera -tarjetaPrueba
shot estaciones -tab estaciones
shot asistente -tab asistente
shot mapa -tab mapa
if [[ "$appearance" == dark ]]; then
  shot ruta_grande -tab ruta -claro
  shot pasaje -tab billetera -tarjetaPrueba -abrir nfc
fi
