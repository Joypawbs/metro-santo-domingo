#!/usr/bin/env bash
# Despliega el proxy de Gemini en tu cuenta de Cloudflare (plan gratis) y deja la clave como secreto.
#   ./deploy.sh                 primera vez o actualización
#   ROTATE_KEY=1 ./deploy.sh    además cambia la clave de Gemini
set -euo pipefail
cd "$(dirname "$0")"

npm ci --no-audit --no-fund
npm run typecheck
npm test

npx wrangler whoami >/dev/null 2>&1 || npx wrangler login

OUT=$(npx wrangler deploy 2>&1 | tee /dev/stderr)
URL=$(printf '%s\n' "$OUT" | grep -oE 'https://[A-Za-z0-9.-]+\.workers\.dev' | head -1 || true)

if [ "${ROTATE_KEY:-0}" = "1" ] || ! npx wrangler secret list 2>/dev/null | grep -q GEMINI_API_KEY; then
  echo
  echo "Pega la clave de Gemini (de https://aistudio.google.com/apikey) y pulsa Enter. No se muestra."
  npx wrangler secret put GEMINI_API_KEY
fi

if [ -n "$URL" ]; then
  echo
  echo "Revisión: $URL/health"
  curl -s --max-time 20 "$URL/health"; echo
  echo
  echo "Listo. Guarda la URL como variable del repositorio (no es secreta):"
  echo "  gh variable set METRO_PROXY_URL --body \"$URL\""
else
  echo "No encontré la URL *.workers.dev en la salida; búscala en el panel de Cloudflare (Workers & Pages)."
fi
