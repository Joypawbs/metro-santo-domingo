# Movilízate RD para Android

La [primera vista previa para Android](https://github.com/Joypawbs/metro-santo-domingo/releases/tag/android-v1.4.0-preview.1) se distribuye por separado de iOS. Consulta las [notas de la versión](../docs/notas-de-version/android-v1.4.0-preview.1.md) antes de instalarla.

## Probar la aplicación

La vista previa se instala como `com.joypawbs.metrosd.preview` en Android 8 o posterior. La variante `preview` usa la configuración de producción con firma local de desarrollo y depuración desactivada. Para usar el depurador, compila `debug` con la misma firma. Ambas variantes comparten paquete y datos. La carpeta `android` se puede abrir en Android Studio. Para compilar se usaron JDK 25, SDK 37.1 y Gradle 9.9.0. Instala las dependencias de Node desde la raíz del repositorio para que Gradle pueda preparar las rutas.

```sh
npm ci
npm run datos
cd android
./gradlew :app:testDebugUnitTest :app:assemblePreview
node check-routes.mjs
adb install -r app/build/outputs/apk/preview/app-preview.apk
```

En PowerShell usa `.\gradlew.bat`. La validación lee los casos de `ios/MetroSDTests/golden.json` y compara la tarifa, los minutos, el temporizador, las paradas, las líneas y los transbordos integrados. El catálogo contiene 115 estaciones y 52.900 combinaciones de origen, destino y opciones. Al modificar los datos de referencia hay que volver a generar la app.

## Fluidez y transparencia

En Android 12 o posterior, los controles del mapa comparten una capa desenfocada que se actualiza durante el arrastre. El mapa visible y el texto conservan su resolución. Con «Reducir transparencia» se omite el desenfoque.

El mapa guarda el trazado completo cuando cabe en cuatro millones de píxeles. A mayor escala conserva solo las zonas de la red que se han visitado, en bloques de 384 píxeles con un límite de 20 MiB. La caché se renueva al cambiar el zoom, el filtro o la ruta. Las calles siguen a cargo de osmdroid. Los controles reutilizan sus superficies y el cálculo de horarios se actualiza al cambiar de minuto.

Para revisar el mapa, mide por separado la vista general y dos ampliaciones sucesivas. Deja estabilizar cada escala antes de arrastrar y confirma que el doble toque haya ampliado el mapa. Comprueba la continuidad de las líneas, toca una estación y cambia el filtro. Registra los intervalos de presentación de la superficie de la app por separado de los fotogramas tardíos que comunica Android.

Para medir la fluidez, usa `preview` con el vidrio activo y deja que carguen las calles. Ejecuta `adb shell dumpsys gfxinfo com.joypawbs.metrosd.preview reset` antes de cada serie y `adb shell dumpsys gfxinfo com.joypawbs.metrosd.preview framestats` al terminar. Repite por separado ocho arrastres del mapa, ocho desplazamientos en Estaciones y quince cambios de pestaña. Compara los fotogramas fuera de plazo y el percentil 95 en el mismo teléfono, sin grabar la pantalla durante las pruebas.

El planificador conserva los favoritos y las preferencias de accesibilidad y autobús. La billetera permite anotar saldos, recargas y pasajes. El asistente reconoce consultas locales en español y puede usar el dictado del sistema. La ubicación se solicita al pulsar «Desde aquí» o el control de proximidad. El mapa usa los trazados incluidos en el proyecto y obtiene las calles de OpenStreetMap. La línea de un itinerario seleccionado es esquemática.

## Alcance de la revisión

Esta versión cubre las cinco pantallas principales. Quedan para una siguiente entrega la sincronización remota del servicio, Gemini, la guía automática por GPS, los widgets, las notificaciones de viaje, la localización al inglés y la validación en dispositivos de distintas gamas. El temporizador SIT se consulta dentro de la app. Los registros de la billetera son locales y no realizan operaciones bancarias.

## Orden de implementación

1. **Proyecto y datos.** Abrir `android/` en Android Studio. Empaquetar la red, los horarios y los trazados que consume iOS. Generar las rutas desde el motor TypeScript, incluidas las cuatro combinaciones de accesibilidad y autobús. Comparar las paradas, importes y tiempos con los casos de referencia antes de aceptar cambios.
2. **Sistema visual.** Conservar márgenes de 20 dp, separación entre grupos de 24 dp, títulos grandes y tarjetas de 24 dp. Reservar el vidrio para controles, buscador y barra de pestañas. Probar el reflejo del borde, el movimiento del indicador y el fondo al desplazar una lista. Aumentar la opacidad cuando no haya desenfoque.
3. **Pantallas.** Verificar las cinco pestañas de izquierda a derecha. Conservar las acciones de origen, destino, inversión, opciones, consulta de tarifa, favoritos, consulta de estación, saldo local y preguntas frecuentes. El servicio se calcula según la hora de Santo Domingo.
4. **Validación.** Compilar el APK de depuración y probar en el emulador. Revisar temas claro y oscuro, teclado y botón Atrás, textos largos, tamaños del sistema, ubicación denegada y apertura sin conexión. Recoger capturas con datos de prueba.
5. **Antes de publicar Android.** Revisar en un dispositivo físico de gama media, medir la fluidez durante desplazamientos, validar con TalkBack, decidir identificador y firma de distribución, y revisar privacidad y licencias del mapa.

## Pruebas manuales

| Pantalla | Comprobación |
| --- | --- |
| Mapa | Los controles no ocultan la atribución. Buscar UASD, cambiar de filtro y volver a todas las líneas. |
| Ruta | De Mamá Tingó a Concepción Bona sin autobús se esperan RD$20 y 51 min. Invertir, guardar y recuperar el trayecto. |
| Billetera | Anotar una tarjeta y una recarga, registrar un pasaje y comprobar el saldo tras cerrar y abrir. No usar datos bancarios reales. |
| Estaciones | Buscar O27 y una estación sin tildes. Abrir la ficha y elegir destino. |
| Asistente | Probar una sugerencia, escribir una consulta y comprobar que el teclado no cubre la respuesta. |

## Diferencias de plataforma

El material de Apple, SF Symbols y MapKit se sustituyen por componentes, iconos y cartografía aptos para Android. La referencia es la composición de la interfaz y el comportamiento al interactuar. Las fuentes, las barras del sistema y la cartografía pueden variar.

- [Materiales de Apple](https://developer.apple.com/design/human-interface-guidelines/materials)
- [Dibujo en Compose](https://developer.android.com/develop/ui/compose/graphics/draw/modifiers)
- [Áreas del sistema y teclado](https://developer.android.com/develop/ui/compose/system/insets)
- [Desenfoque de fondo con Haze](https://chrisbanes.github.io/haze/latest/blur/usage/)
- [Uso de los mapas de OpenStreetMap](https://operations.osmfoundation.org/policies/tiles/)
