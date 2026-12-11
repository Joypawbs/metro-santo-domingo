# Metro y Teleférico SD — Sistema Integrado SIT

Plataforma de movilidad urbana para el **Metro y Teleférico de Santo Domingo** (OPRET / FITRAM).
Planifica rutas, consulta tarifas oficiales y estaciones, y pregúntale a un asistente de IA en español dominicano.

> Proyecto independiente. No es una app oficial de OPRET ni de FITRAM.

## Funciones

- **Planificador de rutas** entre estaciones de Metro y Teleférico, con transbordos.
- **Tarifas oficiales**: RD$20 / RD$35 y corredor SIT de 90 minutos con transbordo gratuito.
- **Mapa dual**: Google Maps + OpenStreetMap.
- **Directorio de estaciones** con información de accesibilidad.
- **Billetera**: simulación de tarjeta y lectura NFC.
- **Asistente de IA** con Gemini: chat, resúmenes rápidos y voz (TTS).
- **PWA offline-first**: se instala en el teléfono y funciona sin conexión.

## Stack

| Capa | Tecnología |
|---|---|
| Frontend | React 19, Vite, Tailwind CSS 4, Motion, lucide-react |
| Mapas | `@vis.gl/react-google-maps`, OpenStreetMap |
| Backend | Express (`server.ts`) como proxy hacia Gemini (`@google/genai`) |
| Datos | Firebase / Firestore |
| PWA | `vite-plugin-pwa` (Workbox) |

## Estructura

```
src/
  components/   Pestañas y modales (rutas, tarifas, estaciones, billetera, asistente, mapa)
  data/         Datos oficiales de líneas, estaciones y tarifas
  utils/        Motor de rutas (transitEngine) y utilidades, con tests
  lib/          Configuración de Firebase
  config/       Tokens de marca
server.ts       API: /api/config, /api/ai/chat, /api/ai/quick-summary, /api/ai/tts
proxy/          Proxy de Gemini para la app de iOS (Cloudflare Worker), con la clave del lado del servidor
```

## Correr en local

Necesitas **Node.js 20+**.

```bash
npm install
cp .env.example .env.local   # y pon tus claves
npm run dev                  # http://localhost:3000
```

Variables de entorno (en `.env.example`):

- `GEMINI_API_KEY`: obligatoria; solo la usa el servidor.
- `VITE_GOOGLE_MAPS_API_KEY`: opcional; clave de Maps restringida por referrer.
- `APP_URL`: URL donde se publica la app.

## App de iOS (Swift nativo)

`ios/` tiene la versión nativa en SwiftUI, con el diseño Liquid Glass y la M del Metro como ícono. Está en la rama `swift-nativo`.

- **Versiones:** se compila con el SDK de iOS 27 y se instala desde **iOS 16** (iPhone 8 y X en adelante). En iOS 26 o más se ve con Liquid Glass; en versiones anteriores, con material translúcido. Esa compatibilidad vive en `ios/MetroSD/UI/Kit/Compat.swift`, y en iOS 16 el mapa usa `MKMapView`. El CI solo tiene simuladores de iOS 27, así que iOS 16, 17 y 18 están revisados por el compilador pero no probados en pantalla (después de iOS 18 viene iOS 26).
- **Instalar:** descarga `MetroSD-vX.Y.Z-ios-sin-firmar.ipa` de [Releases](https://github.com/Joypawbs/metro-santo-domingo/releases) e instálala con AltStore o Sideloadly. Cada etiqueta `vX.Y.Z` arma el release con `.github/workflows/release.yml`, que no publica si el proxy de Gemini no responde o si la app lleva alguna clave de Google; las notas salen de `docs/notas-de-version/`.

- **Pestañas:** Mapa (MapKit), Ruta, Billetera (con Tarifas y la ventana de 90 min), Estaciones y Asistente. El temporizador SIT queda fijo encima de la barra de pestañas mientras corre.
- **Sin conexión:** el motor de rutas y tarifas es un port exacto de `src/utils/transitEngine.ts`. El CI genera `golden.json` con el motor web (`tools/exportar-datos.ts`) y las pruebas de Swift comparan cada ruta contra él.
- **Asistente:** la app no lleva clave de Gemini. Llama al proxy de [`proxy/`](proxy/README.md) (un Cloudflare Worker con la clave como secreto, límite por minuto por IP e instalación, y Search/Maps grounding). Su URL llega de la variable `METRO_PROXY_URL` del repositorio al compilar. Sin proxy, sin red o al pasarse del límite, responde el motor local y la burbuja dice por qué.
- **Datos locales:** tarjetas, rutas guardadas, reportes y chat se guardan solo en el teléfono. La billetera empieza vacía y el pago NFC es una simulación.
- **Compilar:** no hace falta tener una Mac. El workflow `iOS Swift` usa XcodeGen (`ios/project.yml`), corre las pruebas y sube capturas de cada pantalla.

Diferencias con la web: [docs/swift-nativo.md](docs/swift-nativo.md).

## Origen

Creada en [Google AI Studio](https://ai.studio/apps/ab946084-b56c-4087-910b-9b926287050a) y migrada a este repositorio para seguir desarrollándola.
