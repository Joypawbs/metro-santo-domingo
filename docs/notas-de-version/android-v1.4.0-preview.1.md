Esta primera vista previa de Movilízate RD para **Android 8 o posterior** incluye Mapa, Ruta, Billetera, Estaciones y Asistente. Descarga el archivo `Movilizate-RD-Android-1.4.0-preview.1.apk` de la sección **Assets** y ábrelo en tu teléfono.

### Qué puedes probar

- Desplaza y amplía el mapa. Los controles mantienen el desenfoque dinámico en Android 12 o posterior. En Ajustes puedes reducir la transparencia.
- Planifica viajes sin conexión entre 115 estaciones y consulta el tiempo estimado, los transbordos y la tarifa.
- Anota el saldo y los pasajes en tu teléfono. La billetera es un registro local sin pagos reales.

### Límites de la vista previa

El APK lleva firma de desarrollo y se instala como `com.joypawbs.metrosd.preview`. Las calles se descargan de OpenStreetMap. Los horarios se incluyen en la app y no se actualizan en línea. La copia `2026.12.29-1` es anterior a los avisos especiales de la OMSA de Año Nuevo y Reyes. Consulta los [avisos actualizados](https://github.com/Joypawbs/metro-santo-domingo/blob/main/ios/MetroSD/Resources/servicio.json) antes de viajar.

El asistente funciona en local. La guía automática por GPS, Gemini, los widgets y las notificaciones de viaje quedan pendientes para Android.

### Pruebas

Se verificaron 9.576 casos de rutas y tres pruebas unitarias. En un Pixel 7 Pro con Android 17, la mediana de dibujo durante el arrastre fue de 12 ms en la vista general y de 11 y 10 ms en las dos ampliaciones. Se observaron pausas ocasionales de unos 34 ms en la vista más ampliada.

**SHA-256 del APK**

```
0b92140c79b95b872a757e37d1fb95645eae28c5869afb0863d39b14e868883f
```
