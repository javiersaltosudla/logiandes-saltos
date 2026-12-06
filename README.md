# logiandes-saltos

Documento vivo de arquitectura de la plataforma logística **LogiAndes** (caso didáctico) para la asignatura Arquitectura de Soluciones en la Nube, UDLA.

## Información

- **Diplomado en Infraestructura y Arquitectura Cloud**
- **Arquitectura de Soluciones en la Nube**
- **Elaborado por:** Javier Sebastián Saltos Vaca

## Contenido
| Ruta | Descripción |
|---|---|
| `docs/arquitectura.md` | Fuente del documento de arquitectura (Tarea 1) |
| `docs/diagramas/workspace.dsl` | Diagramas C4 de contexto y contenedores como código (Structurizr DSL) |
| `docs/adr/` | Registros de decisiones arquitectónicas (formato Nygard ampliado) |
| `docs/revision-well-architected.md` | Resultado de la revisión con AWS Well-Architected Tool |
| `docs/img/` | Diagramas exportados y evidencias |
| `docs/evidencias/tarea2/` | Salidas de validación, plan/apply y prueba de falla (Tarea 2) |
| `infra/` | Infraestructura como código con OpenTofu: módulos `network`, `compute` y `database`, entorno `dev` y `bootstrap` (estado remoto y bucket de respaldos) |
| `data/` | Capa de datos (Tarea 3): configuración de Patroni, etcd, HAProxy y pgBackRest, scripts de prueba y evidencias |
| `storage/` | Almacenamiento de objetos (Tarea 4): Silo distribuido con EC:2 y TLS, KES + OpenBao, políticas IAM y scripts |

## Cómo ver los diagramas
Requiere Docker.

Desde la raíz del repositorio, ejecutar:

```bash
docker run -it --rm -p 8080:8080 -v "$PWD/docs/diagramas:/usr/local/structurizr" structurizr/structurizr local
```

Abrir http://localhost:8080. (Si se utiliza PowerShell, reemplazar `$PWD` por `${PWD}`.)

## Decisiones vigentes
- ADR-0001 Estilo arquitectónico: arquitectura basada en servicios
- ADR-0002 Recuperación ante desastres diferenciada por servicio
- ADR-0003 Modelo de despliegue: AWS us-east-1 + us-east-2, WMS on-premise (híbrido)
- ADR-0004 Mensajería asíncrona con Amazon SQS
- ADR-0005 Acceso administrativo mediante bastión con llaves SSH
- ADR-0006 Modo de replicación de la base transaccional
- ADR-0007 Residencia de los datos y custodia de las claves
- ADR-0008 Almacenamiento de objetos con PGSTY Silo (MinIO archivado)

## Infraestructura (Tarea 2)
Requisitos: OpenTofu >= 1.10, AWS CLI v2 con credenciales configuradas y una clave `~/.ssh/logiandes_ed25519`.

```bash
# 1. Una sola vez: bucket del estado remoto
cd infra/bootstrap && tofu init && tofu apply
# Copiar la salida state_bucket en infra/envs/dev/backend.tf

# 2. Entorno dev
cd ../envs/dev
cp terraform.tfvars.example terraform.tfvars   # completar admin_cidr
export TF_VAR_state_passphrase='<frase de al menos 16 caracteres>'
tofu init && tofu plan && tofu apply

# 3. Destruir cuando no se use
tofu destroy
```

La frase de paso del estado, `terraform.tfvars` y las claves privadas nunca se versionan.

## Capa de datos (Tarea 3)
Ruta A: PostgreSQL 16 con Patroni y etcd en tres VM de las subredes de datos, HAProxy (5432 lectura-escritura, 5433 solo lectura) y pgBackRest hacia S3 con cifrado. Detalle en `data/README.md`.

```bash
# Desde la raíz del repositorio
(cd infra/bootstrap && tofu apply)          # 1. bucket de respaldos: salida pgbackrest_bucket
./data/scripts/generar-tls.sh               # 2. certificados TLS de laboratorio (data/tls, fuera de Git)
source ~/.logiandes-secretos.env            # 3. secretos como variables de entorno (fuera de Git)
(cd infra/envs/dev && tofu apply)           # 4. entorno dev con la capa de datos
```

## Almacenamiento de objetos (Tarea 4)
El proyecto comunitario MinIO está archivado y sin imágenes publicadas; se usa su fork **PGSTY Silo** (ADR-0008): cuatro nodos con EC:2 y TLS, cifrado SSE-KMS con KES y OpenBao (fork de Vault), buckets `pg-backups`, `documentos` y `evidencias`, y pgBackRest como `repo2`. Procedimiento y pruebas en `storage/README.md`; residencia de los datos en ADR-0007.
