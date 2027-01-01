<p align="center">
  <img src="ios/MetroSD/Assets.xcassets/AppLogo.imageset/app-logo.png" alt="" width="88" height="88">
</p>

<h1 align="center">Movilízate RD</h1>

<p align="center">
  Metro, Teleférico y autobuses de Santo Domingo para iPhone y Android<br>
  <strong>iOS 16+</strong> · <strong>Android 8+ en pruebas</strong> · <a href="LICENSE">MIT</a>
</p>

<p align="center">
  <a href="https://github.com/Joypawbs/metro-santo-domingo/releases/latest"><strong>Descargar para iPhone</strong></a> ·
  <a href="https://github.com/Joypawbs/metro-santo-domingo/releases/tag/android-v1.4.0-preview.1"><strong>Probar en Android</strong></a> ·
  <a href="docs/privacidad.md">Privacidad</a> ·
  <a href="CONTRIBUTING.md">Contribuir</a> ·
  <a href="docs/english.md" lang="en">English</a>
</p>

Elige dos estaciones y consulta el recorrido, los transbordos y la tarifa aunque no tengas internet. Puedes combinar el Metro y el Teleférico con corredores del SIT y de la OMSA, o buscar una ruta sin escalones.

**Proyecto independiente.** Movilízate RD no está afiliada a OPRET, FITRAM ni al Gobierno dominicano.

## Novedades de la versión 1.4.0

En **Ruta** puedes comparar el tiempo y la tarifa antes de iniciar el viaje. En **Mapa**, los botones de ubicación y pasaje flotan sobre el panel de servicio. En **Asistente** puedes elegir una pregunta frecuente o escribir la tuya.

<p align="center">
  <a href="docs/img/ruta-ios.png"><img src="docs/img/ruta-ios.png" width="30%" alt="Planificador con un trayecto de Los Alcarrizos a Amín Abel Hasbún"></a>
  <a href="docs/img/mapa-ios.png"><img src="docs/img/mapa-ios.png" width="30%" alt="Mapa en modo oscuro con líneas de transporte y panel de servicio"></a>
  <a href="docs/img/asistente-ios.png"><img src="docs/img/asistente-ios.png" width="30%" alt="Preguntas frecuentes sobre rutas, horarios y tarifas en el asistente"></a>
</p>

Las cinco pestañas tienen más espacio entre controles. En iOS 26 y posteriores, la navegación y los controles flotantes usan Liquid Glass. La app sigue disponible desde iOS 16.

Consulta las [notas de la versión 1.4.0](docs/notas-de-version/v1.4.0.md) y los [resultados de las pruebas en GitHub Actions](https://github.com/Joypawbs/metro-santo-domingo/actions/runs/53064125993).

## Prueba una ruta

En **Ruta**, elige **Mamá Tingó** como origen y **Concepción Bona** como destino. Deja desactivada la opción de autobús.

![Ejemplo del planificador. Mamá Tingó por la L1, cambio interno en Juan Pablo Duarte y llegada a Concepción Bona por la L2. Tiempo estimado de 51 minutos y tarifa de RD$20.](docs/img/ruta-metro.svg)

En Juan Pablo Duarte puedes cambiar de línea sin salir de los torniquetes. El [motor de referencia](tools/referencia/utils/transitEngine.test.ts) calcula **51 minutos y RD$20** para el trayecto completo. El tiempo es una estimación y el cambio interno es gratuito.

## Instalación

### Android 8 o posterior · Vista previa

Descarga el [APK de Android 1.4.0](https://github.com/Joypawbs/metro-santo-domingo/releases/download/android-v1.4.0-preview.1/Movilizate-RD-Android-1.4.0-preview.1.apk) y ábrelo en tu teléfono. Esta versión de prueba lleva firma de desarrollo. Incluye mapa, planificación sin conexión, billetera local, estaciones y asistente local. El desenfoque dinámico está disponible desde Android 12.

Consulta las [notas y limitaciones de Android](docs/notas-de-version/android-v1.4.0-preview.1.md) y la [guía de compilación](android/README.md).

### iPhone con iOS 16 o posterior

1. Abre la [última versión publicada](https://github.com/Joypawbs/metro-santo-domingo/releases/latest) y despliega **Assets**.
2. Descarga el archivo que termina en `-ios-sin-firmar.ipa`.
3. Firma e instala el archivo con AltStore o Sideloadly. Si el instalador cambia el grupo compartido de la app, los widgets podrían pedirte que abras Movilízate RD.

¿Prefieres compilarla? Sigue la [guía de desarrollo](CONTRIBUTING.md) para usar Xcode o GitHub Actions.

## Durante el viaje en iPhone

| Para… | Abre… |
| --- | --- |
| Encontrar la estación más cercana y ver el trazado de cada línea | **Mapa** |
| Comparar trayectos, guardar favoritos y consultar los transbordos | **Ruta** |
| Consultar tarifas, anotar tu saldo y seguir la ventana de 90 minutos del SIT | **Billetera**. El pago NFC es una simulación. |
| Consultar accesos, conexiones y puntos de referencia | **Estaciones** |
| Preguntar cómo llegar a un lugar | **Asistente**. Funciona en local y ofrece Gemini como opción. |

También puedes consultar rutas con **Siri**, ver el último tren en un **widget** y seguir la ventana SIT desde la pantalla bloqueada con **Live Activity** en iOS 16.1 o posterior.

## Datos y colaboración

Ambas versiones incluyen una copia de la red. Cuando hay conexión, la app de iPhone comprueba si existen actualizaciones de [horarios y avisos](ios/MetroSD/Resources/servicio.json) y de la [red de transporte](ios/MetroSD/Resources/red.json). En **Ajustes → Transparencia de datos** de iOS puedes revisar las fuentes y qué datos quedan por verificar.

- [Corregir una parada, tarifa u horario](https://github.com/Joypawbs/metro-santo-domingo/issues/new?template=datos.yml) · [Reportar un fallo](https://github.com/Joypawbs/metro-santo-domingo/issues/new?template=fallo.yml)
- [Preparar el entorno y ejecutar pruebas](CONTRIBUTING.md) · [Arquitectura de iOS](docs/swift-nativo.md) · [Proxy opcional de Gemini](proxy/README.md)
- [Notas de versión](docs/notas-de-version/) · [Auditoría de rutas y tarifas de la versión 1.3.1](docs/auditoria-v1.3.1.md)

## Créditos

[Joypawbs](https://github.com/Joypawbs) desarrolla y mantiene Movilízate RD. [Codex de OpenAI](https://openai.com/codex/) colaboró en la [documentación y las guías de contribución](https://github.com/Joypawbs/metro-santo-domingo/commit/88e90a8c94022c72e93521b67df87ebf74492c8d), la elaboración del diagrama de ruta y la ejecución de las pruebas del motor de referencia y del proxy.

## Licencia

El código fuente del proyecto se distribuye bajo la [licencia MIT](LICENSE).

Los datos de [OpenStreetMap](https://www.openstreetmap.org/copyright) (© colaboradores de OpenStreetMap), incluidos los que se usan para los trazados y las coordenadas de las estaciones, se rigen por la [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/). Las marcas, los logotipos y otros recursos de terceros conservan sus propias condiciones de uso.
