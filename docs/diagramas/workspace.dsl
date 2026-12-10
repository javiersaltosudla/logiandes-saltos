workspace "LogiAndes" "Plataforma logística LogiAndes - arquitectura objetivo (Tarea 1, actualizada en la Tarea 5)" {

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
            apiPedidos = container "Servicio de pedidos y orquestador de la SAGA" "API REST de pedidos y seguimiento; orquestador de la SAGA del pedido (estado en saga_pedido) y relevo del outbox con confirmación de publicación." "Python en Docker; EC2 (2 AZ)" "Redundante"
            apiIngesta = container "Servicio de ingesta de telemetría" "Recibe lotes de posiciones y eventos de entrega; responde 202 y publica en el bus." "Python/FastAPI en Docker; EC2 Auto Scaling (2 AZ)" "Redundante"
            bus = container "Bus de mensajería" "Exchanges logiandes.eventos y logiandes.comandos, colas de quórum por servicio, colas de reintento (5 s, 30 s, 2 min) y DLQ por dominio." "RabbitMQ 4.4, 3 nodos, TLS (ADR-0010)" "Queue,Redundante"
            credito = container "Servicio de crédito" "Reserva y libera (compensación) el cupo del cliente; responde con eventos vía outbox." "Python en Docker; EC2" "Redundante"
            despacho = container "Servicio de despacho" "Asigna un vehículo con cobertura o informa que no hay disponible." "Python en Docker; EC2" "Redundante"
            workerRastreo = container "Servicio de rastreo" "Consumidor idempotente: estado visible del envío y última posición." "Python en Docker; EC2 (2 réplicas)" "Redundante"
            facturacion = container "Servicio de facturación" "Consumidor idempotente de PedidoConfirmado: emite el comprobante con reintentos y DLQ." "Python en Docker; EC2 (2 réplicas)" "Redundante"
            notificaciones = container "Servicio de notificaciones" "Consumidor idempotente: avisa al cliente de la confirmación o cancelación." "Python en Docker; EC2" "Redundante"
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
        ecommerce -> logiandes.alb "Crea pedidos y consulta seguimiento" "HTTPS/JSON (API REST)"

        # Borde
        logiandes.webapp -> logiandes.alb "Invoca la API" "HTTPS/JSON"
        logiandes.appmovil -> logiandes.alb "Envía lotes de posiciones y eventos de entrega" "HTTPS/JSON"
        logiandes.appmovil -> logiandes.objetos "Sube fotos de entrega (URL prefirmada)" "HTTPS"
        logiandes.alb -> logiandes.apiPedidos "Enruta /pedidos y /track" "HTTPS"
        logiandes.alb -> logiandes.apiIngesta "Enruta /telemetria" "HTTPS"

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
