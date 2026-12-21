## VelaGod 2.0

**Android 8.0 o posterior** · Instala `VelaGod.apk` directamente en el móvil.

**iPhone con iOS 26 o posterior** · Usa `VelaGod.ipa`.

### Novedades
- Diseño nativo de iOS con Liquid Glass: pestañas, listas, menús y hojas del sistema, modo claro y oscuro,
  Dynamic Type, VoiceOver y respuesta háptica.
- Gráficos táctiles: toca o desliza para ver los valores de cada semana en todos los gráficos a la vez.
- La pestaña Señal usa los mismos cuatro veredictos que ¿Compro?.
- Fuente alternativa si Yahoo falla: DXY calculado con los cambios del BCE y precio de Bitcoin de Coinbase.
- Aviso en pantalla cuando la puntuación está en zona de compra pero el dólar todavía aprieta.

### Correcciones
- La "peor caída" posterior a una señal ya nunca sale positiva (antes salía +0,7 %, +0,4 % y +7,9 % en
  las compras de 2015, diciembre de 2023 y septiembre de 2024).
- Las rentabilidades a 26 y 52 semanas se calculan por fecha, aunque falte alguna semana en los datos.
- La separación mínima entre señales es de 26 semanas, como dice la documentación (antes eran 27).
  Con los datos actuales no cambia ninguna señal.
- Avisos: no se repiten, no se pierden por el plazo de 3 días y tienen un margen de 3 puntos para salir de zona.
- Los datos se guardan donde iOS no los borra y se validan antes de aceptarlos.
- La semana en curso se marca como provisional.
- Mensajes de error en español.

### Pendiente de comprobar en un iPhone
- Que FRED (liquidez de la Fed) responde desde el móvil.
- Avisos y actualización en segundo plano.
