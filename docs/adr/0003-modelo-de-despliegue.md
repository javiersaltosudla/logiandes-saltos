# ADR-0003: Desplegar en AWS us-east-1 con recuperación en us-east-2 y mantener el WMS en Quito (modelo híbrido)

Estado: Aceptado
Fecha: 2026-11-27

## Contexto
Ecuador no tiene regiones propias de los grandes proveedores de nube pública. El sitio único en Quito estuvo 4 h fuera de servicio en el último Black Friday y está expuesto a sismos y a racionamientos eléctricos. Los datos están sujetos a la LOPDP, que regula la transferencia internacional de datos personales (arts. 55 a 61). El SLO de seguimiento exige p95 < 300 ms, de modo que la latencia de red desde Ecuador, Perú y Colombia cuenta.

Mediciones propias desde Quito (27-11-2026, 19:15 aprox.): 10 solicitudes HTTPS por región con Measure-Command en PowerShell. Se calcula la mediana sin contar la primera solicitud (incluye DNS y TLS).

| Región | Mediana | Rango |
|---|---|---|
| us-east-1 (N. Virginia) | 122 ms | 119–139 ms |
| us-east-2 (Ohio) | 137 ms | 135–140 ms |
| sa-east-1 (São Paulo) | 178 ms | 172–235 ms |

## Alternativas consideradas
1. Infraestructura local o colocation en Ecuador - (+) los datos permanecen en el país; (-) sitio expuesto a fallas correlacionadas.
2. AWS sa-east-1 (Sao Paulo) como región primaria - (+) región en Sudamérica; (-) en las mediciones propias desde Quito tuvo mayor latencia que us-east-1.
3. AWS us-east-1 (N. Virginia), 2 zonas de disponibilidad, con Disaster Recovery en us-east-2 (Ohio) y el WMS en Quito por VPN - (+) la menor latencia medida desde Quito; la región de Disaster Recovery es independiente de la primaria; (-) transferencia internacional de datos personales.

## Decisión
Se adoptará la alternativa de implementación en us-east-1, con 2 zonas de disponibilidad en la región primaria y una VPN con dos túneles hacia el WMS Oracle que permanece en Quito.

## Consecuencias
(+) Elasticidad para los picos y eliminación.
(+) La región de Disaster Recovery es independiente de la primaria.
(-) Los datos personales se almacenan fuera de Ecuador: se requiere la evaluación de transferencia internacional según la LOPDP.
(-) El WMS y la VPN siguen siendo un punto único de falla.

## Cumplimiento
- Política de la organización que solo permite crear recursos en us-east-1 y us-east-2.
- Medición mensual de la latencia p95 desde Quito, Lima y Bogotá.
- Revisión legal anual de la base de la transferencia internacional.
