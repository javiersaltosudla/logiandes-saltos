"""Configuracion por variables de entorno (las define compose/docker-compose.yml y el archivo .env)."""
import os
import ssl

import pika


def env(nombre, defecto=None):
    valor = os.environ.get(nombre, defecto)
    if valor is None:
        raise SystemExit(f"Falta la variable de entorno {nombre}")
    return valor


SERVICIO = env("SERVICIO", "pedidos")


def conninfo_pg():
    """Cadena de conexion a la base del servicio a traves del HAProxy (puerto 5432 = primario)."""
    return (f"host={env('PG_HOST', '10.0.21.10')} port={env('PG_PORT', '5432')} "
            f"dbname={env('PG_DB')} user={env('PG_USER')} password={env('PG_PASSWORD')} "
            f"sslmode={env('PG_SSLMODE', 'verify-ca')} sslrootcert={env('PG_SSLROOTCERT', '/certs/ca.crt')} "
            f"application_name={SERVICIO} connect_timeout=5")


def parametros_amqp():
    """Una entrada por nodo del cluster; pika prueba en orden y el orden se rota en cada reconexion."""
    contexto = ssl.create_default_context(cafile=env("MQ_CA", "/certs/ca.crt"))
    contexto.minimum_version = ssl.TLSVersion.TLSv1_2
    credenciales = pika.PlainCredentials(env("MQ_USER"), env("MQ_PASSWORD"))
    parametros = []
    for host in env("MQ_HOSTS", "10.0.21.40,10.0.22.40,10.0.21.41").split(","):
        host = host.strip()
        parametros.append(pika.ConnectionParameters(
            host=host, port=int(env("MQ_PORT", "5671")), virtual_host=env("MQ_VHOST", "logiandes"),
            credentials=credenciales,
            ssl_options=pika.SSLOptions(contexto, server_hostname=host),
            heartbeat=30, blocked_connection_timeout=60, connection_attempts=1, socket_timeout=10,
            client_properties={"connection_name": f"{SERVICIO}@{os.uname().nodename}"}))
    return parametros
