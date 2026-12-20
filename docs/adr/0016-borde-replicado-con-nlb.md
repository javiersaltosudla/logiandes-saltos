# ADR-0016: Borde replicado detrás de un balanceador de red interno

Estado: Aceptado (modifica la ubicación del borde de ADR-0013 y ADR-0014); verificado en el Proyecto Final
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
cliente) y un NLB interno con una IP fija por zona (10.0.11.250 y 10.0.12.250). La comprobación de salud del
NLB es HTTP al `/healthz` que kube-proxy publica para el Service (`healthCheckNodePort: 30444`): responde
200 solo si el nodo tiene una réplica del gateway **lista**. Cada réplica, al recibir la orden de
apagado, deja de estar lista pero sigue atendiendo 35 s (`preStop`), con un período de gracia de 60 s y
el sidecar de Istio drenando 45 s; en ese tiempo el NLB saca al nodo del reparto (2 comprobaciones de
10 s). El túnel y el generador de carga apuntan al NLB.

*Ajuste durante la validación:* la primera versión usaba una comprobación TCP al NodePort. En la prueba
de humo posterior a un reinicio del gateway, 6 de 301 pedidos (2 %) quedaron sin respuesta: el NLB seguía
enviando conexiones hasta 20 s a nodos cuya réplica ya se había apagado. La comprobación HTTP con la pausa
de apagado elimina ese lapso.

## Consecuencias
(+) Elimina el punto único de falla del borde y reparte su CPU entre tres nodos.
(+) El vaciado de un nodo (experimento 1) no corta la entrada de pedidos.
(-) Un apagado de réplica tarda hasta 60 s en completarse (pausa de 35 s más el cierre); un vaciado
de nodo es más lento, a cambio de no cortar conexiones. Se mide en el experimento 1.
(-) Keycloak sigue en una sola réplica fijada a k8s1 (su NetworkPolicy depende de la IP del nodo): riesgo
residual aceptado y documentado.

## Cumplimiento
- `kubectl -n borde get pods -o wide`: una réplica `gateway` por nodo (k8s1, k8s2 y k8s3).
- `aws elbv2 describe-target-health`: los tres nodos `healthy` en el grupo del NLB.
- `make test`: «Réplicas listas del gateway del borde» = 3 y «Nodos distintos con gateway» ≥ 2.

## Verificación (Proyecto Final, 2026-12-20)
- Vaciado de k8s2 con la carga media: terminó en 44 s y la sonda envió 2358 pedidos sin una sola falla
  (p95 de 87 a 144 ms mientras los pods se reubicaban), 0 pedidos perdidos (`chaos/evidencias/nodo-*`).
- Hallazgo: al volver k8s2, el borde no se reequilibró solo (2 réplicas en k8s1, 1 en k8s3); la regla de
  reparto obligatoria solo actúa al programar pods nuevos. En la rampa, k8s1 llegó al 100 % de CPU con el
  TLS y el WAF de dos réplicas. Mitigación: `kubectl -n borde rollout restart deploy/gateway` después de
  cada mantenimiento, o un descheduler (riesgo R-27).
