# Modelo de amenazas STRIDE de LogiAndes (Tarea 6)

Alcance: el diagrama de contenedores actualizado en la Tarea 5 y desplegado en Kubernetes en la Tarea 6 (`docs/diagramas/workspace.dsl` y `docs/diagramas/seguridad-tarea6.png`). Método: para cada flujo de datos se recorren las seis categorías STRIDE (Shostack, 2014) y se registra el control, la prueba que lo evidencia y el riesgo residual.

## Flujos analizados

| Flujo | Origen → destino | Canal |
|---|---|---|
| F1 | Cliente corporativo o navegador → borde (`api.logiandes.local`) | Internet → HTTPS (en el laboratorio, túnel SSH por el bastión) |
| F2 | Usuario → Keycloak por el borde (`auth.logiandes.local`) | HTTPS, OIDC (código + PKCE o credenciales de cliente) |
| F3 | Borde (gateway) → pedidos-api | HTTP dentro de mTLS de la malla |
| F4 | pedidos-api → facturación (consulta de facturas) | HTTP dentro de mTLS de la malla |
| F5 | Servicios → RabbitMQ (Tarea 5) | AMQPS (TLS 1.2+), fuera de la malla |
| F6 | Servicios y Keycloak → PostgreSQL por el HAProxy (Tarea 3) | TLS con verificación de la CA, fuera de la malla |
| F7 | istiod → Keycloak (descarga del JWKS) | HTTP interno al clúster, limitado por NetworkPolicy |
| F8 | Administrador → API de Kubernetes y consola de Keycloak | Túnel SSH por el bastión y `kubectl port-forward` |

## Modelo inicial (punto de partida, estado al cierre de la Tarea 5)

| ID | STRIDE | Amenaza en LogiAndes | Flujo | Estado inicial |
|---|---|---|---|---|
| S1 | Suplantación | Un pod comprometido se presenta como facturación o como el gateway | F3, F4 | Sin identidad de carga de trabajo: la red interna era la frontera de confianza |
| S2 | Suplantación | Un tercero usa la API como si fuera un cliente corporativo | F1 | La API de pedidos no tenía autenticación (solo escuchaba en 127.0.0.1 de app-1) |
| S3 | Suplantación | Robo del código de autorización del portal | F2 | No había proveedor de identidad |
| T1 | Manipulación | Alterar en tránsito el total de un pedido o una factura | F3, F4 | No había llamadas HTTP internas; F5 y F6 ya usaban TLS |
| T2 | Manipulación | Alterar el token para cambiar el rol | F1 | No había tokens |
| R1 | Repudio | Un cliente niega haber creado un pedido | F1 | El pedido no registraba quién lo creó |
| I1 | Divulgación | Inyección SQL que extrae datos de destinatarios | F1 | Consultas parametrizadas y rol por servicio (Tarea 5); sin WAF |
| I2 | Divulgación | Consola de administración del IdP expuesta | F8 | No había IdP |
| I3 | Divulgación | Secretos en el repositorio o en los manifiestos | — | Secretos fuera de Git y gitleaks (Tareas 2 a 5) |
| D1 | Denegación de servicio | Ráfaga de solicitudes contra la API pública | F1 | Sin limitación de tasa |
| E1 | Elevación de privilegios | Un usuario de solo lectura crea o modifica pedidos | F1 | Sin roles |
| E2 | Elevación de privilegios | Movimiento lateral desde un pod comprometido (p. ej., notificaciones) | F3, F4 | Cualquier proceso de la red podía llamar a cualquier servicio |
| E3 | Elevación de privilegios | XSS para robar la sesión de un usuario del portal | F1 | Sin WAF |

## Modelo actualizado (Paso 5): control, evidencia y riesgo residual

Las pruebas P1 a P9 están en `k8s/evidencias/04-*.txt` (resumen: `04-resumen-pruebas.txt`, las 11 en OK), la ráfaga en `05-*` y el ajuste del WAF en `01-waf-*`.

| ID | Control implementado | Prueba o evidencia | Riesgo residual aceptado |
|---|---|---|---|
| S1 | mTLS STRICT; identidad SPIFFE por cuenta de servicio; certificados de corta vida emitidos por istiod (ADR-0011) | `02-malla.txt` (10 identidades SPIFFE, vigencia de 24 h); P6 (pod sin malla: `ConnectionResetError`) | Quien controle el nodo k3s (root) puede leer las claves de los pods: se mitiga con el acceso solo por bastión (ADR-0005) |
| S2 | JWT de Keycloak validado en el proxy de pedidos-api: firma (JWKS), `iss`, `aud`, `exp` (ADR-0012) | P4a (sin token: 401), P4b (alterado: 401), P4c (caducado: 200 a exp + 5 s y 401 a exp + 65 s) | Un token robado sirve hasta que caduca (120 a 300 s) más 60 s de tolerancia de reloj de Envoy; sin MFA en el laboratorio (R-09 parcial) |
| S3 | Cliente público con código de autorización y PKCE S256 obligatorio; flujo implícito y *password grant* desactivados | `pkce.py --falso` (canje rechazado con `invalid_grant`) y `03-keycloak-realm.txt` | Ninguno relevante en el alcance de la tarea |
| T1 | mTLS de la malla (cifrado e integridad) en F3 y F4; TLS propio en F5 y F6 | `02-malla.txt` (SVID y vigencia) | F5 y F6 no los controla Istio (`ALLOW_ANY`): pendiente `ServiceEntry` con `REGISTRY_ONLY` |
| T2 | Firma del JWT verificada contra el JWKS del realm | P4b | Ninguno |
| R1 | Identidad del token (sub, azp, usuario) copiada por el proxy y guardada en `pedidos.creado_por`; registros del gateway y de los proxies | `06-repudio.txt` (`creado_por` en la base y «pedido N creado por …» en el registro de pedidos-api) | Los registros viven en la salida estándar de los pods: falta retención central y protección contra borrado (R-19) |
| I1 | ModSecurity + OWASP CRS 4.25 en bloqueo, PL1 (ADR-0013); consultas parametrizadas; rol de PostgreSQL por servicio | P1 (403 con ID de regla); ataques de control en `01-waf-control.txt` (el WAF inspecciona URL y cuerpo JSON); `01-waf-deteccion-1.txt` (sin reglas de PL1 en el texto libre) | Variantes que solo detectan reglas de PL2 a PL4: se registran pero no se bloquean (en PL2, cinco reglas confundieron texto legítimo; ADR-0013). Ningún campo de negocio quedó excluido; la única exclusión (920350 en el Host de `/healthz`, servidor interno) no afecta a la API |
| I2 | La consola de Keycloak no se publica en el borde (`/admin` → 403); se usa con `port-forward`. NetworkPolicy en `identidad` | P9 (403) | Administrador temporal de arranque: crear un administrador nominal en producción |
| I3 | Secretos de Kubernetes creados desde `~/.logiandes-servicios.env`, cifrados en reposo por k3s; gitleaks antes de etiquetar | gitleaks sin hallazgos | Cualquier administrador del clúster puede leer los Secrets |
| D1 | Limitación de tasa por IP en Nginx (10 solicitudes/s, ráfaga de 20, 429); los 4xx no se auditan salvo que actúe una regla del CRS | P3 (`05-*`): 318 respuestas 200 y 5 679 respuestas 429 a 199 r/s, ninguna fallida, p95 de 157 ms; cliente de otra IP siempre 200; gateway y pedidos-api sin reinicios | El borde procesa cada solicitud (TLS, WAF, registro) aunque termine en 429: protege a los servicios internos, pero un volumen mayor o distribuido satura el propio borde y requiere protección aguas arriba (NLB con AWS Shield o AWS WAF) y escalado del borde (Tarea 7) |
| E1 | `AuthorizationPolicy` con método por rol: POST solo para cliente-corporativo y despachador | P5 (auditor escribe: 403; auditor lee: 200) | «Cada cliente ve solo sus pedidos» no se implementa todavía (filtrado por `azp` en la API) |
| E2 | `denegar-todo` en `logiandes` y permisos explícitos: solo el gateway llama a pedidos-api y solo pedidos-api llama a facturación | P7 (notificaciones → facturación y → pedidos-api: 403 `RBAC: access denied`); P8 (ruta permitida: 200) | Notificaciones conserva su acceso a RabbitMQ, limitado por sus permisos de tópico (Tarea 5) |
| E3 | CRS (reglas 941xxx) en bloqueo | P2 (403 con ID de regla) | No hay un portal web real en el laboratorio: la política de contenido (CSP) queda para el portal |

Referencia: Shostack, A. (2014). *Threat modeling: Designing for security*. Wiley.
