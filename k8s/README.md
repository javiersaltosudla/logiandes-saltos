# k8s/ - Borde seguro y Zero Trust (Tarea 6)

Servicios de la Tarea 5 en Kubernetes (k3s) dentro de una malla Istio con mTLS estricto, protegidos con JWT de Keycloak y expuestos por un único borde Nginx + ModSecurity + OWASP CRS.

| Carpeta / archivo | Contenido |
|---|---|
| `kustomization.yaml` | Despliegue completo (`kubectl apply -k k8s/`) |
| `base/` | Espacios de nombres, una ServiceAccount por despliegue, ConfigMap común, despliegues y Services |
| `istio/` | Instalación (perfil minimal), `PeerAuthentication` STRICT, `RequestAuthentication` (JWT) y `AuthorizationPolicy` |
| `keycloak/` | Keycloak 26.8 (base en el PostgreSQL de la Tarea 3), realm `logiandes` sin secretos y NetworkPolicy |
| `borde/` | Plantilla de Nginx (TLS, limitación de tasa, `auth_request`), modo del WAF y exclusiones del CRS |
| `scripts/` | Herramientas, túnel, kubeconfig, secretos, imagen, despliegue, Keycloak, ajuste del WAF y pruebas |
| `pruebas/` | Tráfico legítimo para el ajuste del WAF y prueba de ráfaga con k6 |
| `evidencias/` | Salidas de las pruebas (sin tokens ni secretos) |

Orden (desde WSL, en la raíz del repositorio, con `~/.logiandes-servicios.env` cargado):

```bash
k8s/scripts/herramientas.sh            # kubectl, istioctl y k6
k8s/scripts/tunel.sh                   # en otra terminal: 6443 y 8443 por el bastión
k8s/scripts/kubeconfig.sh && export KUBECONFIG=~/.kube/logiandes-t6.yaml
k8s/scripts/generar-secretos-t6.sh && source ~/.logiandes-servicios.env
k8s/scripts/generar-tls-borde.sh
services/scripts/preparar-bases.sh     # bases svc_* y keycloak, columnas nuevas de pedidos
k8s/scripts/construir-imagen.sh
k8s/scripts/instalar-istio.sh
k8s/scripts/desplegar.sh
k8s/scripts/configurar-keycloak.sh && source ~/.logiandes-servicios.env
k8s/scripts/verificar-malla.sh
k8s/scripts/waf-ajuste.sh deteccion-1 && k8s/scripts/waf-control.sh   # -> exclusiones -> aplicar-borde.sh -> deteccion-2
k8s/scripts/modo-waf.sh On && k8s/scripts/waf-ajuste.sh bloqueo
k8s/scripts/pruebas-seguridad.sh && k8s/scripts/rafaga.sh
```

Nada de `k8s/tls/`, del kubeconfig ni de `~/.logiandes-servicios.env` va a Git.

## Tarea 7 (escalado automático)
- Dos nodos (k8s1 servidor, k8s2 agente). La imagen `logiandes/servicios:t7` se importa en ambos (`construir-imagen.sh`).
- `base/11-servicios.yaml`: sondas de arranque, preparación y vida en todos los contenedores; sin `replicas` en pedidos-api, facturación, rastreo y notificaciones (los manejan el HPA y KEDA); nuevo despliegue `facturacion-consulta` (la consulta de facturas, que ya no corre dentro del consumidor).
- `base/recursos/`: requests y limits por contenedor, generados por `scaling/dimensionar.py`.
- `borde/`: gateway fijo en k8s1 y exención de la limitación de tasa solo para la IP del generador de carga (`generador-carga.vars`).
- Objetos de escalado en `scaling/`, pruebas en `load/` y tablero en `observability/`.
