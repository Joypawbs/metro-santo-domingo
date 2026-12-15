# Política de Privacidad — Movilízate RD

**Última actualización:** 15 de diciembre de 2026

**Movilízate RD** es una guía independiente de movilidad urbana para el Metro y Teleférico de Santo Domingo. No es una aplicación oficial ni está afiliada a OPRET, FITRAM ni al Gobierno de la República Dominicana.

## 1. Almacenamiento local
- Tus rutas favoritas, atajos, historial de registro de pasajes, tarjetas anotadas, reportes comunitarios de afluencia/ascensores, validaciones de coordenadas, preferencias y el historial del chat se guardan **únicamente en tu dispositivo** (`UserDefaults` y App Group compartido para los widgets).
- La aplicación no crea cuentas de usuario, no recopila nombres, correos electrónicos ni números de teléfono y no realiza seguimiento publicitario entre aplicaciones.

## 2. Ubicación
- Movilízate RD solicita acceso a tu ubicación (`Cuando la app está en uso`) únicamente cuando pides buscar la estación más cercana, calcular una ruta puerta a puerta, trazar una caminata en el mapa, validar la posición de una estación o consultar al asistente en modo **Mapas SD** / preguntas como *"desde donde estoy"*.
- Las coordenadas se procesan en el teléfono para rutas locales. Si aceptas usar el asistente en la nube en modo Mapas o preguntas basadas en tu ubicación actual, esas coordenadas puntuales se envían junto con tu consulta para generar la respuesta.

## 3. Asistente con IA en la nube (opcional)
- Antes de enviar tu primera consulta a la nube, la app solicita tu **consentimiento explícito**. Puedes elegir usar el **motor local sin conexión** en cualquier momento o desactivar la nube en **Ajustes → Privacidad**.
- Cuando autorizas el modo en la nube, tus consultas viajan cifradas mediante HTTPS a un proxy propio en Cloudflare Workers con un identificador aleatorio anónimo por instalación (`X-Client-Id`) hacia la API de Google Gemini.

## 4. Dictado y voz
- El dictado por voz usa el motor de reconocimiento de voz de Apple (`SFSpeechRecognizer`) y el micrófono únicamente mientras grabas una pregunta.
- Cuando activas la lectura en voz alta de una respuesta con Gemini conectado, el texto limpio de la respuesta puede enviarse al proxy para síntesis de voz (o leerse localmente en el dispositivo).

## 5. Actualizaciones de datos oficiales
- Al iniciar o al tocar *Buscar actualizaciones ahora*, la app puede consultar `servicio.json` y `red.json` alojados en GitHub para descargar horarios, tarifas y avisos de mantenimiento oficiales publicados por OPRET y FITRAM.

## 6. Eliminación de datos
- Puedes borrar todos tus datos locales (tarjetas anotadas, historial, rutas guardadas, pines, reportes, validaciones, historial del chat y consentimiento) desde **Ajustes → Privacidad → Borrar todos mis datos**.

## 7. Contacto
- Para soporte o consultas sobre privacidad, abre un *issue* en el repositorio oficial del proyecto: <https://github.com/Joypawbs/metro-santo-domingo/issues>.

---

# Privacy Policy (English Summary)

**Movilízate RD** is an independent Santo Domingo public transit guide, not affiliated with OPRET, FITRAM, or the Dominican Government. All saved routes, ride logs, cards, reports, preferences, and chat history stay **locally on your device**. Precise location is only accessed on user request (nearest station, walking directions, GPS station validation, or optional Maps-grounded assistant queries). Before sending queries to the optional cloud assistant (Google Gemini via an anonymous Cloudflare Worker proxy), the app asks for explicit consent, which you can disable anytime in **Settings → Privacy**. You can erase all locally stored data directly in **Settings → Privacy → Erase all my data**.
