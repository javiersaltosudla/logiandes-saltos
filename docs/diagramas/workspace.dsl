workspace "LogiAndes" "Plataforma logística LogiAndes - línea base de arquitectura (Tarea 1)" {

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
            alb = container "Balanceador de aplicaciones" "Termina TLS, filtra con WAF, enruta y retira réplicas no saludables." "AWS ALB + AWS WAF (2 AZ)" "Infra,Redundante"
            apiPedidos = container "Servicio de pedidos y seguimiento" "API REST de pedidos, estado y seguimiento; sin estado." "Python/FastAPI en Docker; EC2 Auto Scaling (2 AZ)" "Redundante"
            apiIngesta = container "Servicio de ingesta de telemetría" "Recibe lotes de posiciones y eventos de entrega; responde 202 y publica en cola." "Python/FastAPI en Docker; EC2 Auto Scaling (2 AZ)" "Redundante"
            colaEventos = container "Cola de eventos de flota" "Absorbe ráfagas de reconexión (backpressure); cola de mensajes fallidos (DLQ)." "Amazon SQS + DLQ" "Queue,Redundante"
            workerRastreo = container "Procesador de rastreo" "Consume eventos, actualiza la última posición y escribe el historial." "Python en Docker; EC2 Auto Scaling (2 AZ)" "Redundante"
            colaFacturas = container "Cola de comprobantes" "Desacopla la emisión de comprobantes de la disponibilidad del SRI." "Amazon SQS + DLQ" "Queue,Redundante"
            facturacion = container "Servicio de facturación" "Genera, firma y envía comprobantes al SRI de forma asíncrona e idempotente." "Python en Docker; EC2 Auto Scaling (2 AZ)" "Redundante"
            conectorWms = container "Conector WMS" "Sincroniza inventario y estados con el WMS mediante reintentos." "Python en Docker; EC2 (1 instancia)" "SPOF"
            cache = container "Caché de última posición" "Última posición por vehículo y estado de pedidos; permite degradación elegante." "Amazon ElastiCache (Redis OSS), Multi-AZ" "Database,Redundante"
            dbTx = container "Base transaccional" "Pedidos, clientes y comprobantes (tabla outbox)." "Amazon RDS for PostgreSQL Multi-AZ + réplica en us-east-2" "Database,Redundante"
            dbRastreo = container "Base de rastreo" "Historial de posiciones particionado por día." "Amazon RDS for PostgreSQL Single-AZ + réplica en us-east-2" "Database,SPOF"
            objetos = container "Almacén de objetos" "Fotos de entrega, XML de comprobantes autorizados y respaldos." "Amazon S3 versionado + replicación a us-east-2" "Bucket,Redundante"
        }

        # Personas y sistemas externos
        cliente -> logiandes.webapp "Crea pedidos y consulta estado" "HTTPS"
        operador -> logiandes.webapp "Asigna rutas y supervisa la flota" "HTTPS"
        conductor -> logiandes.appmovil "Registra entregas, fotos y posición"
        ecommerce -> logiandes.alb "Crea pedidos y consulta seguimiento" "HTTPS/JSON (API REST)"

        # Borde
        logiandes.webapp -> logiandes.alb "Invoca la API" "HTTPS/JSON"
        logiandes.appmovil -> logiandes.alb "Envía lotes de posiciones y eventos de entrega" "HTTPS/JSON"
        logiandes.appmovil -> logiandes.objetos "Sube fotos de entrega (URL prefirmada)" "HTTPS"
        logiandes.alb -> logiandes.apiPedidos "Enruta /pedidos y /track" "HTTPS"
        logiandes.alb -> logiandes.apiIngesta "Enruta /telemetria" "HTTPS"

        # Pedidos y seguimiento
        logiandes.apiPedidos -> logiandes.dbTx "Lee y escribe pedidos; registra solicitud de comprobante (outbox)" "SQL/TLS"
        logiandes.apiPedidos -> logiandes.cache "Lee última posición y estado" "RESP/TLS"
        logiandes.apiPedidos -> logiandes.colaFacturas "Publica solicitud de comprobante" "HTTPS (API de SQS)"
        logiandes.apiPedidos -> mapas "Geocodifica direcciones y calcula rutas" "HTTPS/JSON"
        logiandes.apiPedidos -> pagos "Registra cobros" "HTTPS/JSON"

        # Rastreo
        logiandes.apiIngesta -> logiandes.colaEventos "Publica eventos de flota" "HTTPS (API de SQS)"
        logiandes.workerRastreo -> logiandes.colaEventos "Consume eventos" "HTTPS (API de SQS)"
        logiandes.workerRastreo -> logiandes.dbRastreo "Escribe historial de posiciones" "SQL/TLS"
        logiandes.workerRastreo -> logiandes.cache "Actualiza última posición" "RESP/TLS"
        logiandes.workerRastreo -> logiandes.dbTx "Actualiza estado de entrega" "SQL/TLS"

        # Facturación
        logiandes.facturacion -> logiandes.colaFacturas "Consume solicitudes de comprobante" "HTTPS (API de SQS)"
        logiandes.facturacion -> sri "Envía comprobantes y consulta autorización" "HTTPS/SOAP"
        logiandes.facturacion -> logiandes.dbTx "Registra estado del comprobante" "SQL/TLS"
        logiandes.facturacion -> logiandes.objetos "Archiva XML autorizado" "HTTPS"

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
            description "Borde verde continuo: componente redundante. Borde rojo discontinuo: punto único de falla que permanece."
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
