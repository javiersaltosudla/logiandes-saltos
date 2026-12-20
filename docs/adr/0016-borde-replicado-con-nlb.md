# ADR-0016: Borde replicado detrás de un balanceador de red interno

Estado: Aceptado (modifica la ubicación del borde de ADR-0013 y ADR-0014)
Fecha: 2026-12-19

## Contexto
En la Tarea 7 el borde (Nginx + ModSecurity + OWASP CRS) era una réplica fija en k8s1. Fue el primer
cuello de botella (1,1 a 1,2 núcleos; k8s1 al 100 % de CPU desde 100 pedidos/s, p95 de 796 ms) y un punto
único de falla: si k8s1 o ese pod caen, no entra ningún pedido (riesgo R-22). Los clientes llegaban al
NodePort de k8s1 por IP.

## Alternativas consideradas
1. **Más réplicas del gateway con el mismo NodePort de k8s1** - (+) Sin componentes nuevos. (-) k8s1 sigue
   siendo la única puerta: no elimina el punto único de falla.
2. **Ingress de k3s (Traefik) o un controlador de Ingress** - (+) Estándar. (-) Reemplaza el borde ya
   ajustado (exclusiones del CRS) y agrega otro salto.
3. **Réplicas del gateway en los tres nodos + NLB interno de AWS hacia el NodePort de todos los nodos** -
   (+) Cualquier nodo puede caer; el NLB deja de enviar tráfico a un nodo sin gateway en ~20 s; conserva la
   IP del cliente (la limitación de tasa por IP sigue funcionando). (-) Costo del NLB (≈ 0,03 USD/h).

## Decisión
Adoptaremos la alternativa 3: 3 réplicas del gateway repartidas por nodo (`topologySpreadConstraints`),
`PodDisruptionBudget` con a lo sumo 1 réplica fuera a la vez, `externalTrafficPolicy: Local` (IP del
cliente) y un NLB interno con una IP fija por zona (10.0.11.250 y 10.0.12.250), comprobación TCP cada 10 s
y 30 s de drenaje de conexiones. El túnel y el generador de carga apuntan al NLB.

## Consecuencias
(+) Elimina el punto único de falla del borde y reparte su CPU entre tres nodos.
(+) El vaciado de un nodo (experimento 1) no corta la entrada de pedidos.
(-) Mientras el NLB detecta un nodo sin gateway (2 comprobaciones de 10 s), algunas conexiones nuevas
hacia ese nodo pueden fallar; se mide en el experimento 1.
(-) Keycloak sigue en una sola réplica fijada a k8s1 (su NetworkPolicy depende de la IP del nodo): riesgo
residual aceptado y documentado.
