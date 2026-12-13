#!/usr/bin/env python3
"""Flujo de codigo de autorizacion con PKCE (S256) para el cliente publico portal-clientes (Paso 3).

1. Genera code_verifier (aleatorio) y code_challenge = BASE64URL(SHA256(code_verifier)).
2. Imprime la URL de autorizacion: abrala en el navegador de Windows e inicie sesion con
   cliente1, despachador1 o auditor1 (contrasenas en ~/.logiandes-servicios.env).
3. Keycloak redirige a http://localhost:8765/callback?code=...; este script recibe el codigo.
4. Canjea el codigo + code_verifier por los tokens y muestra los claims del access token.
Sin el code_verifier correcto, el canje falla (eso es lo que protege PKCE si roban el codigo).
Uso:  python3 k8s/scripts/pkce.py           canje valido (con el code_verifier correcto)
      python3 k8s/scripts/pkce.py --falso   canje con un code_verifier falso: Keycloak lo rechaza
(con el tunel abierto). Cada ejecucion pide un inicio de sesion nuevo: el codigo es de un solo uso.
"""
import base64
import hashlib
import json
import os
import secrets
import ssl
import sys
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, HTTPServer

RAIZ = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CA = os.path.join(RAIZ, "data", "tls", "ca.crt")
BASE = "https://auth.logiandes.local:8443/realms/logiandes/protocol/openid-connect"
CLIENTE, REDIRECCION = "portal-clientes", "http://localhost:8765/callback"

verificador = secrets.token_urlsafe(64)
desafio = base64.urlsafe_b64encode(hashlib.sha256(verificador.encode()).digest()).rstrip(b"=").decode()
estado = secrets.token_urlsafe(16)
url = BASE + "/auth?" + urllib.parse.urlencode({
    "client_id": CLIENTE, "response_type": "code", "scope": "openid", "redirect_uri": REDIRECCION,
    "state": estado, "code_challenge": desafio, "code_challenge_method": "S256"})
print("code_challenge (S256):", desafio)
print("\nAbra esta URL en el navegador (ventana privada) e inicie sesion:\n\n" + url + "\n")

recibido = {}


class Retorno(BaseHTTPRequestHandler):
    def do_GET(self):
        q = urllib.parse.parse_qs(urllib.parse.urlparse(self.path).query)
        recibido.update({k: v[0] for k, v in q.items()})
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.end_headers()
        self.wfile.write("<h3>Codigo recibido. Puede cerrar esta ventana.</h3>".encode())

    def log_message(self, *a):
        pass


HTTPServer(("127.0.0.1", 8765), Retorno).handle_request()
if recibido.get("state") != estado or "code" not in recibido:
    sys.exit(f"Respuesta inesperada de Keycloak: {recibido}")
print("Codigo de un solo uso recibido:", recibido["code"][:16] + "...")

contexto = ssl.create_default_context(cafile=CA)


def canjear(verif):
    datos = urllib.parse.urlencode({"grant_type": "authorization_code", "client_id": CLIENTE, "code": recibido["code"],
                                    "redirect_uri": REDIRECCION, "code_verifier": verif}).encode()
    try:
        with urllib.request.urlopen(urllib.request.Request(BASE + "/token", data=datos), context=contexto) as r:
            return r.status, json.loads(r.read())
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")


if "--falso" in sys.argv:
    # Simula a un atacante que robo el codigo pero no tiene el code_verifier: Keycloak rechaza el canje.
    codigo, resp = canjear("verificador-falso-" + secrets.token_urlsafe(32))
    print(f"\nCanje con code_verifier FALSO -> HTTP {codigo}: {resp.get('error')} ({resp.get('error_description')})")
    sys.exit(0)

codigo, resp = canjear(verificador)
print(f"Canje con el code_verifier correcto -> HTTP {codigo}")
if codigo != 200:
    sys.exit(f"Canje rechazado: {resp}")
p = resp["access_token"].split(".")[1]
p += "=" * (-len(p) % 4)
c = json.loads(base64.urlsafe_b64decode(p))
print(json.dumps({k: c.get(k) for k in ("iss", "aud", "azp", "preferred_username", "exp", "iat")}
                 | {"roles": c.get("realm_access", {}).get("roles")}, indent=2, ensure_ascii=False))
with open(os.path.expanduser("~/.logiandes-token-usuario"), "w", opener=lambda a, f: os.open(a, f, 0o600)) as f:
    f.write(resp["access_token"])
print("\nAccess token guardado en ~/.logiandes-token-usuario (permisos 600, vence en minutos).")
