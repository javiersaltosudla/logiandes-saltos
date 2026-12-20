# ADR-0011: Malla de servicios: Istio 1.32 con sidecar y mTLS estricto

Estado: Aceptado
Fecha: 2026-12-13

Nota de numeración: el enunciado de la Tarea 6 sugiere `0007-malla-de-servicios.md`, pero el número 0007 ya corresponde a la residencia de datos (Tarea 4). Se usa el siguiente número libre.

## Contexto
En la Tarea 6 los servicios de la Tarea 5 pasan a Kubernetes (k3s) y la comunicación interna debe quedar autenticada y cifrada (Zero Trust, NIST SP 800-207). Cada servicio necesita una identidad verificable que no dependa de su IP, y las llamadas permitidas deben reflejar el diagrama de contenedores: solo el gateway invoca a pedidos y solo pedidos invoca a facturación. El laboratorio es un nodo de 2 vCPU y 8 GiB.

## Alternativas consideradas
1. **Linkerd** - (+) Proxy ligero en Rust, mTLS activo por defecto y operación simple. (-) Desde 2024 el proyecto abierto solo publica versiones *edge*; las estables las distribuye la empresa patrocinadora. No valida JWT: la validación tendría que ir en el gateway o en cada servicio.
2. **Istio en modo ambient (ztunnel y waypoint)** - (+) Sin sidecar por pod. (-) Las políticas de capa 7 (método, ruta, claims del JWT) requieren además un proxy *waypoint*; agrega piezas en un solo nodo y difiere del laboratorio de clase.
3. **Istio con sidecar (Envoy)** - (+) Proyecto graduado de la CNCF; `PeerAuthentication` STRICT, `AuthorizationPolicy` por identidad SPIFFE y `RequestAuthentication` para JWT en el mismo plano de control; es lo que se practicó en el Laboratorio 2. (-) Un proxy por pod (memoria y latencia) y más configuración que Linkerd.

## Decisión
Se usa **Istio 1.32** con sidecar, perfil `minimal` (solo istiod; sin ingress gateway de Istio, porque el borde es Nginx con ModSecurity) y recursos de los proxies reducidos para el nodo del laboratorio (`k8s/istio/instalacion.yaml`).

- `PeerAuthentication` en modo STRICT en los espacios de nombres `logiandes` y `borde`.
- Una `ServiceAccount` por despliegue: es la identidad SPIFFE del certificado del pod.
- `AuthorizationPolicy`: `denegar-todo` en `logiandes` y permisos explícitos (gateway → pedidos-api con JWT y rol; pedidos-api → facturación).
- Keycloak queda fuera de la malla, en el espacio de nombres `identidad`, protegido con una `NetworkPolicy` (solo el borde e istiod).

## Consecuencias
(+) Todo el tráfico entre pods de LogiAndes va cifrado y autenticado, con certificados de corta vida que istiod emite y rota solo.
(+) Un pod comprometido (por ejemplo, notificaciones) no puede llamar a facturación ni a pedidos: recibe 403.
(+) La autorización se expresa con identidades, no con IP, y sigue el diagrama C4.
(-) El tráfico hacia PostgreSQL y RabbitMQ sale de la malla (VM fuera del clúster). Sigue cifrado con TLS propio de cada servicio, pero no lo controla Istio (`outboundTrafficPolicy: ALLOW_ANY`). Pendiente: `ServiceEntry` con `REGISTRY_ONLY`.
(-) La Tarea 7 debe escalar pods que llevan sidecar: el escalado debe considerar los recursos del proxy.

## Cumplimiento
- `kubectl -n logiandes get pods`: todos los pods con 2/2 contenedores listos (servicio e istio-proxy).
- `kubectl get peerauthentication -A`: modo STRICT en `logiandes` y `borde`.
- Pruebas P6 y P7 de la Tarea 6: un pod sin malla no logra conectar y una identidad no autorizada recibe 403.

## Verificación (Proyecto Final, 2026-12-20)
- La única llamada síncrona entre servicios (pedidos-api → facturación) tiene un `timeout` de 1 s en la
  malla, sin reintentos, y expulsión de réplicas que fallan (`chaos/latencia/proteccion.yaml`).
- Hallazgo del experimento de latencia: al inyectar con Istio una demora de 3 s en el 50 % de esas
  llamadas, el `timeout` de 1 s **no** la cortó, porque la demora inyectada en una ruta ocurre antes de que
  empiece a contar el `timeout` de esa misma ruta. Actuó el límite de 3 s de la API (32 % de las consultas
  de facturas con 503, p95 3080 ms) y la creación de pedidos no se afectó (0 errores, p95 101 ms).
- Consecuencia: para validar un `timeout` de la malla, la demora debe inyectarse en un salto posterior;
  y conviene alinear el límite de la API con el de la malla (1 s).
