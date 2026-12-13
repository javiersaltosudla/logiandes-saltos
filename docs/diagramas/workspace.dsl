workspace "LogiAndes" "Plataforma logística LogiAndes - arquitectura objetivo (Tarea 1, actualizada en las Tareas 5 y 6)" {

    !identifiers hierarchical

    model {
        cliente = person "Cliente corporativo" "Crea pedidos y consulta el estado de sus envíos."
        conductor = person "Conductor" "Registra entregas, fotos y posición desde la app móvil."
        operador = person "Operador de despacho" "Asigna rutas y supervisa la flota."

        ecommerce = softwareSystem "Plataformas e-commerce aliadas" "120 tiendas que integran pedidos y seguimiento por API." "Externo"
        sri = softwareSystem "SRI - Facturación electrónica" "Recepción y autorización de comprobantes electrónicos." "Externo"
        pagos = softwareSystem "Pasarela de pagos" "Procesa cobros a clientes corporativos." "Externo"
        mapas = softwareSystem "Proveedor de mapas y geocodificación" "Geocodifica direcciones y calcula rutas." "Externo"
        wms = softwareSystem "WMS Oracle on-premise" "Inventario de los 18 centros de distribución (centro de datos en Quito)." "Externo,SPOF"

        logiandes = softwareSystem "Plataforma logística LogiAndes" "Pedidos, seguimiento, rastreo de flota y facturación." {
            webapp = container "Aplicación web" "Portal de clientes y consola de despacho (SPA)." "React; Amazon S3 + CloudFront" "Web,Redundante"
            appmovil = container "App de conductores" "Registra entregas y posiciones; guarda eventos en cola local si no hay conexión." "Flutter (Android)" "Mobile"
            borde = container "Borde (API Gateway)" "Único punto expuesto: termina TLS, WAF OWASP CRS en bloqueo, limitación de tasa por IP (429) y exige token Bearer (401). Sale hacia la malla con mTLS y la identidad borde/gateway." "Nginx + ModSecurity v3 + OWASP CRS 4.25 LTS en Kubernetes (Tarea 6, ADR-0013)" "Infra,Borde"
            keycloak = container "Proveedor de identidad" "Realm logiandes: portal-clientes (código + PKCE), integraciones (credenciales de cliente); roles cliente-corporativo, despachador y auditor; emite JWT firmados (JWKS)." "Keycloak 26.8, fuera de la malla con NetworkPolicy (Tarea 6)" "Identidad"
            apiPedidos = container "Servicio de pedidos y orquestador de la SAGA" "API REST de pedidos (JWT validado por su proxy de Istio: firma, iss, aud, exp y rol); orquestador de la SAGA del pedido (estado en saga_pedido) y relevo del outbox con confirmación de publicación." "Python en Kubernetes (k3s) con sidecar Istio" "Redundante,Malla"
            apiIngesta = container "Servicio de ingesta de telemetría" "Recibe lotes de posiciones y eventos de entrega; responde 202 y publica en el bus." "Python/FastAPI en Docker; EC2 Auto Scaling (2 AZ)" "Redundante"
            bus = container "Bus de mensajería" "Exchanges logiandes.eventos y logiandes.comandos, colas de quórum por servicio, colas de reintento (5 s, 30 s, 2 min) y DLQ por dominio." "RabbitMQ 4.4, 3 nodos, TLS (ADR-0010)" "Queue,Redundante"
            credito = container "Servicio de crédito" "Reserva y libera (compensación) el cupo del cliente; responde con eventos vía outbox." "Python en Kubernetes (k3s) con sidecar Istio" "Redundante,Malla"
            despacho = container "Servicio de despacho" "Asigna un vehículo con cobertura o informa que no hay disponible." "Python en Kubernetes (k3s) con sidecar Istio" "Redundante,Malla"
            workerRastreo = container "Servicio de rastreo" "Consumidor idempotente: estado visible del envío y última posición." "Python en Kubernetes (k3s), 2 réplicas con sidecar Istio" "Redundante,Malla"
            facturacion = container "Servicio de facturación" "Consumidor idempotente de PedidoConfirmado: emite el comprobante con reintentos y DLQ; consulta interna de facturas solo para pedidos-api (AuthorizationPolicy)." "Python en Kubernetes (k3s), 2 réplicas con sidecar Istio" "Redundante,Malla"
            notificaciones = container "Servicio de notificaciones" "Consumidor idempotente: avisa al cliente de la confirmación o cancelación." "Python en Kubernetes (k3s) con sidecar Istio" "Redundante,Malla"
            conectorWms = container "Conector WMS" "Sincroniza inventario y estados con el WMS mediante reintentos." "Python en Docker; EC2 (1 instancia)" "SPOF"
            cache = container "Caché de última posición" "Última posición por vehículo y estado de pedidos; permite degradación elegante." "Amazon ElastiCache (Redis OSS), Multi-AZ" "Database,Redundante"
            dbTx = container "Base transaccional" "Una base por servicio (svc_pedidos, svc_credito, svc_despacho, svc_rastreo, svc_facturacion, svc_notificaciones) con outbox y mensajes_procesados." "PostgreSQL 16 + Patroni, 3 nodos, réplica síncrona por quórum (ADR-0006)" "Database,Redundante"
            dbRastreo = container "Base de rastreo" "Historial de posiciones particionado por día." "Amazon RDS for PostgreSQL Single-AZ + réplica en us-east-2" "Database,SPOF"
            objetos = container "Almacén de objetos" "Fotos de entrega, XML de comprobantes autorizados y respaldos." "Amazon S3 versionado + replicación a us-east-2" "Bucket,Redundante"
        }

        # Personas y sistemas externos
        cliente -> logiandes.webapp "Crea pedidos y consulta estado" "HTTPS"
        operador -> logiandes.webapp "Asigna rutas y supervisa la flota" "HTTPS"
        conductor -> logiandes.appmovil "Registra entregas, fotos y posición"
        ecommerce -> logiandes.borde "Crea pedidos y consulta seguimiento con su token" "HTTPS/JSON (API REST)"
        ecommerce -> logiandes.borde "Obtiene un token (credenciales de cliente)" "OIDC/HTTPS"

        # Borde e identidad (Tarea 6)
        logiandes.webapp -> logiandes.borde "Inicia sesión (código + PKCE) e invoca la API con el token" "HTTPS/JSON"
        logiandes.appmovil -> logiandes.borde "Envía lotes de posiciones y eventos de entrega" "HTTPS/JSON"
        logiandes.appmovil -> logiandes.objetos "Sube fotos de entrega (URL prefirmada)" "HTTPS"
        logiandes.borde -> logiandes.apiPedidos "Enruta /api/pedidos con el token del llamante" "HTTP sobre mTLS (identidad borde/gateway)"
        logiandes.borde -> logiandes.keycloak "Publica /realms/logiandes (OIDC); bloquea /admin" "HTTP interno (NetworkPolicy)"
        logiandes.borde -> logiandes.apiIngesta "Enruta /telemetria" "HTTP sobre mTLS"
        logiandes.apiPedidos -> logiandes.keycloak "Su proxy valida el JWT con las claves públicas (JWKS, vía istiod)" "HTTP interno"
        logiandes.apiPedidos -> logiandes.facturacion "Consulta las facturas de un pedido (única llamada permitida a facturación)" "HTTP sobre mTLS"
        logiandes.keycloak -> logiandes.dbTx "Realm, usuarios y sesiones (base keycloak)" "SQL/TLS"

        # Pedidos, SAGA y outbox (Tarea 5)
        logiandes.apiPedidos -> logiandes.dbTx "Escribe pedido, estado de la SAGA y outbox en una transacción" "SQL/TLS"
        logiandes.apiPedidos -> logiandes.bus "Publica eventos pedido.* y comandos (relevo con confirmación); consume respuestas de la SAGA" "AMQPS 5671"
        logiandes.apiPedidos -> logiandes.cache "Lee última posición y estado" "RESP/TLS"
        logiandes.apiPedidos -> mapas "Geocodifica direcciones y calcula rutas" "HTTPS/JSON"
        logiandes.apiPedidos -> pagos "Registra cobros" "HTTPS/JSON"
        logiandes.credito -> logiandes.bus "Consume ReservarCupo y LiberarCupo; publica credito.* (outbox)" "AMQPS 5671"
        logiandes.credito -> logiandes.dbTx "Cupos y reservas" "SQL/TLS"
        logiandes.despacho -> logiandes.bus "Consume AsignarVehiculo; publica despacho.* (outbox)" "AMQPS 5671"
        logiandes.despacho -> logiandes.dbTx "Vehículos y asignaciones" "SQL/TLS"

        # Consumidores idempotentes
        logiandes.workerRastreo -> logiandes.bus "Consume pedido.* y despacho.vehiculo-asignado" "AMQPS 5671"
        logiandes.workerRastreo -> logiandes.dbTx "Estado del envío y mensajes procesados" "SQL/TLS"
        logiandes.workerRastreo -> logiandes.cache "Actualiza última posición" "RESP/TLS"
        logiandes.workerRastreo -> logiandes.dbRastreo "Escribe historial de posiciones" "SQL/TLS"
        logiandes.facturacion -> logiandes.bus "Consume pedido.confirmado; reintentos con espera" "AMQPS 5671"
        logiandes.facturacion -> logiandes.dbTx "Facturas y mensajes procesados" "SQL/TLS"
        logiandes.facturacion -> sri "Envía comprobantes y consulta autorización" "HTTPS/SOAP"
        logiandes.facturacion -> logiandes.objetos "Archiva XML autorizado" "HTTPS"
        logiandes.notificaciones -> logiandes.bus "Consume pedido.confirmado y pedido.cancelado" "AMQPS 5671"
        logiandes.notificaciones -> logiandes.dbTx "Notificaciones y mensajes procesados" "SQL/TLS"

        # Telemetría
        logiandes.apiIngesta -> logiandes.bus "Publica eventos de flota" "AMQPS 5671"

        # Integración híbrida
        logiandes.conectorWms -> logiandes.dbTx "Lee y actualiza estados de despacho" "SQL/TLS"
        logiandes.conectorWms -> wms "Sincroniza inventario" "VPN IPsec site-to-site (2 túneles)"
    }

    views {
        systemContext logiandes "Contexto" {
            include *
            autoLayout tb
            title "LogiAndes - Diagrama de contexto (C4 nivel 1)"
            description "Usuarios y sistemas externos de la plataforma logística LogiAndes."
        }

        container logiandes "Contenedores" {
            include *
            autoLayout lr
            title "LogiAndes - Diagrama de contenedores (C4 nivel 2)"
            description "Borde verde continuo: componente redundante. Borde rojo discontinuo: punto único de falla. Caja redondeada: servicio en la malla Istio con mTLS estricto (Tarea 6)."
        }

        styles {
            element "Element" {
                color #ffffff
            }
            element "Person" {
                shape Person
                background #08427b
            }
            element "Software System" {
                background #1168bd
            }
            element "Externo" {
                background #8a8a8a
            }
            element "Container" {
                background #438dd5
            }
            element "Web" {
                shape WebBrowser
            }
            element "Mobile" {
                shape MobileDevicePortrait
            }
            element "Database" {
                shape Cylinder
            }
            element "Queue" {
                shape Pipe
            }
            element "Bucket" {
                shape Bucket
            }
            element "Borde" {
                background #8e24aa
            }
            element "Identidad" {
                background #f9a825
                color #000000
            }
            element "Malla" {
                shape RoundedBox
            }
            element "Redundante" {
                stroke #2e7d32
                strokeWidth 6
                border solid
            }
            element "SPOF" {
                stroke #c62828
                strokeWidth 6
                border dashed
            }
            relationship "Relationship" {
                color #555555
            }
        }
    }
}
