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
| `infra/` | Infraestructura como código con OpenTofu: módulos `network` y `compute`, entorno `dev` y `bootstrap` del estado remoto |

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
