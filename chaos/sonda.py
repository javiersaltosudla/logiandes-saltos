#!/usr/bin/env python3
"""Proyecto Final, Componente 4: sonda de los experimentos de resiliencia. Se ejecuta en app-1.

Envia pedidos a ritmo fijo (por defecto 5 por segundo) por el MISMO camino que un cliente: NLB del borde,
TLS, WAF, JWT, gateway, pedidos-api y PostgreSQL. Por cada intento guarda una fila CSV:
    t_epoch, ruta (POST o FACTURA), codigo HTTP (0 = sin respuesta), milisegundos, pedido_id
Con --factura, ademas de crear pedidos consulta GET /api/pedidos/{id}/factura de un pedido anterior (la
unica llamada sincrona entre servicios: pedidos-api -> facturacion-consulta), para el experimento de latencia.
Con eso chaos/analizar.py mide la interrupcion vista por el cliente (RTO observado) y
chaos/verificar-pedidos.sh comprueba que ningun pedido confirmado con 201 se perdio (RPO de negocio).
Solo biblioteca estandar de Python. El secreto del cliente llega por la entrada estandar.
Uso:  sonda.py --experimento nodo --duracion 600 --salida /opt/logiandes-carga/resultados/x.csv < secreto
"""
import argparse, csv, json, random, ssl, sys, threading, time, urllib.error, urllib.parse, urllib.request

API = "https://api.logiandes.local:30443/api/pedidos"
AUTH = "https://auth.logiandes.local:30443/realms/logiandes/protocol/openid-connect/token"
CTX = ssl.create_default_context(cafile="/opt/logiandes-carga/ca.crt")


class Token:
    def __init__(self, secreto):
        self.secreto, self.valor, self.vence, self.cerrojo = secreto, None, 0.0, threading.Lock()

    def obtener(self):
        with self.cerrojo:
            if self.valor and time.time() < self.vence - 30:
                return self.valor
            datos = urllib.parse.urlencode({"grant_type": "client_credentials", "client_id": "integracion-farmasur",
                                            "client_secret": self.secreto}).encode()
            try:
                with urllib.request.urlopen(urllib.request.Request(AUTH, data=datos), timeout=5, context=CTX) as r:
                    j = json.load(r)
                self.valor, self.vence = j["access_token"], time.time() + j["expires_in"]
            except Exception:
                pass          # se reintenta en el siguiente pedido; si vence, el pedido cuenta como falla
            return self.valor if time.time() < self.vence else None


CONFIRMADOS = []


def consultar_factura(token, experimento, escritor, cerrojo):
    t0, codigo = time.time(), 0
    tk = token.obtener()
    if tk and len(CONFIRMADOS) > 50:
        pedido = CONFIRMADOS[-50]           # uno de hace ~10 s: ya debe tener factura
        req = urllib.request.Request(f"{API}/{pedido}/factura", headers={
            "Authorization": f"Bearer {tk}", "X-Prueba": f"PF-{experimento}"})
        try:
            with urllib.request.urlopen(req, timeout=10, context=CTX) as r:
                codigo = r.status
        except urllib.error.HTTPError as e:
            codigo = e.code
        except Exception:
            codigo = 0
        with cerrojo:
            escritor.writerow([f"{t0:.3f}", "FACTURA", codigo, round((time.time() - t0) * 1000, 1), pedido])


def enviar(token, experimento, escritor, cerrojo):
    t0 = time.time()
    codigo, pedido = 0, ""
    tk = token.obtener()
    if tk:
        cuerpo = json.dumps({"cliente": f"CLI-{random.randint(1, 500):04d}", "destino": "Quito",
                             "total": round(random.uniform(10, 500), 2)}).encode()
        req = urllib.request.Request(API, data=cuerpo, method="POST", headers={
            "Authorization": f"Bearer {tk}", "Content-Type": "application/json", "X-Prueba": f"PF-{experimento}"})
        try:
            with urllib.request.urlopen(req, timeout=10, context=CTX) as r:
                codigo = r.status
                if codigo == 201:
                    pedido = json.load(r).get("pedido_id", "")
                    CONFIRMADOS.append(pedido)
        except urllib.error.HTTPError as e:
            codigo = e.code
        except Exception:
            codigo = 0
    else:
        codigo = -1           # sin token: Keycloak no respondio
    with cerrojo:
        escritor.writerow([f"{t0:.3f}", "POST", codigo, round((time.time() - t0) * 1000, 1), pedido])


def main():
    a = argparse.ArgumentParser()
    a.add_argument("--experimento", required=True)
    a.add_argument("--duracion", type=int, default=600)
    a.add_argument("--tasa", type=float, default=5.0)
    a.add_argument("--salida", required=True)
    a.add_argument("--factura", action="store_true", help="consultar tambien facturas (1 por segundo)")
    o = a.parse_args()
    token = Token(sys.stdin.readline().strip())
    cerrojo = threading.Lock()
    with open(o.salida, "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["t_epoch", "ruta", "codigo", "ms", "pedido_id"])
        fin, paso, siguiente, n = time.time() + o.duracion, 1.0 / o.tasa, time.time(), 0
        while time.time() < fin:
            threading.Thread(target=enviar, args=(token, o.experimento, w, cerrojo), daemon=True).start()
            n += 1
            if o.factura and n % max(1, int(o.tasa)) == 0:
                threading.Thread(target=consultar_factura, args=(token, o.experimento, w, cerrojo), daemon=True).start()
            siguiente += paso
            time.sleep(max(0.0, siguiente - time.time()))
            f.flush()
        time.sleep(11)        # deja terminar las solicitudes en vuelo (timeout 10 s)


if __name__ == "__main__":
    main()
