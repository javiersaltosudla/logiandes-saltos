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
