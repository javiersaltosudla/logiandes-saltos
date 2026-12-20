# ADR-0013: OWASP CRS en bloqueo con nivel de paranoia 1 y exclusiones acotadas

Estado: Aceptado
Fecha: 2026-12-13

## Contexto
El borde de LogiAndes es el único punto expuesto a Internet. Debe bloquear inyección SQL, XSS y otros ataques web sin rechazar pedidos legítimos. Los clientes escriben direcciones y observaciones en texto libre (apóstrofes, punto y coma, guiones, numerales y hasta etiquetas HTML copiadas de su tienda en línea), que el CRS puede confundir con ataques. El equipo de TI es pequeño y no puede revisar alertas a diario.

## Alternativas consideradas
1. **Nivel de paranoia 1 (PL1), modo de bloqueo** - (+) Cubre las familias de ataque más comunes con muy pocos falsos positivos. (-) Deja pasar variantes más rebuscadas que solo detectan PL2 a PL4.
2. **Nivel de paranoia 2 (PL2), modo de bloqueo** - (+) Detecta más ataques. (-) Agrega reglas genéricas que confunden texto libre con ataques. Medido en el Paso 1 (`k8s/evidencias/01-waf-deteccion-1.txt`): de 60 pedidos legítimos, 942200 se activó en 38 (comas y apóstrofes de `direccion`), 942440 en 20 (`--` en `observaciones`), 942131 en 10 (`demora > 30`), 932236 en 5 (`; su`) y 941320 en 5 (`<b>` copiado de una tienda en línea). En bloqueo, esas activaciones habrían rechazado pedidos reales o exigido excluir campos de negocio completos.
3. **Solo detección (DetectionOnly)** - (+) Cero falsos positivos para el cliente. (-) No protege: el ataque llega al servicio.

## Decisión
- El CRS 4.25 LTS funciona **en modo de bloqueo** (`SecRuleEngine On`) con **nivel de paranoia de bloqueo 1** y umbral de anomalía de entrada 5.
- El **nivel de detección es 2** (`DETECTION_PARANOIA=2`): las reglas de PL2 se registran sin bloquear, para medir cuántos falsos positivos traería subir de nivel.
- Antes de bloquear se ejecuta tráfico legítimo en modo de detección. Cada falso positivo de PL1 se corrige con una **exclusión acotada**: una regla, un campo y una ruta (`ctl:ruleRemoveTargetById`), en `k8s/borde/REQUEST-900-EXCLUSION-RULES-BEFORE-CRS.conf`. No se desactivan reglas completas ni el WAF.
- La limitación de tasa (10 solicitudes/s por IP con ráfaga de 20, respuesta 429) se aplica antes que la validación del token.

**Resultado del ajuste (Paso 1).** En PL1, el texto libre de los pedidos no activó ninguna regla. El único falso positivo de PL1 fue la regla 920350 sobre el Host numérico (`<IP del pod>:8080`) de las sondas del kubelet que Istio reescribe hacia `/healthz`; se excluyó solo `REQUEST_HEADERS:Host` en esa ruta (id 1001). Las cinco reglas de PL2 citadas arriba se activaron con tráfico legítimo y quedan solo en registro. Dos ataques de control (`k8s/evidencias/01-waf-control.txt`) confirmaron que el WAF inspecciona la URL (942100 en `ARGS:id`) y el cuerpo JSON (941100, 941110, 941160 y 941390 en `ARGS:json.observaciones`).

## Consecuencias
(+) Los ataques de la Tabla 1 del enunciado (SQLi y XSS) se bloquean con 403 y quedan en el registro de auditoría con el ID de la regla.
(+) El mismo tráfico legítimo de prueba debe pasar sin ningún 403 en modo de bloqueo (se verifica en el Paso 1).
(-) La exclusión de 920350 deja sin esa verificación el Host de `/healthz`, que solo atiende el servidor interno 8080 (no publicado en el NodePort). Ningún campo de negocio quedó excluido.
(-) El registro de auditoría guarda cabeceras y mensajes de las reglas, no el cuerpo, para no conservar datos personales de destinatarios (LOPDP).
(-) Subir a PL2 queda como mejora futura: exigiría exclusiones para 942200, 942440, 942131, 932236 y 941320 en `direccion` y `observaciones`, y se decidiría con el registro de PL2 sobre tráfico real y un proceso de revisión de alertas (tablero de Grafana del Proyecto Final).

## Cumplimiento
- `k8s/borde/modo-waf.env` con `MODSEC_RULE_ENGINE=On`.
- Pruebas P1 y P2 con 403 y su ID de regla. La ejecución de `waf-ajuste.sh bloqueo` sin ninguna respuesta 403.

## Actualización (Proyecto Final, 2026-12-20)
El inicio de sesión real de cliente1 en el portal (flujo de código con PKCE) recibió 403: las reglas
934110 (SSRF, PL1) y 931130 (PL2) se activan con el parámetro `redirect_uri=http://localhost:8765/callback`.
Siguiendo esta misma decisión, se agregó una exclusión acotada (id 1002) que quita solo
`ARGS:redirect_uri` de esas dos reglas y solo en `/realms/logiandes/protocol/openid-connect/(auth|token)`.
El resto del CRS sigue activo en esas rutas, y la prueba de humo sigue bloqueando la inyección SQL (403).
