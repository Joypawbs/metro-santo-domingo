# Metro y Teleférico SD — Sistema Integrado SIT

App de iOS para el **Metro y Teleférico de Santo Domingo** (OPRET / FITRAM).
Planifica rutas, consulta tarifas oficiales y estaciones, y pregúntale a un asistente de IA en español dominicano.

> Proyecto independiente. No es una app oficial de OPRET ni de FITRAM.

El proyecto es **solo iOS** (Swift nativo, en `ios/`). La versión web (React PWA con `server.ts`) se retiró; su historial queda en git.

## Funciones

- **Planificador de rutas** entre estaciones de Metro y Teleférico, con transbordos.
- **Tarifas oficiales**: RD$20 / RD$35 y corredor SIT de 90 minutos con transbordo gratuito.
- **Mapa** con MapKit, estaciones y líneas.
- **Directorio de estaciones** con información de accesibilidad.
- **Billetera**: tus tarjetas y saldo, y pago NFC simulado.
- **Asistente de IA** con Gemini, con respaldo local sin conexión.

## Estructura

```
ios/
  MetroSD/        App en SwiftUI (Domain, Adapters, UI, Resources/red.json)
  MetroSDTests/   Pruebas, incluidas las de paridad contra golden.json
  marca/          Logos vectorizados
  project.yml     Proyecto de XcodeGen
tools/
  referencia/     Datos oficiales y motor TypeScript de referencia (la especificación del motor Swift)
  exportar-datos.ts  Genera red.json y golden.json a partir de tools/referencia/
  generar-marca.cjs  Genera el ícono y los recursos de marca desde ios/marca/
proxy/            Proxy de Gemini para la app de iOS (Cloudflare Worker), con la clave del lado del servidor
docs/             Decisiones de la app y notas de versión
```

## App de iOS (Swift nativo)

`ios/` tiene la app nativa en SwiftUI, con el diseño Liquid Glass y la M del Metro como ícono.

- **Versiones:** se compila con el SDK de iOS 27 y se instala desde **iOS 16** (iPhone 8 y X en adelante). En iOS 26 o más se ve con Liquid Glass; en versiones anteriores, con material translúcido. Esa compatibilidad vive en `ios/MetroSD/UI/Kit/Compat.swift`, y en iOS 16 el mapa usa `MKMapView`. El CI solo tiene simuladores de iOS 27, así que iOS 16, 17 y 18 están revisados por el compilador pero no probados en pantalla (después de iOS 18 viene iOS 26).
- **Instalar:** descarga `MetroSD-vX.Y.Z-ios-sin-firmar.ipa` de [Releases](https://github.com/Joypawbs/metro-santo-domingo/releases) e instálala con AltStore o Sideloadly. Cada etiqueta `vX.Y.Z` arma el release con `.github/workflows/release.yml`, que exige las pruebas de referencia y XCTest. Publica con asistente solo local si falta METRO_PROXY_URL; no publica si la variable está puesta y el proxy falla, ni si la app lleva alguna clave de Google; las notas salen de `docs/notas-de-version/`.

- **Pestañas:** Mapa (MapKit), Ruta, Billetera (con Tarifas y la ventana de 90 min), Estaciones y Asistente. El temporizador SIT queda fijo encima de la barra de pestañas mientras corre.
- **Sin conexión:** el motor de rutas y tarifas es un port exacto de `tools/referencia/utils/transitEngine.ts`. El CI genera `golden.json` con ese motor (`tools/exportar-datos.ts`) y las pruebas de Swift comparan cada ruta contra él.
- **Asistente:** la app no lleva clave de Gemini. Llama al proxy de [`proxy/`](proxy/README.md) (un Cloudflare Worker con la clave como secreto, límite por minuto por IP e instalación, y Search/Maps grounding). Su URL llega de la variable `METRO_PROXY_URL` del repositorio al compilar. Sin proxy, sin red o al pasarse del límite, responde el motor local y la burbuja dice por qué.
- **Datos locales:** tarjetas, rutas guardadas, reportes y chat se guardan solo en el teléfono. La billetera empieza vacía y el pago NFC es una simulación.
- **Compilar:** no hace falta tener una Mac. El workflow `iOS Swift` usa XcodeGen (`ios/project.yml`), corre las pruebas y sube capturas de cada pantalla.

Decisiones y cómo se portó cada función: [docs/swift-nativo.md](docs/swift-nativo.md).

## Datos de la red y casos de referencia

Los datos oficiales viven en `tools/referencia/data/officialTransitData.ts`. Para cambiarlos, edita ese archivo y regenera; no edites `red.json` a mano. Necesitas **Node.js 20+**.

```bash
npm ci
npm test        # pruebas del motor de referencia
npm run datos   # escribe ios/MetroSD/Resources/red.json y ios/MetroSDTests/golden.json
```

`red.json` va en el repositorio; `golden.json` (9576 rutas y demás casos) no, porque el CI lo regenera antes de cada prueba y de cada release.

### Recorrido de las líneas en el mapa

El mapa no une las estaciones con rectas: dibuja cada línea por las vías del Metro, los cables del Teleférico y las calles de los corredores de autobús. Ese recorrido está en `ios/MetroSD/Resources/trazados.json`, generado con `tools/trazados/generar.py` a partir de [OpenStreetMap](https://www.openstreetmap.org/copyright) (© colaboradores de OpenStreetMap, licencia ODbL). Los tramos de autobús sin ruta en OSM se calculan por calles con OSRM, que también usa datos de OSM. La app lo atribuye en Ajustes › Transparencia.

Para regenerarlo, lanza el flujo **Trazados de las líneas (OpenStreetMap)** en GitHub Actions (también corre solo al cambiar `tools/trazados/` en una rama); hace commit del archivo nuevo en la rama. Las estaciones siguen saliendo de `red.json`: si una se mueve más de 60 m respecto al trazado, la app vuelve a dibujar esa línea con rectas hasta que se regenere.

Las coordenadas de las estaciones del Metro salen del nodo de cada estación en OpenStreetMap. Para compararlas de nuevo, `python3 tools/trazados/estaciones_osm.py` imprime, para cada estación, la posición en OSM, la distancia a la de los datos y la distancia a la vía; no cambia ningún archivo.

## Origen

Creada en [Google AI Studio](https://ai.studio/apps/ab946084-b56c-4087-910b-9b926287050a) como app web, migrada a este repositorio y portada a Swift nativo.

## Licencia

El código fuente del proyecto se distribuye bajo la [licencia MIT](LICENSE).

Los datos de [OpenStreetMap](https://www.openstreetmap.org/copyright) (© colaboradores de OpenStreetMap), incluidos los que se usan para los trazados y las coordenadas de las estaciones, se rigen por la [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/). Las marcas, los logotipos y otros recursos de terceros conservan sus propias condiciones de uso.
