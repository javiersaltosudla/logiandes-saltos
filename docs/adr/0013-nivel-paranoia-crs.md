# ADR-0013: OWASP CRS en bloqueo con nivel de paranoia 1 y exclusiones acotadas

Estado: Aceptado
Fecha: 2026-12-19

## Contexto
El borde de LogiAndes es el único punto expuesto a Internet. Debe bloquear inyección SQL, XSS y otros ataques web sin rechazar pedidos legítimos. Los clientes escriben direcciones y observaciones en texto libre (apóstrofes, punto y coma, guiones, numerales y hasta etiquetas HTML copiadas de su tienda en línea), que el CRS puede confundir con ataques. El equipo de TI es pequeño y no puede revisar alertas a diario.

## Alternativas consideradas
1. **Nivel de paranoia 1 (PL1), modo de bloqueo** - (+) Cubre las familias de ataque más comunes con muy pocos falsos positivos. (-) Deja pasar variantes más rebuscadas que solo detectan PL2 a PL4.
2. **Nivel de paranoia 2 (PL2), modo de bloqueo** - (+) Detecta más ataques. (-) Activa reglas más genéricas, con más falsos positivos sobre texto libre; el registro en modo de detección de PL2 (`k8s/evidencias/01-waf-deteccion-1.txt`) muestra cuáles se habrían activado con tráfico legítimo. Cada exclusión adicional amplía la superficie que no se inspecciona.
3. **Solo detección (DetectionOnly)** - (+) Cero falsos positivos para el cliente. (-) No protege: el ataque llega al servicio.

## Decisión
- El CRS 4.25 LTS funciona **en modo de bloqueo** (`SecRuleEngine On`) con **nivel de paranoia de bloqueo 1** y umbral de anomalía de entrada 5.
- El **nivel de detección es 2** (`DETECTION_PARANOIA=2`): las reglas de PL2 se registran sin bloquear, para medir cuántos falsos positivos traería subir de nivel.
- Antes de bloquear se ejecuta tráfico legítimo en modo de detección. Cada falso positivo de PL1 se corrige con una **exclusión acotada**: una regla, un campo y una ruta (`ctl:ruleRemoveTargetById`), en `k8s/borde/REQUEST-900-EXCLUSION-RULES-BEFORE-CRS.conf`. No se desactivan reglas completas ni el WAF.
- La limitación de tasa (10 solicitudes/s por IP con ráfaga de 20, respuesta 429) se aplica antes que la validación del token.

## Consecuencias
(+) Los ataques de la Tabla 1 del enunciado (SQLi y XSS) se bloquean con 403 y quedan en el registro de auditoría con el ID de la regla.
(+) El mismo tráfico legítimo de prueba debe pasar sin ningún 403 en modo de bloqueo (se verifica en el Paso 1).
(-) Los campos excluidos no se inspeccionan para esas reglas concretas: es un riesgo residual aceptado y documentado.
(-) El registro de auditoría guarda cabeceras y mensajes de las reglas, no el cuerpo, para no conservar datos personales de destinatarios (LOPDP).
(-) Subir a PL2 queda como mejora futura, cuando exista un proceso de revisión de alertas (tablero de Grafana del Proyecto Final).

## Cumplimiento
- `k8s/borde/modo-waf.env` con `MODSEC_RULE_ENGINE=On`.
- Pruebas P1 y P2 con 403 y su ID de regla. La ejecución de `waf-ajuste.sh bloqueo` sin ninguna respuesta 403.
