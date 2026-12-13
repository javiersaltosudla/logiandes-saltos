#!/usr/bin/env python3
"""Analiza el registro de auditoria de ModSecurity (formato JSON) que el gateway escribe en stdout.

Uso:  kubectl -n borde logs deploy/gateway -c nginx --since=15m > k8s/evidencias/waf-deteccion.log
      python3 k8s/scripts/analizar-waf.py k8s/evidencias/waf-deteccion.log [--bloqueo-pl 1]

Muestra, por regla del CRS: cuantas veces se activo, su nivel de paranoia, en que ruta y en que
campo. Con trafico LEGITIMO, cada regla de nivel <= paranoia de bloqueo que aparezca es un falso
positivo: el script propone una exclusion acotada (una regla, un campo, una ruta) para pegar en
k8s/borde/REQUEST-900-EXCLUSION-RULES-BEFORE-CRS.conf despues de revisarla. Las reglas de nivel
mayor (solo deteccion) se listan aparte: sirven para decidir el nivel de paranoia (ADR-0013).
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

    trans, codigos, reglas = 0, Counter(), defaultdict(lambda: {"n": 0, "msg": "", "pl": "?", "campos": Counter(), "rutas": Counter(), "dato": ""})
    for t in leer(a.registro):
        trans += 1
        codigos[t.get("response", {}).get("http_code")] += 1
        ruta = urlsplit(t.get("request", {}).get("uri", "")).path
        for m in t.get("messages", []):
            d = m.get("details", {})
            rid = d.get("ruleId", "")
            if not rid or IGNORAR.match(rid):
                continue
            r = reglas[rid]
            r["n"] += 1
            r["msg"] = m.get("message", "")[:70]
            pl = [x.split("/")[1] for x in d.get("tags", []) if x.startswith("paranoia-level/")]
            r["pl"] = pl[0] if pl else "?"
            campo = re.search(r"(?:within|at) ([A-Z_]+(?::[^ :]+)?)", d.get("data", "") + " " + d.get("match", ""))
            r["campos"][campo.group(1) if campo else "?"] += 1
            r["rutas"][f'{t.get("request", {}).get("method", "?")} {ruta}'] += 1
            r["dato"] = r["dato"] or d.get("data", "")[:90]

    print(f"Transacciones en el registro de auditoria: {trans}  (codigos HTTP: {dict(codigos)})\n")
    if not reglas:
        print("Ninguna regla del CRS se activo.")
        return
    print(f"{'Regla':<8} {'PL':<3} {'Veces':>5}  {'Mensaje':<70}  Campo(s) / Ruta(s)")
    for rid, r in sorted(reglas.items(), key=lambda x: (x[1]["pl"], -x[1]["n"])):
        print(f"{rid:<8} {r['pl']:<3} {r['n']:>5}  {r['msg']:<70}  {dict(r['campos'])} {dict(r['rutas'])}")
        print(f"{'':<19}dato: {r['dato']}")

    print(f"\n# Exclusiones propuestas (solo reglas de nivel <= {a.bloqueo_pl}; REVISE cada una antes de aplicarla)")
    n = 1000
    for rid, r in sorted(reglas.items()):
        if not r["pl"].isdigit() or int(r["pl"]) > a.bloqueo_pl:
            continue
        for ruta_m in r["rutas"]:
            ruta = ruta_m.split(" ", 1)[1]
            for campo in r["campos"]:
                if campo == "?":
                    print(f"# {rid}: no se pudo identificar el campo; revise el registro a mano")
                    continue
                n += 1
                print(f'SecRule REQUEST_FILENAME "@streq {ruta}" '
                      f'"id:{n},phase:1,pass,nolog,ctl:ruleRemoveTargetById={rid};{campo}"')
    altos = [rid for rid, r in reglas.items() if r["pl"].isdigit() and int(r["pl"]) > a.bloqueo_pl]
    if altos:
        print(f"\n# Reglas de nivel > {a.bloqueo_pl} (solo deteccion, no bloquean): {', '.join(sorted(altos))}")
        print("# Si se subiera el nivel de paranoia de bloqueo, estas reglas tambien bloquearian trafico legitimo.")


if __name__ == "__main__":
    main()
