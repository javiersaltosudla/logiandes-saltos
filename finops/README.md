# finops/ — Costo por capacidad y por pedido (Proyecto Final, Componente 6)

| Archivo | Para qué |
|---|---|
| `precios-us-east-1.toml` | Precios bajo demanda de AWS (us-east-1) con fuente y fecha de consulta |
| `inventario-pf.toml` | Qué se paga en el entorno del Proyecto Final (instancias, discos, NAT, IPv4, NLB, ALB) |
| `costos.py` | Costo por hora y por mes, costo por cada 1000 pedidos por escenario, cómputo asignado y recomendaciones |
| `vcpu-solicitada.sh` | vCPU mínima y máxima que pidieron los pods de LogiAndes durante la prueba (capacidad mínima y máxima) |

```bash
load/ejecutar.sh rampa pf                    # mide la tasa lograda (tasa_lograda_rps) y el escalado
finops/vcpu-solicitada.sh 30m                # capacidad mínima y máxima en vCPU solicitadas
finops/costos.py --escenario "Capacidad minima (noche)=5:<vCPU min>" \
                 --escenario "Carga media=50:<vCPU media>" \
                 --escenario "Pico 3x=<rps pico medido>:<vCPU max>" --csv finops/evidencias/costos.csv
```

Idea central: los nodos del clúster son fijos, así que **la factura por hora es la misma de noche y en
el pico**; lo que baja con la carga es el **costo por pedido** y lo que se mueve con el escalado es el
**cómputo asignado** (la parte de los nodos que piden los pods). Para que el escalado se traduzca en
ahorro real hay que escalar también los nodos (recomendación R3) o apagar el entorno cuando no se usa (R2).
