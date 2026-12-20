# chaos/ — Experimentos de resiliencia (Proyecto Final, Componente 4)

Cada experimento sigue el método de ingeniería del caos (Basiri et al., 2016): se define el **estado
estable** con una métrica de negocio, se formula una **hipótesis** con un **criterio de éxito** medible,
se inyecta **una** falla realista con carga moderada en curso y se compara el resultado con los objetivos
de la Tarea 1.

**Estado estable.** Pedidos creados con 201 por segundo (sonda y k6), tasa de error < 0,1 % y
p95 < 400 ms (SLO de la API de pedidos), colas de negocio sin acumulación y DLQ en cero.

| # | Falla | Hipótesis | Criterio de éxito | Objetivo T1 |
|---|---|---|---|---|
| 1 | `kubectl drain k8s2` (nodo de cómputo perdido de forma ordenada) | Los PDB y las réplicas repartidas mantienen al menos una réplica de la API, del gateway y de la consulta de facturas; el NLB deja de enviar tráfico a k8s2 | Interrupción vista por la sonda ≤ 30 s; 0 pedidos confirmados perdidos; colas sin acumulación | API: RTO ≤ 15 min, RPO ≤ 1 min |
| 2 | `kill -9` de Patroni + PostgreSQL en el primario | Patroni promueve una réplica sincrónica en < 60 s; nunca hay dos primarios; los pedidos confirmados existen en el nuevo primario | Interrupción ≤ 60 s; exactamente 1 nodo escribible; 0 confirmados perdidos | Base: RTO ≤ 15 min, RPO ≤ 1 min |
| 3 | Consumidor de facturación detenido 5 min y luego un pod eliminado a la fuerza al reanudar | La API no se entera (desacople asíncrono); los mensajes esperan en la cola de quórum; al volver, la idempotencia evita duplicados | 0 fallas de la API; facturas = pedidos confirmados; 0 duplicados; 0 en DLQ | Facturación: RTO ≤ 4 h, 0 comprobantes perdidos |
| 4 (opcional) | +3 s de demora en el 50 % de las llamadas a facturación | El timeout de 1 s de la malla contiene la demora: la consulta de facturas falla rápido y la creación de pedidos no se degrada | p95 de `GET .../factura` ≤ 1,1 s; creación de pedidos sin cambios de p95 ni errores | SLO latencia 400 ms (creación) |

## Archivos

| Archivo | Para qué |
|---|---|
| `experimento.sh` | Ejecuta un experimento completo (línea base, falla, recuperación, verificación) y guarda la evidencia en `evidencias/<exp>-<fecha>/` |
| `sonda.py` | En app-1: 5 pedidos/s por el borde, una fila por intento (código, ms, pedido_id) |
| `analizar.py` | Interrupción vista por el cliente, fallas por código, p50/p95 antes y después de T0 |
| `verificar-pedidos.sh` | RPO de negocio: los pedidos confirmados con 201 existen en el primario actual |
| `latencia/proteccion.yaml` | Timeout de 1 s, sin reintentos y disyuntor (outlierDetection) para facturación |
| `latencia/falla.yaml` | La falla del experimento 4 (inyección de demora de Istio) |
| `latencia/errores-pedidos.yaml` | 503 en el 5 % de las solicitudes, solo para `alerta-demo.sh` |
| `alerta-demo.sh` | Demuestra la alerta de quema del presupuesto con ventanas cortas y mide cuándo salta y cuándo se resuelve |

## Ejecución

```bash
source ~/.logiandes-servicios.env
# Terminal 1: carga moderada (12 min)          # Terminal 2: el experimento
load/ejecutar.sh moderada exp-nodo              chaos/experimento.sh nodo
```

Seguridad del experimento: el radio de impacto está limitado a un nodo, un proceso o un servicio; cada
falla tiene su reversión en el mismo script (`uncordon`, `systemctl start`, retirar la pausa, volver a
aplicar la protección). Nunca se vacía k8s1 (servidor de k3s y Keycloak) ni k8s3 (observabilidad).
