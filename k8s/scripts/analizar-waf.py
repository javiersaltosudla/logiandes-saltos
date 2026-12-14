#!/usr/bin/env python3
"""Analiza el registro de auditoria de ModSecurity (formato JSON) que el gateway escribe en stdout.

Uso:  kubectl -n borde logs deploy/gateway -c nginx --since=15m > k8s/evidencias/waf-deteccion.log
      python3 k8s/scripts/analizar-waf.py k8s/evidencias/waf-deteccion.log [--bloqueo-pl 1]

Muestra, por regla del CRS: cuantas veces se activo, su nivel de paranoia, en que ruta y en que
campo. Con trafico LEGITIMO, cada regla de nivel <= paranoia de bloqueo que aparezca es un falso
positivo: el script propone una exclusion acotada (una regla, un campo, una ruta) para pegar en
k8s/borde/REQUEST-900-EXCLUSION-RULES-BEFORE-CRS.conf despues de revisarla. Las reglas de nivel
mayor (solo deteccion) se listan aparte: sirven para decidir el nivel de paranoia (ADR-0013).

Las solicitudes marcadas con la cabecera X-Prueba son ataques de control o pruebas de seguridad:
se muestran en la tabla (columna "Prueba"), pero NUNCA generan propuestas de exclusion, porque
excluir una regla que detecto un ataque real desactivaria la proteccion.
"""
import argparse
import json
import re
from collections import Counter, defaultdict
from urllib.parse import urlsplit

IGNORAR = re.compile(r"^(949|959|980)\d{3}$")  # evaluacion de puntaje y correlacion, no son detecciones


def leer(ruta):
    with open(ruta, encoding="utf-8", errors="replace") as f:
        for linea in f:
            i = linea.find('{"transaction"')
            if i < 0:
                continue
            try:
                yield json.loads(linea[i:])["transaction"]
            except (json.JSONDecodeError, KeyError):
                continue


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("registro")
    ap.add_argument("--bloqueo-pl", type=int, default=1)
    a = ap.parse_args()

    trans, codigos, reglas = 0, Counter(), defaultdict(lambda: {"n": 0, "prueba": 0, "msg": "", "pl": "?", "campos": Counter(),
                                                     "rutas": Counter(), "legitimo": Counter(), "dato": ""})
    for t in leer(a.registro):
        trans += 1
        codigos[t.get("response", {}).get("http_code")] += 1
        ruta = urlsplit(t.get("request", {}).get("uri", "")).path
        cabeceras = {k.lower(): v for k, v in (t.get("request", {}).get("headers") or {}).items()}
        prueba = "x-prueba" in cabeceras
        for m in t.get("messages", []):
            d = m.get("details", {})
            rid = d.get("ruleId", "")
            if not rid or IGNORAR.match(rid):
                continue
            r = reglas[rid]
            r["n"] += 1
            if prueba:
                r["prueba"] += 1
            r["msg"] = m.get("message", "")[:70]
            pl = [x.split("/")[1] for x in d.get("tags", []) if x.startswith("paranoia-level/")]
            r["pl"] = pl[0] if pl else "?"
            texto = d.get("data", "") + " " + d.get("match", "")
            campo = (re.search(r"(?:within|at) (?:MATCHED_VARS:)?([A-Z_]+(?::[^ :]+)?)", texto)
                     or re.search(r"against variable `([A-Z_]+(?::[^`' ]+)?)'", texto))
            campo = campo.group(1) if campo else "?"
            metodo_ruta = f'{t.get("request", {}).get("method", "?")} {ruta}'
            r["campos"][campo] += 1
            r["rutas"][metodo_ruta] += 1
            if not prueba:  # solo el trafico legitimo genera propuestas de exclusion
                r["legitimo"][(metodo_ruta, campo)] += 1
            r["dato"] = r["dato"] or d.get("data", "")[:90]

    print(f"Transacciones en el registro de auditoria: {trans}  (codigos HTTP: {dict(codigos)})\n")
    if not reglas:
        print("Ninguna regla del CRS se activo.")
        return
    print(f"{'Regla':<8} {'PL':<3} {'Veces':>5} {'Prueba':>6}  {'Mensaje':<70}  Campo(s) / Ruta(s)")
    for rid, r in sorted(reglas.items(), key=lambda x: (x[1]["pl"], -x[1]["n"])):
        print(f"{rid:<8} {r['pl']:<3} {r['n']:>5} {r['prueba']:>6}  {r['msg']:<70}  {dict(r['campos'])} {dict(r['rutas'])}")
        print(f"{'':<26}dato: {r['dato']}")
    if any(r["prueba"] for r in reglas.values()):
        print("\n(Prueba = activaciones en solicitudes con X-Prueba: ataques de control; no generan exclusiones)")

    print(f"\n# Exclusiones propuestas: solo trafico legitimo y reglas de nivel <= {a.bloqueo_pl}. REVISE cada una.")
    n, propuestas = 1000, 0
    for rid, r in sorted(reglas.items()):
        if not r["pl"].isdigit() or int(r["pl"]) > a.bloqueo_pl:
            continue
        for (metodo_ruta, campo) in sorted(r["legitimo"]):
            ruta = metodo_ruta.split(" ", 1)[1]
            if campo == "?":
                print(f"# {rid} en {ruta}: no se pudo identificar el campo; revise el registro a mano")
                continue
            n += 1
            propuestas += 1
            print(f'SecRule REQUEST_FILENAME "@streq {ruta}" '
                  f'"id:{n},phase:1,pass,nolog,ctl:ruleRemoveTargetById={rid};{campo}"')
    if not propuestas:
        print("# (ninguna: el trafico legitimo no activo reglas que bloquearian)")
    altos = sorted(rid for rid, r in reglas.items()
                   if r["pl"].isdigit() and int(r["pl"]) > a.bloqueo_pl and r["legitimo"])
    if altos:
        print(f"\n# Reglas de nivel > {a.bloqueo_pl} activadas por trafico legitimo (solo deteccion): {', '.join(altos)}")
        print("# Si se subiera el nivel de paranoia de bloqueo, estas reglas tambien bloquearian trafico legitimo.")

if __name__ == "__main__":
    main()
