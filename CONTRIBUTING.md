# Contribuir a Movilízate RD

¿Cambió un horario o encontraste un error? Puedes ayudar sin compilar la aplicación.

- **Datos del transporte.** [Indica qué cambió](https://github.com/Joypawbs/metro-santo-domingo/issues/new?template=datos.yml), en qué línea, desde cuándo y dónde se publicó. Si es una observación personal, identifícala como tal.
- **Fallo de la app.** [Describe cómo reproducirlo](https://github.com/Joypawbs/metro-santo-domingo/issues/new?template=fallo.yml) con estaciones públicas de ejemplo. Evita publicar tu dirección, la ubicación exacta, números de tarjeta o claves.
- **Propuesta.** Revisa las [incidencias abiertas](https://github.com/Joypawbs/metro-santo-domingo/issues) y explica qué tarea quieres facilitarle al pasajero.

## Dónde hacer cada cambio

| Si cambia… | Empieza por… | Cómo verificarlo |
| --- | --- | --- |
| Una estación, conexión o regla del motor | [Datos de la red](tools/referencia/data/officialTransitData.ts) y [motor de referencia](tools/referencia/utils/) | Regenera los datos y compara con el [motor Swift](ios/MetroSD/Domain/TransitEngine.swift). |
| Un horario, intervalo, aviso o tarifa publicada | [servicio.json](ios/MetroSD/Resources/servicio.json) | Revisa las fuentes, el período de vigencia y las [pruebas de servicio](ios/MetroSDTests/ServiceDataTests.swift). |
| Una pantalla o texto | [Interfaz](ios/MetroSD/UI/) y [traducciones](ios/MetroSD/en.lproj/) | Prueba el flujo en español e inglés y con texto grande. |
| Un widget o la ventana SIT | [Extensión](ios/MetroSDWidgets/) y [código compartido](ios/Shared/) | Comprueba el estado activo y el vencido. |
| El asistente en la nube | [Proxy](proxy/README.md) y [adaptador de iOS](ios/MetroSD/Adapters/Gemini.swift) | Prueba el proxy localmente y verifica la respuesta sin conexión. |

## Ejecutar las pruebas sin Mac

Usa Node.js 22 actualizado, como en GitHub Actions. Estos comandos se ejecutan desde la raíz del repositorio.

```bash
npm ci
npm run lint
npm test
npm run datos
git diff -- ios/MetroSD/Resources/red.json
```

El exportador escribe [red.json](ios/MetroSD/Resources/red.json) y genera `ios/MetroSDTests/golden.json` para XCTest. Incluye en tu cambio el primer archivo si cambiaste la red. El segundo se regenera en CI y queda fuera de Git. No edites a mano los archivos generados.

Para comprobar un caso concreto, busca el trayecto de Mamá Tingó a Concepción Bona en [las pruebas del motor](tools/referencia/utils/transitEngine.test.ts). Ese caso comprueba que un transbordo interno no activa la ventana de 90 minutos. Si corriges el cálculo, añade un caso que reproduzca el fallo.

Para probar el proxy, empieza también en la raíz.

```bash
cd proxy
npm ci
npm run typecheck
npm test
```

Las pruebas locales no necesitan una clave de Gemini. Consulta la [guía del proxy](proxy/README.md) para el despliegue.

## Compilar y probar iOS

**Con GitHub Actions.** En [iOS Swift](https://github.com/Joypawbs/metro-santo-domingo/actions/workflows/ios-swift.yml), usa **Run workflow** si tienes acceso. Marca `solo_pruebas` para omitir las capturas y el empaquetado. Una ejecución completa genera el artefacto `capturas-swift`. El flujo también se activa en pull requests que modifican la app, las herramientas o los archivos de dependencias de la raíz.

Para revisar la interfaz sin empaquetar la IPA, elige `revision_visual=capturas` o `capturas_y_pruebas` si también necesitas XCTest. Los artefactos `interfaz-clara` e `interfaz-oscura` contienen capturas del simulador con datos de ejemplo. Puedes indicar un commit en `comparar_con` para obtener el estado anterior o activar `solo_mapa` para revisar únicamente esa pestaña.

**Con macOS.** Después de `npm run datos`, usa Xcode 27 y XcodeGen. Sigue el mismo ajuste del ícono por capas que usa [el flujo de compilación](.github/workflows/ios-swift.yml).

```bash
cd ios
xcodegen generate
perl -0pi -e 's/(isa = PBXFileReference;)[^}]*?(path = AppIcon\.icon;)/$1 lastKnownFileType = folder.iconcomposer.icon; $2/g' MetroSD.xcodeproj/project.pbxproj
open MetroSD.xcodeproj
```

Elige el esquema **MetroSD**, selecciona un simulador de iPhone y ejecuta **Product → Test**. La app admite iOS 16. El destino de pruebas requiere iOS 17 o posterior y el flujo usa simuladores de iOS 27. En versiones anteriores conviene comprobar la interfaz también en un dispositivo real.

La app funciona en modo local sin `METRO_PROXY_URL`. Si configuras el asistente en la nube, usa la URL HTTPS del Worker. La clave pertenece al servidor.

## Publicar correcciones de datos

La app consulta los datos de `main` sin esperar una nueva versión de iOS. Revisa los cambios antes de integrarlos.

- En `servicio.json`, aumenta `version`, conserva las fuentes y usa en `verifiedAt` la fecha de verificación de los datos. Identifica las estimaciones. La app puede aplicar una actualización válida en cuanto la recibe.
- Para una red verificada más reciente, actualiza `lastVerifiedDate` en el archivo TypeScript de origen y regenera `red.json`. [ServiceSync](ios/MetroSD/Adapters/ServiceSync.swift) aplica la red nueva al siguiente arranque para no cambiar el recorrido durante un viaje.
- Para actualizar los trazados, ejecuta [Trazados de las líneas](https://github.com/Joypawbs/metro-santo-domingo/actions/workflows/trazados.yml) en tu rama. Si el recorrido cambia, el flujo guarda el resultado en esa rama. Revisa el diff y ejecuta **iOS Swift** después. `python3 tools/trazados/estaciones_osm.py` permite comparar las coordenadas sin modificar los archivos. Mantén la [atribución de OpenStreetMap](README.md#licencia).

## Abrir un pull request

Trabaja en una rama o en un fork. Explica el problema, cómo probar el cambio y qué pruebas ejecutaste. Para cambios visuales, incluye una captura sin datos personales. Para correcciones de la red, incluye la fuente y un trayecto con el que se pueda comprobar el resultado.

El [flujo de publicación](.github/workflows/release.yml) se activa al subir una etiqueta `vX.Y.Z`. Usa las [notas de versión](docs/notas-de-version/) y ejecuta las pruebas de referencia y XCTest antes de empaquetar la IPA. No hace falta crear una etiqueta para contribuir.
