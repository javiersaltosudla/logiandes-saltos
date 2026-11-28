# ADR-0003: Desplegar en AWS us-east-1 con recuperación en us-east-2 y mantener el WMS en Quito (modelo híbrido)

Estado: Aceptado
Fecha: 2026-11-27

## Contexto
Ecuador no tiene regiones propias de los grandes proveedores de nube pública. El sitio único en Quito estuvo 4 h fuera de servicio en el último Black Friday y está expuesto a sismos y a racionamientos eléctricos como los de 2024. El WMS Oracle es un sistema legado on-premise que no se migrará en esta fase. Los datos de destinatarios están sujetos a la LOPDP (2021), que regula la transferencia internacional de datos personales (arts. 55 a 61). El SLO de seguimiento exige p95 < 300 ms, de modo que la latencia de red desde Ecuador, Perú y Colombia cuenta.

Mediciones propias desde Quito (27-11-2026, 19:15 aprox.): 10 solicitudes HTTPS por región con Measure-Command en PowerShell. Se calcula la mediana sin contar la primera solicitud (incluye DNS y TLS).

| Región | Mediana | Rango |
|---|---|---|
| us-east-1 (N. Virginia) | 122 ms | 119–139 ms |
| us-east-2 (Ohio) | 137 ms | 135–140 ms |
| sa-east-1 (São Paulo) | 178 ms | 172–235 ms |

## Alternativas consideradas
1. Infraestructura local o colocation en Ecuador - (+) los datos permanecen en el país; (-) sitio expuesto a fallas correlacionadas (energía, sismo); 6 personas no pueden operar 2 sitios propios; sin elasticidad para los picos de 3×.
2. AWS sa-east-1 (São Paulo) como región primaria - (+) región en Sudamérica; (-) en las mediciones propias desde Quito tuvo mayor latencia que us-east-1: una mediana de 178 ms frente a 122 ms de us-east-1 y mayor variación (hasta 235 ms).
3. AWS us-east-1 (N. Virginia), 2 zonas de disponibilidad, con DR en us-east-2 (Ohio) y el WMS en Quito por VPN - (+) la menor latencia medida desde Quito (mediana de 122 ms); la región de DR es independiente de la primaria; (-) transferencia internacional de datos personales; dependencia de una región que ha tenido incidentes regionales (por ejemplo, el de octubre de 2025).

## Decisión
Adoptaremos la alternativa 3: nube pública AWS en us-east-1 (2 zonas de disponibilidad) como región primaria y us-east-2 como región de recuperación. El WMS Oracle permanece on-premise en Quito, conectado por VPN site-to-site con 2 túneles. El modelo resultante es híbrido.

## Consecuencias
(+) Elasticidad para los picos y eliminación de la dependencia energética del sitio de Quito para los servicios digitales.
(+) La región de DR no comparte fallas regionales con la primaria.
(-) Los datos personales se almacenan fuera de Ecuador: se requiere la evaluación de transferencia internacional según la LOPDP y la normativa de la SPDP, el contrato de encargo de tratamiento con el proveedor, cifrado con claves propias (KMS) y un registro de accesos.
(-) El WMS y la VPN siguen siendo un punto único de falla para la sincronización de inventario (mitigado con una cola de reintentos; ver R-08).

## Cumplimiento
- Política de la organización (SCP) que solo permite crear recursos en us-east-1 y us-east-2.
- Medición mensual de la latencia p95 desde Quito, Lima y Bogotá con sondas sintéticas. Se puede tomar la medición del 27 de noviembre de 2026 como la línea base para realizar comparaciones.
- Revisión legal anual de la base de la transferencia internacional.
