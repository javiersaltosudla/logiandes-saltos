# ADR-0001: Adoptar una arquitectura basada en servicios de grano grueso

Estado: Aceptado
Fecha: AAAA-MM-DD

## Contexto
LogiAndes atiende ~40 000 envíos diarios en Ecuador, Perú y Colombia, con picos de 3× en Cyber Monday y Navidad. Conviven tres perfiles de carga muy distintos: pedidos y seguimiento (interactivo, SLO 99,9 % y p95 < 300 ms), ingesta GPS continua de 650 vehículos (~43 eventos/s con ráfagas al reconectar) y facturación dependiente del SRI (servicio externo con caídas esporádicas). El equipo de TI es de 6 personas y el presupuesto de nube es de US$8.000/mes. Características prioritarias: disponibilidad, elasticidad y recuperabilidad. En la arquitectura actual, una falla en la ingesta o en el SRI arrastra a todo el sistema.

## Alternativas consideradas
1. Monolito modular (un solo desplegable) - (+) el más simple de operar y desplegar; (-) un pico de ingesta GPS o una falla de la integración con el SRI degrada a pedidos y seguimiento; no permite escalar ni recuperar por separado cada perfil de carga.
2. Microservicios (un servicio y una base por capacidad de negocio) - (+) máxima autonomía y escalado fino; (-) complejidad operativa (decenas de despliegues, observabilidad distribuida, consistencia eventual) que excede la capacidad de 6 personas y el presupuesto.
3. Arquitectura basada en servicios (Richards y Ford) - (+) 4 servicios de dominio desplegables por separado (pedidos y seguimiento, ingesta y rastreo, facturación, conector WMS), aislamiento de fallas entre perfiles de carga; (-) la base transaccional sigue compartida entre pedidos, facturación y conector WMS.

## Decisión
Adoptaremos una arquitectura basada en servicios con cuatro servicios de dominio de grano grueso, cada uno con su propio grupo de autoescalado. Pedidos, facturación y conector WMS comparten la base transaccional PostgreSQL, pero cada servicio usa su propio esquema y su propio usuario de base de datos. El historial de rastreo va en una base separada.

## Consecuencias
(+) Una ráfaga de ingesta o una caída del SRI no consumen los recursos de pedidos y seguimiento (bulkhead a nivel de servicio).
(+) Cada servicio escala y se recupera según su SLO y su RTO/RPO (ver ADR-0002).
(-) La base transaccional compartida sigue siendo una dependencia común; se mitiga con Multi-AZ y réplica entre regiones (ADR-0002) y con límites de conexiones por servicio.
(-) Cuatro pipelines de despliegue en lugar de uno.

## Cumplimiento
- Función de aptitud en el pipeline: una prueba verifica que ningún servicio consulta tablas de un esquema ajeno (permisos por usuario de base de datos y prueba automatizada).
- Prueba de caos trimestral: detener el servicio de facturación y saturar la cola de eventos; el SLI de pedidos y seguimiento debe mantenerse dentro de su SLO durante 15 minutos.
