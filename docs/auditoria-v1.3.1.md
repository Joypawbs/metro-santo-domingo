# Auditoría de Metro SD 1.3.1

Base de comparación en main · 44444c3353fcf2e7ad9f4ed936a3091e30bbe411

## Tarifas y conexiones (1, 5, 6 y 8)

[SIT Dominicana](https://sitdominicana.com/inicia-la-tarifa-integrada-de-rd35-00-en-el-metro-teleferico-y-corredores-de-autobuses-del-sistema-integrado-de-transporte/) admite dos transbordos en 90 minutos. [Diario Libre](https://www.diariolibre.com/actualidad/ciudad/2026/07/13/tarifa-integrada-transporte-de-rd35-inicia-su-funcionamiento/3598115) explica el cobro de RD$20 en Metro después del autobús y de RD$15 en el autobús después del Metro. Se usa la tarifa sencilla del modo inicial para OMSA estándar y Metro. Un origen idéntico al destino deja el importe y el tiempo en cero, sin activar el temporizador.

El grafo distingue los cambios internos gratuitos, los torniquetes integrados y las conexiones de autobús. Las dos últimas categorías indican posibles validaciones. Eliminar un cambio interno del recuento no elimina el tramo del itinerario. Las alternativas de corredor en una parada no demuestran que se hayan abordado varios autobuses.

Al evaluar los 115 × 115 pares ordenados con autobuses, 2.808 rutas superan dos cambios externos. Otras 112 podrían superar el límite al contar el abordaje intermedio del alimentador entre T2 y L2. Para esas 2.920 rutas se identifica el importe de la primera ventana como parcial. Las fuentes no especifican el cargo de la cuarta validación. El cálculo presupone la misma tarjeta y transbordos dentro del plazo. La app no observa las validaciones reales.

[Presidencia, 14 de junio de 2023](https://presidencia.gob.do/noticias/este-sabado-entra-en-operaciones-comerciales-el-teleferico-de-los-alcarrizos-con-la-tarifa) documenta el alimentador Los Alcarrizos → km 9. El comunicado llama expreso a la otra ruta, la del 27 de Febrero. Se corrigió el rótulo y se conservó la topología. La fuente histórica no confirma el regreso ni la frecuencia actual.

## Asistente y privacidad (2, 3, 4 y 7)

Se comprueba la solicitud sin escalones con Jardín Botánico y Plaza de la Bandera, y se usa BlueMall como control positivo. La consulta inversa parte de la parada de Luperón. El motor anterior devolvía Los Alcarrizos como origen en ambos sentidos. «Necesito ir de Mamá Tingó a Gregorio Urbano Gilbert» costaba RD$35 por la subcadena «sit». Ahora cuesta RD$20 y se sigue reconociendo SIT como palabra. El borrado restaura los extremos iniciales y la prueba vuelve a leerlos desde un nuevo AppState.

## Rendimiento y publicación (9 y 10)

El motor TypeScript de referencia tardó 5,23 s en evaluar 13.225 pares con autobuses en Node 24 sobre Linux, unos 0,40 ms por consulta. La segunda medición dio 4,79 s. Son muestras individuales. No justifican cambiar Dijkstra ni sus desempates. AuditTests.testRoutingCost mide por separado en simulador desde Mamá Tingó a todas las estaciones. En la ejecución 50539397779 el lote de 115 consultas tardó 0,233 s en Debug, unos 2,03 ms por consulta.

El flujo iOS ya ejecutaba XCTest en solicitudes con cambios de código y en ejecuciones manuales. La rama principal no exigía esos resultados y el flujo de etiquetas omitía las pruebas. Ahora la publicación ejecuta npm test y xcodebuild test antes de empaquetar. La opción manual solo_pruebas permite comprobar un commit sin capturas ni publicación.
