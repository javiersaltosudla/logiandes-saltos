# Registro de decisiones de arquitectura (ADR)

Estado vigente al cierre del Proyecto Final (2026-12-20). Formato: contexto, alternativas, decisión y
consecuencias (Nygard). Una decisión no se borra: se reemplaza o se modifica con otra.

| ADR | Decisión | Estado | Tarea |
|---|---|---|---|
| [0001](0001-estilo-arquitectonico.md) | Arquitectura basada en servicios grandes | Aceptado | T1 |
| [0002](0002-estrategia-de-recuperacion.md) | Recuperación ante desastres diferenciada por servicio | Aceptado; RTO/RPO dentro de la región verificados en T3 y en el PF (experimentos, restauración y `make up`); región de recuperación pendiente | T1 |
| [0003](0003-modelo-de-despliegue.md) | AWS us-east-1 con recuperación en us-east-2; WMS on-premise | Aceptado; en el laboratorio: us-east-1 con 2 zonas. La VPN al WMS y la región de recuperación no se implementan (riesgo pendiente) | T1 |
| [0004](0004-mensajeria-asincrona.md) | Desacoplar GPS y facturación con colas | Reemplazado parcialmente por 0010 (broker); se mantienen DLQ, outbox e idempotencia | T1 |
| [0005](0005-acceso-administrativo-bastion.md) | Bastión con llaves SSH | Aceptado | T2 |
| [0006](0006-modo-de-replicacion.md) | Replicación síncrona por quórum (Patroni) | Aceptado; verificado en el PF (nuevo líder en 27,1 s, RPO 0) | T3 |
| [0007](0007-residencia-de-datos.md) | Residencia de los datos y custodia de claves | Aceptado | T4 |
| [0008](0008-almacenamiento-de-objetos-silo.md) | PGSTY Silo + KES + OpenBao | Aceptado | T4 |
| [0009](0009-coordinacion-saga.md) | SAGA del pedido orquestada | Aceptado; verificado en el PF (facturas = confirmados, compensaciones cuadradas) | T5 |
| [0010](0010-broker-de-mensajeria.md) | RabbitMQ 4.x con colas de quórum | Aceptado | T5 |
| [0011](0011-malla-de-servicios.md) | Istio con sidecar y mTLS estricto | Aceptado; hallazgo del PF sobre el `timeout` y la inyección de demoras | T6 |
| [0012](0012-validacion-jwt.md) | Validación del JWT en el proxy de la malla | Aceptado | T6 |
| [0013](0013-nivel-paranoia-crs.md) | OWASP CRS en bloqueo, paranoia 1 | Aceptado; el borde ahora tiene 3 réplicas (0016); exclusión 1002 en el PF | T6 |
| [0014](0014-estrategia-de-escalado.md) | HPA para la API y KEDA para los consumidores | Aceptado, modificado en el PF (orquestador con KEDA; borde en 0016); rampa del PF: 0 % de error y p95 663 ms (R-14, R-26) | T7 |
| [0015](0015-observabilidad-y-alertas-por-slo.md) | Métricas, registros y trazas correlacionados; alertas por consumo del presupuesto | Aceptado; verificado en el PF, con hallazgos (R-28) | PF |
| [0016](0016-borde-replicado-con-nlb.md) | Borde replicado detrás de un NLB interno | Aceptado; verificado en el PF (vaciado sin errores), hallazgo R-27 | PF |
