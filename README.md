# VelaGod: cuándo comprar y cuándo vender Bitcoin según el dólar y la liquidez

App para **iPhone desde iOS 26** y **Android desde la versión 8.0**. Reproduce los gráficos
DXY frente a Bitcoin del hilo de @GustavoBolsa y @MengerMindOpnr, convierte el patrón en una señal de compra y añade
una señal de venta basada en la liquidez (dólar y Fed), con precios de venta recomendados.

## Pestañas

- **¿Compro?**: la respuesta al grano en cuatro veredictos (Compra, Compra poco a poco, Espera, se acerca, y Espera),
  con el porqué en tres pilares (dólar, precio de BTC y valoración), qué hacer ahora y una guía de cuándo comprar.
  Si la puntuación llega a la zona de compra mientras el dólar todavía aprieta, la app lo advierte en pantalla.
- **¿Vendo?**: veredicto de venta (Vende, Vende por tramos, Vigila, Mantén), **precio de venta recomendado**
  y plan en tres tramos del 25 % con su precio, protección por la media de 20 semanas, pilares (dólar, liquidez,
  valoración y euforia), señales de techo y desglose de la puntuación de venta.
- **Señal**: puntuación de compra de 0 a 100 con los mismos cuatro veredictos que ¿Compro?, plan de acción y lista
  de gatillos con los niveles concretos que tienen que romperse (por ejemplo, "el DXY tiene que cerrar la semana
  por debajo de 104,2").
- **Gráficos**: DXY y BTC (escala logarítmica) con las bandas del gráfico de referencia
  (rojo: el dólar sube fuerte y BTC cae; gris: el dólar sube fuerte y BTC sube),
  triángulos verdes en las señales de compra y rojos en las de venta, la liquidez neta de la Fed y las curvas de
  puntuación de compra y de venta. Periodo: todo, 10, 5 o 2 años. **Toca un gráfico** para ver los valores de esa
  semana en todos a la vez, o mantén pulsado y desliza para recorrerlos.
- **Histórico**: compras y ventas pasadas con su rentabilidad a 26 y 52 semanas, la peor caída posterior
  y, en las ventas, la caída evitada y la subida que se dejó por el camino. Las señales recientes, con menos de
  52 semanas de datos posteriores, se marcan como provisionales.

La primera vez que se abre, la app muestra una introducción, pide permiso para los avisos y hay que aceptar el
aviso legal. El menú superior (botón de los tres puntos) da acceso a Ajustes y avisos (con un aviso de prueba),
a la introducción y a Acerca de.

En iPhone, la interfaz usa solo componentes del sistema (pestañas, listas, barras de herramientas, menús y hojas), colores
semánticos, SF Symbols y tipografía del sistema, así que se adapta al modo claro y oscuro, a Dynamic Type y a
VoiceOver. El cristal líquido se usa solo en controles flotantes y de navegación, nunca sobre los gráficos.

## Modelo (velas semanales)

| Componente | Peso | Regla |
|---|---|---|
| Giro del dólar | 35 | DXY bajo su media de 13 semanas, con la media bajando, tras un rally fuerte (un 4 % o más en 26 semanas) en los últimos 9 meses. Más puntos cuanto más lejos del máximo anual. Sin rally previo puntúa como mucho 15; dólar neutral, 8; firme, 4; si el dólar sigue apretando, 0. |
| Caída de BTC desde máximos | 30 | Proporcional hasta un 70 % de caída. El máximo de partida es 1.000 $ (cierre de diciembre de 2013), porque la serie de Yahoo empieza en septiembre de 2014. |
| Valoración | 20 | Precio frente a la media de 200 semanas (1x o menos: completo; 2x o más: 0). Mientras no hay 200 semanas de historia, se usa la media de todas las disponibles. |
| Castigo reciente | 15 | Caída de BTC en 26 semanas (40 % o más: completo). |

Se necesitan 52 semanas de historia para puntuar. Cada semana solo usa datos de esa semana y anteriores.

**Señal histórica**: la semana en que la puntuación **cruza** el umbral de compra desde abajo (60 por defecto,
ajustable), con al menos 26 semanas desde la señal anterior. Si la puntuación ya estaba por encima cuando se
cumplen las 26 semanas, no se marca otra señal hasta que baje y vuelva a cruzar. La señal de venta usa la misma regla.

La última vela semanal está en curso hasta el lunes siguiente: la app lo indica y la puntuación de esa semana
puede cambiar.

## Modelo de venta

Idea: BTC sube cuando sobra liquidez y los techos llegan cuando, con BTC caro y eufórico, la liquidez se retira.

| Componente | Peso | Regla |
|---|---|---|
| Liquidez | 35 | Dólar (20): sube fuerte, 20; firme, 14; neutral, 7; bajando, 0. Liquidez neta de la Fed (15): WALCL menos WTREGEN menos RRPONTSYD de FRED; completo si cae un 5 % en 13 semanas, cero si sube un 2 %. Sin datos de FRED, el dólar puntúa sobre 35. |
| Valoración | 30 | Precio frente a la media de 200 semanas (1,5x: 0; 2,8x o más: completo). |
| Cerca de máximos | 15 | A un 5 % o menos del máximo: completo; a un 25 % o más: 0. |
| Euforia | 20 | Subida en 26 semanas (20 %: 0; 100 % o más: completo). |

**Precio de venta recomendado**: el precio de BTC al que la puntuación de venta alcanzaría el umbral (tramo 1),
el umbral + 10 (tramo 2) y el umbral + 20 (tramo 3), con el dólar y la liquidez de esta semana (búsqueda binaria,
la puntuación solo crece con el precio). Si no se alcanza ni con 8 veces el precio actual, la app lo indica: la venta
llegaría por un cambio de liquidez, no por precio. Protección adicional: cierre semanal por debajo de la media de 20 semanas.

Los tres umbrales (dólar fuerte, compra y venta) se cambian en Ajustes.

## Datos

- **Yahoo Finance** (`DX-Y.NYB` y `BTC-USD`, velas semanales pedidas con `period1` y `period2`, sin clave de API).
- **FRED** (`WALCL`, `WTREGEN` y `RRPONTSYD` en CSV, sin clave). Es opcional: si falla, se reutiliza la última
  liquidez guardada.
- **Fuente alternativa** si Yahoo falla o devuelve datos incompletos: un DXY sintético calculado con la fórmula
  oficial a partir de los cambios del BCE (Frankfurter) y el precio de Bitcoin de Coinbase. Solo se añaden las
  semanas que faltan sobre el histórico guardado. En las pruebas, el DXY sintético se desvía del de Yahoo un 0,24 %
  de media. La app avisa en pantalla cuando está usando esta fuente.

Antes de aceptar una descarga, la app comprueba que las series son completas y razonables (historia suficiente,
datos recientes y valores dentro de un rango lógico). Los datos se guardan en el almacenamiento de la app, no en la
caché que iOS puede borrar.

La app se actualiza sola:

- al abrirse y cada vez que vuelve a primer plano (si los datos tienen más de 10 minutos);
- cada 15 minutos mientras está abierta;
- al recuperar la conexión, si la última descarga falló;
- en segundo plano (Background App Refresh, como pronto cada 2 horas y cuando iOS lo permita);
- manualmente, deslizando hacia abajo o con el botón de actualizar.

Sin conexión muestra los últimos datos guardados y un aviso.

## Avisos

La app avisa cuando BTC entra en la zona de compra o de venta, cuando sube de "poco a poco" a la zona completa,
cuando se acerca a una zona, cuando el dólar confirma el giro y cuando deja de ser momento de comprar o de vender.

- Cada tipo de aviso se envía como mucho una vez cada 3 días. Si un aviso queda bloqueado por ese plazo y la
  situación sigue igual, llega cuando acaba el plazo.
- Para salir de una zona, la puntuación tiene que bajar 3 puntos por debajo del umbral, así no llegan avisos de
  entrada y salida cuando la puntuación baila alrededor del umbral.
- Al cambiar los umbrales en Ajustes no se envían avisos por el cambio.
- Al tocar un aviso se abre la pestaña correspondiente.

Para el segundo plano deben estar activadas Ajustes del iPhone, General, Actualización en segundo plano, y las
notificaciones de la app.

## Pruebas

`DXYBitcoinTests` contiene 44 pruebas (Swift Testing) con datos reales fijos guardados en
`DXYBitcoinTests/Fixtures`: motor de compra y de venta, veredictos, rentabilidades históricas, lectura de las
respuestas de Yahoo, FRED, BCE y Coinbase, la fuente alternativa y la política de avisos. Se ejecutan en el
simulador con el esquema `DXYBitcoin` (⌘U en Xcode) y en cada compilación de GitHub Actions.

`DXYBitcoinUITests` recorre todas las pantallas sin conexión y guarda capturas en modo claro y oscuro. GitHub
Actions las sube como artefactos `capturas-antes` (versión anterior al rediseño) y `capturas-despues`.

## Android 2.0

Descarga [VelaGod.apk](../../releases/download/dxybitcoin-latest/VelaGod.apk) en el teléfono, abre el archivo y confirma la instalación. El APK está firmado para instalación directa. La versión 2.0 y la compilación 2 coinciden con iPhone.

La aplicación Android usa vistas nativas, gráficos dibujados con Canvas y controles táctiles. Mantiene el modelo, los ajustes, las cinco pestañas y el aviso legal. En el menú superior puedes activar los avisos y enviar uno de prueba. Android decide cuándo ejecutar el trabajo periódico de dos horas según la red y el ahorro de batería. La app conserva los datos en su almacenamiento privado.

### Compilar Android

En Linux con JDK 21, zip, Android SDK Platform 35 y Build Tools 35.0.0, define `ANDROID_HOME`, `VELA_KEYSTORE` (ruta a un almacén con una sola clave) y `VELA_PASSWORD` (contraseña del almacén y de la clave). Ejecuta `bash android/build.sh`. El resultado es `android/build/VelaGod.apk`. Conserva la clave de firma fuera del repositorio para poder instalar actualizaciones sobre la versión anterior.

El flujo Android compila con una clave temporal de prueba, contrasta el motor con los datos fijos del proyecto iOS y recorre las pestañas en un emulador Android 15 en claro y oscuro. Solo la compilación de pruebas admite inyectar la caché mediante ADB. El flujo no publica paquetes de prueba. Para distribuir una compilación firmada, añade el APK a la Release existente sin reemplazar el IPA.

## Descargar el .ipa

Cada cambio en `main` se compila y se prueba en GitHub Actions (macOS, Xcode 27) y el .ipa sin firmar se publica
en [Releases](../../releases/tag/dxybitcoin-latest). Desde otra rama solo se publica lanzando el flujo a mano con la
opción "Publicar". Instálalo con Sideloadly o AltStore, que lo firman con tu Apple ID.

## Instalar en el iPhone desde Xcode

1. En un Mac con **Xcode 26 o posterior**, abre `DXYBitcoin.xcodeproj`.
2. Target DXYBitcoin, pestaña *Signing & Capabilities*: elige tu *Team* (sirve el Apple ID gratuito)
   y, si hace falta, cambia el *Bundle Identifier* por uno único.
3. Conecta el iPhone, selecciónalo como destino y pulsa Run (⌘R).
   La primera vez: Ajustes del iPhone, General, VPN y gestión de dispositivos, confiar en el desarrollador,
   y activar el Modo desarrollador si lo pide.

Con Apple ID gratuito la app caduca a los 7 días (basta con volver a ejecutarla desde Xcode);
con cuenta de desarrollador de pago, un año, o distribúyela por TestFlight.

## Aviso

Herramienta de análisis personal. La correlación negativa DXY/BTC es histórica y con pocos ciclos;
puede romperse. No es asesoramiento financiero.
