# ADR-0003: Desplegar en AWS us-east-1 con recuperación en us-east-2 y mantener el WMS en Quito (modelo híbrido)

Estado: Aceptado
Fecha: 2026-11-29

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

## Notas de implementación (Tarea 2, 2026-11-30)
- La decisión se materializó con OpenTofu (carpeta `infra/`) en us-east-1, en las zonas us-east-1a y us-east-1b: un nodo de aplicación por zona detrás de un Application Load Balancer con health checks.
- El balanceador gestionado exige subredes públicas en al menos dos zonas; por eso la red tiene dos subredes públicas (10.0.1.0/24 y 10.0.2.0/24) en lugar de una.
- Las subredes de aplicación y de datos no tienen ruta a Internet (sin NAT Gateway): el servicio de prueba no necesita descargar paquetes y se evita el costo del NAT.
- Solo se publica HTTP (80/TCP). No existe dominio ni certificado; HTTPS (443) se habilitará con un certificado de AWS Certificate Manager cuando el proyecto tenga dominio.
- El acceso administrativo se resolvió con un bastión (ver ADR-0005).
- El estado de OpenTofu se guarda en un bucket S3 versionado, con bloqueo nativo (`use_lockfile`) y cifrado en el cliente.

## Notas de implementación (Tarea 3, 2026-12-03)
- La capa de datos ocupa dos subredes de datos (10.0.21.0/24 en us-east-1a y 10.0.22.0/24 en us-east-1b) con tres nodos PostgreSQL + Patroni + etcd y un HAProxy como punto de acceso (`data/` y módulo `infra/modules/database`).
- Se agregó un NAT Gateway opcional (`enable_nat_gateway`) solo para instalar paquetes en las subredes privadas; se desactiva cuando no se usa para no pagar el costo por hora.
- Los respaldos de pgBackRest viajan a S3 por un endpoint de tipo Gateway, sin pasar por Internet ni por el NAT.
- El bucket de respaldos vive en `infra/bootstrap`, fuera del ciclo de vida del entorno `dev`, para conservar el repositorio hasta su migración en la Tarea 4.

## Notas de implementación (Tarea 4)
- El almacenamiento de objetos se despliega en una VM de la subred de datos de us-east-1b (10.0.22.30) con cuatro unidades EBS y el fork PGSTY Silo (ADR-0008).
- El bucket de respaldos de `infra/bootstrap` se conserva como repo1 de pgBackRest; el almacenamiento propio se agrega como repo2 en lugar de reemplazarlo, para tener dos copias con controles distintos.
- La condición de «cifrado con claves propias» de este ADR se materializa con KES y OpenBao (fork de HashiCorp Vault); la residencia de los datos y de las claves se decide en ADR-0007.
