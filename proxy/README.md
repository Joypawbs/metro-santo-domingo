# Proxy de Gemini para la app de iOS

La app de iOS ya no lleva la clave de Gemini (antes iba en el `Info.plist` y cualquiera podía sacarla del `.ipa`). Ahora llama a este proxy, un **Cloudflare Worker** que guarda la clave como secreto y la usa solo del lado del servidor.

La web no lo necesita: ya llama a Gemini a través de `server.ts`.

## Por qué Cloudflare Workers

- **Gratis sin tarjeta:** 100 000 peticiones al día en el plan gratis. Firebase Functions pide el plan Blaze (con facturación) para llamar a una API externa.
- **Límite por minuto incluido:** el binding de Rate Limiting de Workers no necesita base de datos.
- **Sin servidor que mantener:** se despliega con un comando y queda en `https://metro-sd-gemini-proxy.<tu-subdominio>.workers.dev`.

## Qué hace

| | |
|---|---|
| `GET /health` | `{ ok, gemini }`: dice si el secreto está puesto (nunca la clave) |
| `POST /v1/generate` | `{ task, model?, prompt, system?, grounding?, latLng? }` → `{ text, links, model }` o, para `tts`, `{ audioBase64, mimeType, model }` |

- **No es un Gemini abierto.** Solo acepta tres tareas (`chat`, `summary`, `tts`), modelos de una lista fija por tarea, grounding por nombre (`search` → Google Search, `maps` → Google Maps con `latLng`) y textos con tope de largo. Rechaza cualquier campo desconocido, así que nadie puede mandar `tools` ni `contents` propios.
- **Límites por minuto:** 40 por IP y 20 por instalación (cabecera `X-Client-Id`, un UUID aleatorio que guarda la app). Al pasarse responde `429 {"error":"rate_limited"}` y la app contesta con el motor local diciendo por qué. Se cambian en `wrangler.toml`.
- **Errores estables:** `quota`, `upstream_rejected`, `upstream_busy`, `not_configured`, `empty`, `bad_request`. El cuerpo de error de Google nunca se reenvía.
- **Grounding:** devuelve las fuentes de Google Search y Google Maps (`links`), igual que antes.

La instrucción de sistema y el contexto de la ruta los sigue armando la app (con el motor local y `red.json`), así que los cambios de tarifas o datos no tocan el proxy.

## Desplegar (lo hace el dueño de la cuenta)

Necesitas una cuenta gratis de Cloudflare, Node 20+ y la clave de Gemini (https://aistudio.google.com/apikey).

```bash
cd proxy
./deploy.sh
```

El script corre las pruebas, abre el navegador para `wrangler login` si hace falta, despliega, pide la clave **una sola vez** (`wrangler secret put GEMINI_API_KEY`, no se muestra ni se guarda en disco), revisa `/health` e imprime la URL.

Después, en GitHub:

1. Guarda la URL como **variable** del repositorio (no es secreta): `gh variable set METRO_PROXY_URL --body "https://metro-sd-gemini-proxy.<tu-subdominio>.workers.dev"`, o en *Settings → Secrets and variables → Actions → Variables*.
2. Borra el secreto viejo `GEMINI_API_KEY` del repositorio: ya ningún workflow lo usa.
3. **Rota la clave de Gemini:** la anterior iba dentro de cada `.ipa` publicada, así que hay que darla por filtrada. Crea una nueva en AI Studio, ponla con `ROTATE_KEY=1 ./deploy.sh` y borra la vieja.

Con la variable puesta, el workflow `iOS Swift` compila la app apuntando al proxy, y `Publicar versión` no publica si el proxy no responde.

## Desarrollo

```bash
npm ci
npm test            # pruebas con node:test, sin red
npm run typecheck
echo 'GEMINI_API_KEY=tu-clave' > .dev.vars && npm run dev   # http://localhost:8787
```

`.dev.vars` está en `.gitignore`. El workflow `Proxy de Gemini (pruebas)` corre tipos, pruebas y un `wrangler deploy --dry-run` en cada PR que toque `proxy/`.

**Aviso:** un Worker corre en el centro de datos de Cloudflare más cercano a quien llama. Si alguien llama desde un país donde la API de Gemini no está disponible, Google puede rechazar la llamada, y la app responde con el motor local. República Dominicana está entre los países admitidos.
