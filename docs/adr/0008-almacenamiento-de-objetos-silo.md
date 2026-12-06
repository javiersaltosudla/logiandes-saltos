# ADR-0008: Producto de almacenamiento de objetos y de gestión de claves ante el archivo de MinIO

Estado: Aceptado
Fecha: «[completar: fecha]»

## Contexto
El enunciado de la Tarea 4 pide un clúster MinIO distribuido con TLS, código de borrado EC:2, cifrado SSE-KMS con KES y Vault, y pgBackRest como cliente. Al preparar la tarea se verificó que el proyecto comunitario de MinIO ya no está disponible para un despliegue nuevo:
- La consola de administración se retiró de la edición comunitaria en mayo de 2025, y los binarios e imágenes de Docker dejaron de publicarse en octubre de 2025 (solo código fuente).
- El repositorio `minio/minio` pasó a modo de mantenimiento en diciembre de 2025 y fue archivado en abril de 2026; `minio/kes` fue archivado en junio de 2025.
- Las imágenes `minio/minio` y `minio/kes` ya no están en Docker Hub, y el sitio de descargas responde que MinIO Server, MinIO Client y MinIO KES están archivados y sin mantenimiento.

## Alternativas consideradas
1. **Compilar la última versión comunitaria de MinIO desde el código fuente** - (+) es el producto del enunciado; (-) software sin mantenimiento ni parches de seguridad, compilación y empaquetado propios, y KES también archivado.
2. **PGSTY Silo (fork de MinIO) con PGSTY KES y PGSTY mc** - (+) reemplazo directo: mismo código base, mismas variables `MINIO_*`, mismo cliente `mc` (alias `mcli`), mismo protocolo KES y mismas políticas IAM; imágenes publicadas y mantenidas; (-) depende de una comunidad pequeña y reciente, y la consola de administración tiene menos funciones que la versión comercial.
3. **Otro almacenamiento S3 compatible (Garage, SeaweedFS o Ceph RGW)** - (+) proyectos activos; (-) configuración, código de borrado, políticas e integración de cifrado distintas: no hay KES, y el enunciado (EC:2, `mc admin kms`, SSE-KMS por bucket) tendría que reinterpretarse por completo.
4. **Amazon S3 administrado** - (+) sin operación; (-) no cumple el objetivo de la tarea (almacenamiento autogestionado y distribuido) y las claves quedarían en AWS KMS.

## Decisión
Usaremos PGSTY Silo (alternativa 2) con PGSTY KES, con imágenes fijadas por etiqueta en `storage/compose/.env.example`. Es la opción más parecida al enunciado y la que menos cambia los pasos, los comandos y las evidencias pedidas.

Como almacén de las claves raíz («Vault» en el enunciado) usaremos **OpenBao**, fork de código abierto de HashiCorp Vault con la misma API (K/V v2, AppRole, almacenamiento Raft y desellado Shamir), por tres razones: es la herramienta del laboratorio de la Sesión 6; es la combinación que el proyecto Silo declara mantenida y probada (Silo + PGSTY KES + OpenBao K/V v2), mientras que HashiCorp Vault queda como integración heredada sin validar; y conserva una licencia abierta (MPL 2.0). KES se conecta a OpenBao con su almacén `vault`, sin cambios de protocolo.

## Consecuencias
(+) Los comandos del enunciado (`minio server https://minio{1...4}/data`, `mc admin kms key create`, `mc encrypt set sse-kms`) se aplican sin cambios.
(+) Las imágenes fijadas por versión hacen reproducible el despliegue.
(+) Con OpenBao, la cadena Silo → KES → almacén de claves es la que el fork prueba en cada versión.
(-) OpenBao difiere de Vault en detalles operativos: el cliente es `bao`, ya no usa mlock y los registros de auditoría se declaran en la configuración (no por la API).
(-) Hay que seguir las versiones del fork y revisar sus notas antes de actualizar.
(-) Si el fork se abandona, el plan B es la alternativa 3, con el costo de rehacer la configuración; los datos se migran por la API S3 (`mc mirror`).

## Cumplimiento
- `docker compose images` muestra solo imágenes `pgsty/*`, `openbao/openbao` y `haproxy` con etiqueta fija.
- Revisión trimestral de versiones y avisos de seguridad del fork.
