# ADR-0002: Aplicar una estrategia de recuperación ante desastres diferenciada por servicio

Estado: Aceptado
Fecha: AAAA-MM-DD

## Contexto
La plataforma actual no tiene DR y el respaldo es nocturno en la misma región. La pérdida estimada es de US$4.000/h en el portal y la API de seguimiento y de US$1.500/h en la ingesta GPS; no se puede perder ningún comprobante electrónico. El presupuesto de DR es de US$3.000/mes como máximo, dentro de un gasto total de US$8.000/mes. Objetivos de la Tabla 2: base transaccional RTO <= 15 min y RPO <= 1 min; base de rastreo RTO <= 1 h y RPO <= 5 min; facturación RTO <= 4 h y RPO <= 5 min (negociado); objetos RTO <= 8 h y RPO <= 1 h.

## Alternativas consideradas
1. Backup y restauración para todos los servicios - (+) el costo más bajo; (-) RTO de horas: incumple los 15 min de pedidos y seguimiento.
2. Multisitio activo-activo para todo - (+) RTO y RPO cercanos a cero; (-) aproximadamente 2× el costo o más y consistencia de datos entre regiones; excede el presupuesto de DR.
3. Estrategia diferenciada por servicio - (+) cada servicio recibe la estrategia más barata que cumple su RTO/RPO; (-) más procedimientos que documentar y probar.

## Decisión
Adoptaremos la alternativa 3, con us-east-2 como región de recuperación (ver ADR-0003):

| Servicio / almacén | Estrategia | RTO / RPO |
|---|---|---|
| Pedidos y seguimiento + base transaccional | Warm standby: réplica de lectura de PostgreSQL entre regiones y 1 instancia mínima por servicio en us-east-2 | <= 15 min / <= 1 min |
| Ingesta y rastreo + base de rastreo | Pilot light: réplica de la base; cómputo definido en IaC y apagado; la app retiene eventos durante la activación | <= 1 h / <= 5 min |
| Facturación | Pilot light: comparte la réplica de la base transaccional (outbox); los comprobantes autorizados se pueden volver a consultar en el SRI | <= 4 h / <= 5 min |
| Almacén de objetos | Backup y restauración: versionado + replicación entre regiones | <= 8 h / <= 1 h |
| Analítica BI | Backup y restauración: se recrea con IaC | <= 24 h / <= 24 h |
| WMS on-premise (fuera de la plataforma) | Snapshots horarios copiados fuera de Quito y probados | <= 8 h / <= 1 h |

Todas las estrategias se apoyan en respaldos con historia (restauración a un punto en el tiempo), porque la replicación también copia los borrados y la corrupción.

## Consecuencias
(+) Cumple los RTO/RPO de cada servicio con un costo de referencia cercano a US$2.778/mes (Cárdenas, 2026a, diapositiva 26), dentro del límite de US$3.000; debe validarse con AWS Pricing Calculator.
(+) La infraestructura de DR se recrea con el mismo código OpenTofu que producción.
(-) La conmutación de pedidos y la promoción de réplicas son manuales al inicio, por lo que el RTO depende de un runbook ensayado.
(-) El retorno a la región primaria (failback) requiere resincronizar los datos generados durante el desastre.

## Cumplimiento
- Alarma si el retraso de la réplica entre regiones supera 60 s (base transaccional) o 300 s (base de rastreo).
- Simulacro trimestral de restauración y uno semestral de conmutación a us-east-2. Se miden el RTO y el RPO reales y se registran en el repositorio.
