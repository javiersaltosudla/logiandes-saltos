#!/usr/bin/env python3
"""Trafico LEGITIMO hacia el borde para el ajuste del WAF (Paso 1).

Envia pedidos reales con direcciones y observaciones escritas como las escriben los clientes
(apostrofes, punto y coma, guiones dobles, numerales, signos de dolar, etiquetas HTML copiadas de
una tienda en linea). Con el WAF en DetectionOnly nada se bloquea, pero el registro de auditoria
muestra que reglas del CRS se activarian: esos son los falsos positivos a ajustar. Con el WAF en
On, despues de las exclusiones, la misma ejecucion debe terminar sin ningun 403.

Uso:  TOKEN=$(...) python3 k8s/pruebas/trafico-legitimo.py [cantidad]      (con el tunel abierto)
"""
import json
import os
import random
import ssl
import sys
import time
import urllib.error
import urllib.request
from collections import Counter

RAIZ = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
API = "https://api.logiandes.local:8443/api"
CONTEXTO = ssl.create_default_context(cafile=os.path.join(RAIZ, "data", "tls", "ca.crt"))
TOKEN = os.environ.get("TOKEN") or sys.exit("Defina TOKEN (token de integracion-farmasur)")

DIRECCIONES = [
    "Av. 6 de Diciembre N34-120 y Portugal, edificio 'Torres del Norte', piso 3",
    "Calle Juan León Mera #12-45 -- entregar en recepción",
    "Mz. 12 Villa 3 & Calle 5ta. (frente a la 'Farmacia Cruz Azul')",
    "Km 10 1/2 vía a Daule, Bodega 4; portón #2",
    "Av. Amazonas y Naciones Unidas, Edif. 'La Previsora' Of. 1002",
    "Cdla. Kennedy Norte, Av. Francisco de Orellana 234 / Torre B",
    "Sector La Carolina: calle Iñaquito E3-27 y Av. República",
    "Pasaje O'Leary N5-60 y Av. 10 de Agosto",
    "Calle Bolívar 3-41 entre Borrero y Hermano Miguel, Cuenca",
    "Urb. Los Ceibos, Calle 4ta #210; casa esquinera",
]
OBSERVACIONES = [
    "Si no hay nadie, dejar el paquete con el guardia; su nombre es Carlos",
    "Llamar al 0991234567 antes de llegar -- el timbre no funciona",
    "Cobrar $25.50 en efectivo; tener cambio de $20",
    "Ventana de entrega: 10:00-12:00; si se demora > 30 min avisar",
    "Paquete frágil, NO voltear. Ref: pedido #A-2045 de la tienda",
    "<b>Frágil</b> - manejar con cuidado (nota copiada de la tienda en línea)",
    "Entregar a 'Ma. José' o a su asistente; no dejar en el piso",
    "Contacto: compras@farmasur.ec / ext. 204",
    "Dejar en la bodega 4 & avisar por WhatsApp; horario de 08h00 a 17h00",
    "Cliente pide factura a nombre de Distribuidora Andes S.A.; RUC en el sistema",
    "Edificio con control de acceso: decir 'entrega LogiAndes' en garita",
    "Por favor select the side door (instrucción del cliente en inglés)",
]
CIUDADES = ["Quito", "Guayaquil", "Cuenca", "Ambato", "Manta", "Loja"]


def llamar(metodo, ruta, cuerpo=None):
    datos = json.dumps(cuerpo, ensure_ascii=False).encode() if cuerpo is not None else None
    req = urllib.request.Request(API + ruta, data=datos, method=metodo, headers={
        "Authorization": f"Bearer {TOKEN}", "Content-Type": "application/json; charset=utf-8"})
    try:
        with urllib.request.urlopen(req, context=CONTEXTO, timeout=10) as r:
            return r.status, json.loads(r.read() or b"{}")
    except urllib.error.HTTPError as e:
        return e.code, {}


def main():
    cantidad = int(sys.argv[1]) if len(sys.argv) > 1 else 60
    estados, creados = Counter(), []
    random.seed(2026)
    for i in range(cantidad):
        cuerpo = {"cliente": f"CLI-{random.randint(1, 400):04d}", "destino": random.choice(CIUDADES),
                  "total": round(random.uniform(15, 900), 2),
                  "direccion": DIRECCIONES[i % len(DIRECCIONES)],
                  "observaciones": OBSERVACIONES[i % len(OBSERVACIONES)]}
        codigo, r = llamar("POST", "/pedidos", cuerpo)
        estados[f"POST {codigo}"] += 1
        if codigo == 201:
            creados.append(r["pedido_id"])
        time.sleep(0.15)  # por debajo de 10 solicitudes/s: el trafico legitimo no debe recibir 429
    for pid in creados[:20]:
        estados[f"GET {llamar('GET', f'/pedidos/{pid}')[0]}"] += 1
        time.sleep(0.15)
    for pid in creados[:5]:
        estados[f"GET factura {llamar('GET', f'/pedidos/{pid}/factura')[0]}"] += 1
        time.sleep(0.15)
    print("Resultado por metodo y codigo HTTP:")
    for k, v in sorted(estados.items()):
        print(f"  {k:<18} {v}")
    print("Pedidos creados:", len(creados), "(ejemplo:", creados[:3], ")")


if __name__ == "__main__":
    main()
