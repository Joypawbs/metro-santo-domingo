# Movilízate RD en Swift

[Inicio](../README.md) · [Compilación y pruebas](../CONTRIBUTING.md) · [Privacidad](privacidad.md)

**Movilízate RD** es el nombre de la app en el iPhone. **MetroSD** identifica el esquema de Xcode, los destinos de prueba y los archivos IPA.

La interfaz usa SwiftUI con [adaptaciones por versión de iOS](../ios/MetroSD/UI/Kit/Compat.swift). En iOS 26 y posteriores usa Liquid Glass. El [proyecto de XcodeGen](../ios/project.yml) define la app, los widgets y las pruebas.

El proyecto [comenzó como aplicación web en Google AI Studio](https://ai.studio/apps/ab946084-b56c-4087-910b-9b926287050a). La web y su servidor se retiraron. El [motor TypeScript](../tools/referencia/) sigue siendo la referencia para el cálculo de rutas. El [exportador](../tools/exportar-datos.ts) genera los datos de red y los casos que compara [GoldenTests](../ios/MetroSDTests/GoldenTests.swift) con el motor Swift.

## Decisiones

| Tema | Decisión |
|---|---|
| Mapa | **MapKit**: sin API key, y sus controles ya traen Liquid Glass. Se elimina el modo dual Google Maps / OpenStreetMap. |
| Asistente | **Gemini a través del proxy** de `proxy/` (Cloudflare Worker), que guarda la clave; la app solo lleva la URL (`METRO_PROXY_URL`). La app prepara la consulta y puede responder en local si el proxy no está disponible. |
| Logo | Logos del Metro (la M, sin la palabra METRO) y del Teleférico (la góndola), que dio el dueño del proyecto, vectorizados en `ios/marca/`. La app dice en Ajustes que **no es oficial** y no está afiliada a OPRET ni a FITRAM. |
| Datos inventados | No se inventan. La billetera empieza **vacía**: tú agregas tus tarjetas con el saldo que conoces. El pago NFC se marca como **simulación**, porque una app sin firmar no puede leer tarjetas reales. |
| Nube | Se elimina Firebase (inicio de sesión con Google y Firestore). Las rutas guardadas, los reportes y el historial se guardan solo en el teléfono. |
| Identificador | `com.joypawbs.metrosd`, que no se presenta como del gobierno. |
| Datos actualizables | `ios/MetroSD/Resources/servicio.json` (horarios, intervalos por franja, tarifas, estaciones con pago bancario, avisos) con versión y fuentes. La app lee la copia de `main` por el raw de GitHub y solo la usa si es más nueva y válida; si no, la última copia buena o la empaquetada. `red.json` se actualiza igual y se aplica en el siguiente arranque. Cada dato dice si es oficial, de la EMT en prensa o estimado; nada es posición en vivo. Ver la [guía para publicar datos](../CONTRIBUTING.md#publicar-correcciones-de-datos). |

## Trazado de las líneas

El mapa usa MapKit en SwiftUI desde iOS 17 y `MKMapView` en iOS 16. El [generador](../tools/trazados/generar.py) obtiene vías, cables y calles de [OpenStreetMap](https://www.openstreetmap.org/copyright) (© colaboradores de OpenStreetMap, ODbL). Para los tramos de autobús sin una ruta en OSM, calcula un recorrido por calles con OSRM.

Las paradas proceden de [red.json](../ios/MetroSD/Resources/red.json) y la geometría de [trazados.json](../ios/MetroSD/Resources/trazados.json). Si una estación se aleja más de 60 m de su trazado, [la app](../ios/MetroSD/Domain/Trazados.swift) usa segmentos rectos en esa línea hasta que se regenere la geometría.

## Paridad con la web

Esta tabla documenta la migración original. Para comprobar el comportamiento actual, consulta el [código de iOS](../ios/MetroSD/) y la [política de privacidad](privacidad.md).

| Función web | En Swift | Estado |
|---|---|---|
| Mapa a pantalla completa con estaciones y líneas | `Map` de MapKit con polilíneas por línea y marcadores con los logos | Hecho |
| Buscador de estaciones con autocompletado | `.searchable` en la pestaña Estaciones; buscador flotante en el mapa | Hecho |
| Filtro por línea (L1, L2, L2C, T1, T2) | Chips de vidrio | Hecho |
| Conmutador Google Maps / OSM | — | Eliminado (MapKit) |
| GPS: estación más cercana | `CLLocationManager` + `findNearestStation` | Hecho |
| Ficha de estación (hoja inferior) | `.sheet` con detents | Hecho |
| ¿Cómo está la fila? + reporte comunitario | Estimación por hora y reporte guardado en el teléfono | Hecho |
| Reportar ascensor | Igual, guardado en el teléfono | Hecho |
| Puntos de referencia y corredores | `getStationUrbanContext` portado | Hecho |
| Avisar llegada por WhatsApp | `ShareLink` y enlace `wa.me` | Hecho |
| Ruta a pie hasta la estación | `MKDirections` (a pie) dibujada en el mapa | Hecho |
| Accesibilidad (Ley 5-13) y conexiones SIT | Secciones de la ficha | Hecho |
| Validar estación (GPS) | Compara tu ubicación con la coordenada oficial; se guarda en el teléfono | Hecho |
| Planificador de rutas (Dijkstra) | Port exacto, comprobado contra `golden.json` | Hecho |
| Rutas rápidas predefinidas | Iguales | Hecho |
| Destinos frecuentes (Casa, Trabajo, Universidad) | Iguales, editables | Hecho |
| Ruta sin escalones y Corredor SIT/OMSA | Interruptores | Hecho |
| Comparativa con y sin corredor | Igual | Hecho |
| Línea de tiempo con transbordos gratuitos | Igual | Hecho |
| Guardar y borrar rutas favoritas | Guardadas en el teléfono | Hecho |
| Explicar ruta con IA | Abre el asistente con la ruta | Hecho |
| Temporizador SIT de 90 minutos | Accesorio de la barra de pestañas (Liquid Glass) y avisos locales a los 15 y 5 minutos | Hecho |
| Aclaración oficial de tarifa con audio | Igual | Hecho |
| Calculadora de presupuesto mensual | Igual | Hecho |
| Medios de pago y exenciones | Igual | Hecho |
| Avisos oficiales con resumen IA | `gemini-3.1-flash-lite` | Hecho |
| Billetera: tarjetas, saldo, recarga, vincular tarjeta | Sin tarjetas inventadas: empieza vacía | Cambiado |
| Pago NFC | Simulación claramente marcada | Cambiado |
| Monitor de último tren (hora AST) | Igual | Hecho |
| Historial de actividad | Igual | Hecho |
| Asistente: modos Rápido, Search, Maps y General | Iguales, por REST | Hecho |
| Respaldo sin conexión (motor local) | `resolveOfflineAssistantQuery` portado | Hecho |
| Enlaces de fuentes (grounding) | Chips | Hecho |
| Lectura en voz (Gemini TTS) | Gemini TTS, y `AVSpeechSynthesizer` si falla | Hecho |
| Voz Live (WebSocket `gemini-3.8-live`) | Dictado (`SFSpeechRecognizer`) y lectura en voz | Cambiado |
| Dossier técnico para OPRET (claves, CI, Android) | **Transparencia de datos**: fuentes, fecha de verificación y lista de `TODO_VERIFICAR` | Cambiado |
| Validación de las 5 estaciones destacadas | Dentro de Transparencia | Hecho |
| Ajustes: idioma, tema, tamaño de letra | Iguales (tamaño de letra = Dynamic Type) | Hecho |
| Aviso de privacidad (Ley 172-13) | Igual, adaptado: los datos no salen del teléfono salvo las consultas a Gemini | Hecho |
| Sincronizar con la nube (Firebase) | — | Eliminado |
| Instalar PWA y barra de estado Android simulada | — | Eliminado (app nativa) |

## Siri y Atajos

App Intents en `ios/MetroSD/Siri/`, sin conexión y sin abrir la app: cuánto queda de la Ventana SIT,
cómo llegar a una estación o lugar conocido (la UASD, Megacentro, Ágora Mall…) con el planificador local,
hasta qué hora hay servicio desde tu estación y cuánto cuesta un viaje. Si no dices desde dónde sales, se usa
la estación más cercana (solo si ya diste permiso de ubicación) o el origen del planificador. Las frases en
español están en `MetroShortcuts.swift` y su traducción al inglés en `en.lproj/AppShortcuts.strings`, una por
una con la misma clave. Las respuestas (`SiriAnswers.swift`) se escriben para la voz: sin markdown, sin "RD$"
ni códigos de línea.

## Widgets y Live Activity

La extensión `ios/MetroSDWidgets` (WidgetKit) comparte con la app el código de `ios/Shared/` y lee lo que la app
deja en el App Group `group.com.joypawbs.metrosd`. No carga `red.json`: la app le pasa la ruta, la tarifa y la
estación ya calculadas.

| Pieza | Qué muestra | Tamaños |
|---|---|---|
| Ruta favorita | Primera ruta guardada (o la del planificador) con su tarifa oficial y tiempo estimado | Pequeño, mediano, bloqueo rectangular y en línea |
| Ventana SIT | Cuenta regresiva de 90 min, transbordos gratuitos usados y avisos de 15 y 5 min | Pequeño, bloqueo circular, rectangular y en línea |
| Último tren | Hora de cierre desde tu estación (Ajustes → Widgets; por defecto, el origen de la ruta favorita), hora de Santo Domingo | Pequeño, bloqueo circular, rectangular y en línea |
| Live Activity + Dynamic Island | La ventana SIT en la pantalla bloqueada y la isla (iOS 16.1 o más) | Bloqueo, compacta, mínima y expandida |

- La Live Activity la inician y la terminan `AppState.startWindow` y `resetWindow`; al abrir la app se pone al día
  (`LiveWindow.reconcile`). No hay servidor de push: el reloj corre solo y la etapa (15 / 5 min) cambia mientras la
  app está viva; si no se vuelve a abrir, al final se muestra vencida (`staleDate`). Los avisos locales de 15 y 5 min
  siguen como antes.
- El horario de servicio está en `Shared/BuiltInHours.swift`; `Commuter.serviceStatus` lo usa, así que las pruebas de
  paridad con la web también cubren el widget de último tren.
- IPA sin firmar: `ios/scripts/empaquetar-ipa.sh` comprueba que la extensión va dentro y firma ad hoc la app y la
  extensión con el App Group, para que AltStore o Sideloadly lo pidan al volver a firmar. Si el instalador cambia el
  nombre del App Group, los widgets piden abrir la app; la Live Activity no depende del App Group.
- Capturas del CI: `-galeria inicio | bloqueo | isla` dibuja las vistas de la extensión con los datos de la app
  (solo en Debug), y `isla_dinamica.png` es la Dynamic Island real del simulador.
