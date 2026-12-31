<p align="center">
  <img src="ios/MetroSD/Assets.xcassets/AppLogo.imageset/app-logo.png" alt="" width="88" height="88">
</p>

<h1 align="center">Movilízate RD</h1>

<p align="center">
  Metro, Teleférico y autobuses de Santo Domingo para iPhone<br>
  <strong>iOS 16+</strong> · SwiftUI · MapKit · <a href="LICENSE">MIT</a>
</p>

<p align="center">
  <a href="https://github.com/Joypawbs/metro-santo-domingo/releases/latest"><strong>Descargar la app</strong></a> ·
  <a href="docs/privacidad.md">Privacidad</a> ·
  <a href="CONTRIBUTING.md">Contribuir</a> ·
  <a href="docs/english.md" lang="en">English</a>
</p>

Elige dos estaciones y consulta el recorrido, los transbordos y la tarifa aunque no tengas internet. Puedes combinar el Metro y el Teleférico con corredores del SIT y de la OMSA, o buscar una ruta sin escalones.

**Proyecto independiente.** Movilízate RD no está afiliada a OPRET, FITRAM ni al Gobierno dominicano.

## Prueba una ruta

En **Ruta**, elige **Mamá Tingó** como origen y **Concepción Bona** como destino. Deja desactivada la opción de autobús.

![Ejemplo del planificador. Mamá Tingó por la L1, cambio interno en Juan Pablo Duarte y llegada a Concepción Bona por la L2. Tiempo estimado de 51 minutos y tarifa de RD$20.](docs/img/ruta-metro.svg)

En Juan Pablo Duarte puedes cambiar de línea sin salir de los torniquetes. El [motor de referencia](tools/referencia/utils/transitEngine.test.ts) calcula **51 minutos y RD$20** para el trayecto completo. El tiempo es una estimación y el cambio interno es gratuito.

## Instalación

1. Abre la [última versión publicada](https://github.com/Joypawbs/metro-santo-domingo/releases/latest) y despliega **Assets**.
2. Descarga el archivo que termina en `-ios-sin-firmar.ipa`.
3. Firma e instala el archivo con AltStore o Sideloadly. Si el instalador cambia el grupo compartido de la app, los widgets podrían pedirte que abras Movilízate RD.

¿Prefieres compilarla? Sigue la [guía de desarrollo](CONTRIBUTING.md) para usar Xcode o GitHub Actions.

## Durante el viaje

| Para… | Abre… |
| --- | --- |
| Encontrar la estación más cercana y ver el trazado de cada línea | **Mapa** |
| Comparar trayectos, guardar favoritos y consultar los transbordos | **Ruta** |
| Consultar tarifas, anotar tu saldo y seguir la ventana de 90 minutos del SIT | **Billetera**. El pago NFC es una simulación. |
| Consultar accesos, conexiones y puntos de referencia | **Estaciones** |
| Preguntar cómo llegar a un lugar | **Asistente**. Funciona en local y ofrece Gemini como opción. |

También puedes consultar rutas con **Siri**, ver el último tren en un **widget** y seguir la ventana SIT desde la pantalla bloqueada con **Live Activity** en iOS 16.1 o posterior.

## Datos y colaboración

La app incluye una copia de la red. Cuando hay conexión, comprueba si existen actualizaciones de [horarios y avisos](ios/MetroSD/Resources/servicio.json) y de la [red de transporte](ios/MetroSD/Resources/red.json). En **Ajustes → Transparencia de datos** puedes revisar las fuentes y qué datos quedan por verificar.

- [Corregir una parada, tarifa u horario](https://github.com/Joypawbs/metro-santo-domingo/issues/new?template=datos.yml) · [Reportar un fallo](https://github.com/Joypawbs/metro-santo-domingo/issues/new?template=fallo.yml)
- [Preparar el entorno y ejecutar pruebas](CONTRIBUTING.md) · [Arquitectura de iOS](docs/swift-nativo.md) · [Proxy opcional de Gemini](proxy/README.md)
- [Notas de versión](docs/notas-de-version/) · [Auditoría de rutas y tarifas de la versión 1.3.1](docs/auditoria-v1.3.1.md)

## Créditos

[Joypawbs](https://github.com/Joypawbs) desarrolla y mantiene Movilízate RD. [Codex de OpenAI](https://openai.com/codex/) colaboró en la [documentación y las guías de contribución](https://github.com/Joypawbs/metro-santo-domingo/commit/88e90a8c94022c72e93521b67df87ebf74492c8d), la elaboración del diagrama de ruta y la ejecución de las pruebas del motor de referencia y del proxy.

## Licencia

El código fuente del proyecto se distribuye bajo la [licencia MIT](LICENSE).

Los datos de [OpenStreetMap](https://www.openstreetmap.org/copyright) (© colaboradores de OpenStreetMap), incluidos los que se usan para los trazados y las coordenadas de las estaciones, se rigen por la [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/). Las marcas, los logotipos y otros recursos de terceros conservan sus propias condiciones de uso.
