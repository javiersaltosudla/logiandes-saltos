# ADR-0001: Adoptar una arquitectura basada en servicios grandes

Estado: Aceptado
Fecha: 2026-11-27

## Contexto
LogiAndes atiende aproximadamente 40000 envíos diarios en Ecuador, Perú y Colombia, con picos de 3× en Cyber Monday y Navidad. Hay tres perfiles de carga distintos (pedidos interactivos, ingesta continua con ráfagas y facturación dependiente del SRI). El equipo de TI es de 6 personas y el presupuesto de nube es de US$8.000/mes. Características prioritarias: disponibilidad, elasticidad y recuperabilidad.

## Alternativas consideradas
1. Monolito modular - (+) el más simple de operar y desplegar; (-) no permite escalar ni recuperar por separado cada perfil de carga.
2. Microservicios - (+) máxima autonomía y escalado fino; (-) complejidad operativa que excede la capacidad de 6 personas y el presupuesto.
3. Arquitectura basada en servicios - (+) 4 servicios de dominio desplegables por separado (pedidos y seguimiento, ingesta y rastreo, facturación, conector WMS), aislamiento de fallas entre perfiles de carga; (-) la base transaccional sigue compartida entre pedidos, facturación y conector WMS.

## Decisión
Se dividirá el sistema en cuatro servicios grandes, uno por área de negocio: pedidos y seguimiento, ingesta y rastreo, facturación y conector WMS. Cada uno se desplegará de forma independiente y tendrá su propio esquema en la base de datos. El historial de rastreo va en una base separada.

## Consecuencias
(+) Aislamiento de fallas y escalado independiente por perfil de carga.
(-) La base transaccional sigue compartida.
(-) Cuatro pipelines de despliegue en lugar de uno.

## Cumplimiento
- Prueba automatizada de que ningún servicio accede a esquemas ajenos.
- Prueba de caos trimestral: detener el servicio de facturación y saturar la cola de eventos.
