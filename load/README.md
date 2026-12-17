# load/ - Pruebas de carga con k6 (Tarea 7)

Se ejecutan en **app-1** (generador de carga) contra el borde de la Tarea 6 (`api.logiandes.local:30443`): TLS, WAF y JWT como cualquier cliente. La IP de app-1, y solo esa, está exenta de la limitación de tasa (`k8s/borde/generador-carga.vars`). El secreto del cliente `integracion-farmasur` llega a k6 por la entrada estándar, nunca en el código.

| Archivo | Perfil |
|---|---|
| `humo.js` | 20 pedidos/s, 15 s: comprobación inicial (todos 201, ningún 429) |
| `moderada.js` | Carga media (`TASA_MEDIA`, 50/s), 12 min: medición para dimensionar (Paso 1) |
| `rampa.js` | 10 → 150/s en 10 min, 4 min arriba, 4 min de bajada |
| `pico.js` | 50/s, salto a 250/s (×5) durante 2 min 30 s y vuelta a 50/s |
| `sostenida.js` | 100/s (×2) durante 20 min |
| `comun.js` | Token con renovación, mezcla de pedidos de la Tarea 5, umbrales del SLO y resumen |
| `preparar-generador.sh` | Instala k6 v2.4.0 en app-1, configura la exención y ejecuta la prueba de humo |
| `ejecutar.sh` | Ejecuta un perfil, registra cada 15 s (`registrar.py`) y resume (`resumir.py`) |
| `resultados/` | `<perfil>-<etiqueta>-<fecha>.csv`, `-k6.json`, `-k6.txt`, `-eventos.txt`, `-resumen.txt` |
