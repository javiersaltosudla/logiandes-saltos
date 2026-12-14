# ADR-0012: Ubicación de la validación del JWT: en el proxy de la malla junto a cada servicio

Estado: Aceptado
Fecha: 2026-12-13

## Contexto
Las API de LogiAndes deben exigir un JWT de Keycloak válido: firma (JWKS), emisor, audiencia, caducidad y rol. El enunciado admite validar en el gateway (complementos de Kong o APISIX, oauth2-proxy delante de Nginx) o en cada servicio. Zero Trust pide que la decisión se tome lo más cerca posible del recurso y que estar «dentro» de la red no otorgue confianza.

## Alternativas consideradas
1. **oauth2-proxy delante de Nginx (gateway)** - (+) Un solo punto de validación. (-) Una vez dentro, el tráfico interno ya no lleva identidad de usuario verificada; un pod comprometido podría llamar a la API sin token. Agrega otro componente al borde.
2. **Validación en el código de cada servicio** - (+) Control total. (-) Repite lógica criptográfica en cada servicio y en cada lenguaje; un error de implementación (no verificar `aud`, aceptar `alg: none`) abre la API.
3. **`RequestAuthentication` + `AuthorizationPolicy` de Istio en el proxy de cada servicio** - (+) Valida firma, `iss`, `aud` y `exp` en el punto de aplicación más cercano al recurso, y combina el rol del token con la identidad mTLS del llamante en una misma regla. Sin código en los servicios. (-) Istio responde 403, no 401, cuando simplemente falta el token.

## Decisión
Se valida en el **proxy de Istio junto a pedidos-api** (alternativa 3):

- `RequestAuthentication jwt-keycloak`: emisor `https://auth.logiandes.local:8443/realms/logiandes`, JWKS por la URL interna de Keycloak y audiencia `api-pedidos`. Copia `sub`, `azp` y `preferred_username` a cabeceras que la API registra.
- `AuthorizationPolicy pedidos-api`: exige la identidad `borde/gateway` **y** un JWT válido. Los métodos dependen del rol: GET para cliente-corporativo, despachador y auditor; POST solo para cliente-corporativo y despachador.

El borde agrega una comprobación barata y anterior: si no llega `Authorization: Bearer`, Nginx responde **401** con `WWW-Authenticate` (`auth_request`, después del WAF y de la limitación de tasa). Así el cliente recibe el código correcto y el token sin firma válida nunca llega a la aplicación.

## Consecuencias
(+) Defensa en profundidad: aunque alguien entre por dentro de la red, sin un token válido y sin la identidad del gateway no llega a pedidos-api.
(+) Los tokens alterados o caducados reciben 401 del proxy. El rol insuficiente recibe 403. Las dos respuestas quedan en el registro del proxy.
(+) Cada pedido guarda quién lo creó (`creado_por`), tomado del token ya validado (control de repudio).
(-) Envoy acepta un token hasta 60 s después de su `exp` (tolerancia de reloj por defecto de `jwt_authn`, que `RequestAuthentication` no permite cambiar). La ventana real de un token robado es su vida (120 a 300 s) más 60 s; se compensa con tokens cortos.
(-) La regla de roles vive en YAML de Istio y no en el código: hay que mantenerla junto al diagrama C4.
(-) La regla «cada cliente ve solo sus pedidos» no se implementa todavía: es un riesgo residual (filtrado por `azp` en la API).

## Cumplimiento
- Pruebas P4a (sin token: 401 del gateway), P4b (token alterado: 401), P4c (token caducado: 200 a exp + 5 s, dentro de la tolerancia, y 401 a exp + 65 s) y P5 (auditor que escribe: 403; auditor que lee: 200).
