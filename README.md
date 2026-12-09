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

## Origen

Creada en [Google AI Studio](https://ai.studio/apps/ab946084-b56c-4087-910b-9b926287050a) y migrada a este repositorio para seguir desarrollándola.
