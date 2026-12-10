#!/usr/bin/env python3
"""Pruebas dirigidas de idempotencia y DLQ. Se ejecuta DENTRO del contenedor del orquestador
(credenciales de svc-pedidos, que solo puede publicar claves pedido.*):

  docker compose exec orquestador python scripts/inyectar.py duplicado --veces 5
  docker compose exec orquestador python scripts/inyectar.py venenoso --cantidad 2
  docker compose exec orquestador python scripts/inyectar.py limite

duplicado: vuelve a publicar N veces el ultimo PedidoConfirmado ya enviado, con el MISMO message_id
           -> facturacion, rastreo y notificaciones lo descartan (tabla duplicados), sin factura repetida.
venenoso:  publica PedidoConfirmado con version de esquema 99 y uno con JSON invalido
           -> cada consumidor lo rechaza sin reencolar -> DLX -> q.<dominio>.dlq (motivo rejected).
limite:    publica un PedidoCancelado que provoca un error inesperado en el consumidor
           -> se reencola en cada intento y la cola de quorum lo envia a la DLQ al superar el
              delivery-limit (motivo delivery_limit).
"""
import argparse
import json
import sys
import uuid

sys.path.insert(0, "/app")
from logiandes import db  # noqa: E402
from logiandes.bus import conectar, propiedades  # noqa: E402


def publicar(canal, clave, cuerpo, mid, tipo, version=1):
    canal.basic_publish("logiandes.eventos", clave, cuerpo, propiedades(mid, tipo, version, 0, "pruebas"), mandatory=True)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("modo", choices=["duplicado", "venenoso", "limite"])
    p.add_argument("--veces", type=int, default=5)
    p.add_argument("--cantidad", type=int, default=2)
    a = p.parse_args()

    conexion = conectar()
    canal = conexion.channel()
    canal.confirm_delivery()

    if a.modo == "duplicado":
        base = db.conectar()
        fila = base.execute("SELECT id, payload FROM outbox WHERE tipo = 'PedidoConfirmado' AND enviado_en IS NOT NULL "
                            "ORDER BY enviado_en DESC LIMIT 1").fetchone()
        if not fila:
            raise SystemExit("No hay PedidoConfirmado enviados todavia.")
        mid, sobre = fila
        for _ in range(a.veces):
            publicar(canal, "pedido.confirmado", json.dumps(sobre).encode(), mid, "PedidoConfirmado")
        print(f"Publicado {a.veces} veces el message_id {mid} (pedido {sobre['datos']['pedido_id']}).")

    elif a.modo == "venenoso":
        for _ in range(a.cantidad):
            mid = uuid.uuid4()
            sobre = {"id_evento": str(mid), "tipo": "PedidoConfirmado", "version": 99, "origen": "pruebas",
                     "correlacion": 0, "datos": {"pedido_id": 0}}
            publicar(canal, "pedido.confirmado", json.dumps(sobre).encode(), mid, "PedidoConfirmado", 99)
            print(f"Venenoso (version 99) message_id={mid}")
        mid = uuid.uuid4()
        publicar(canal, "pedido.confirmado", b"{esto no es JSON", mid, "PedidoConfirmado")
        print(f"Venenoso (JSON invalido) message_id={mid}")

    else:
        mid = uuid.uuid4()
        sobre = {"id_evento": str(mid), "tipo": "PedidoCancelado", "version": 1, "origen": "pruebas", "correlacion": 0,
                 "datos": {"pedido_id": 0, "cliente": "PRUEBA", "motivo": "prueba delivery-limit",
                           "compensado": False, "simular_error_inesperado": True}}
        publicar(canal, "pedido.cancelado", json.dumps(sobre).encode(), mid, "PedidoCancelado")
        print(f"Mensaje de prueba del delivery-limit message_id={mid}")
    conexion.close()


if __name__ == "__main__":
    main()
