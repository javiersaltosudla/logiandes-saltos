#!/usr/bin/env python3
"""Proyecto Final, Componente 6: costo por hora, por mes y por cada 1000 pedidos (Tabla FinOps).

Lee finops/precios-us-east-1.toml (precios con fuente y fecha) y finops/inventario-pf.toml, y calcula:
  - costo fijo por hora del entorno (instancias, discos, NAT, IPv4, NLB y ALB);
  - para cada escenario de carga (pedidos por segundo MEDIDOS en las pruebas): costo por hora y costo por
    cada 1000 pedidos = costo por hora / (pedidos por hora / 1000);
  - el efecto de dos recomendaciones calculables: retirar lo legado (app-2 y ALB de la Tarea 2) y apagar
    el entorno de desarrollo fuera de horario (12 h x 5 dias = 60 de 168 horas por semana);
  - el costo variable del NAT se informa aparte (depende de los GB que salen a Internet).
Uso:  finops/costos.py --escenario "Capacidad minima (noche)=5" --escenario "Carga media=50" \
                       --escenario "Pico 3x=150" [--csv finops/evidencias/costos.csv]
Los valores de pedidos/s deben salir de load/resultados/*-resumen.txt (tasa_lograda_rps).
"""
import argparse, csv, os, tomllib

AQUI = os.path.dirname(os.path.abspath(__file__))


def cargar(nombre):
    with open(os.path.join(AQUI, nombre), "rb") as f:
        return tomllib.load(f)


def costo_hora(inv, pr, sin_legado=False):
    p, o = pr["instancia_hora"], pr["otros"]
    filas = []
    for i in inv["instancia"]:
        if sin_legado and i.get("retirable"):
            continue
        h = p[i["tipo"]] * i["cantidad"]
        disco = i["disco_gb"] * i["cantidad"] * o["ebs_gp3_gb_mes"] / pr["horas_mes"]
        filas.append((i["nombre"], i["tipo"], i["cantidad"], h, disco, i["capa"]))
    r = inv["red"]
    ipv4 = r["ipv4_publicas"] - (2 if sin_legado and r.get("alb_retirable") else 0)
    red = {"NAT Gateway (hora)": r["nat_gateways"] * o["nat_gateway_hora"],
           "IPv4 publicas": ipv4 * o["ipv4_publica_hora"],
           "NLB del borde": r["nlb"] * (o["nlb_hora"] + r["nlb_nlcu"] * o["nlb_nlcu_hora"])}
    if not (sin_legado and r.get("alb_retirable")):
        red["ALB de la Tarea 2"] = r["alb"] * (o["alb_hora"] + r["alb_lcu"] * o["alb_lcu_hora"])
    total = sum(f[3] + f[4] for f in filas) + sum(red.values())
    discos = sum(f[4] for f in filas)
    return total, filas, red, discos


def main():
    a = argparse.ArgumentParser()
    a.add_argument("--escenario", action="append", default=[],
                   help='"Nombre=pedidos_por_segundo[:vCPU solicitadas por los pods de LogiAndes]"')
    a.add_argument("--vcpu-cluster", type=float, default=6.0, help="vCPU de los nodos k3s (3 x 2)")
    a.add_argument("--csv")
    o = a.parse_args()
    esc = []
    for e in o.escenario:
        nombre, valor = e.split("=", 1)
        rps, _, vcpu = valor.partition(":")
        esc.append((nombre, float(rps), float(vcpu) if vcpu else None))
    esc = esc or [("Capacidad minima (noche)", 5.0, None), ("Carga media", 50.0, None), ("Pico 3x", 150.0, None)]
    pr, inv = cargar("precios-us-east-1.toml"), cargar("inventario-pf.toml")
    hm = pr["horas_mes"]
    total, filas, red, _ = costo_hora(inv, pr)
    total_opt, _, _, discos_opt = costo_hora(inv, pr, sin_legado=True)

    print(f"Precios bajo demanda {pr['region']} consultados el {pr['fecha']} (USD)\n")
    print(f"{'Componente':58} {'Tipo':16} {'Cant':>4} {'USD/h inst.':>11} {'USD/h disco':>11}")
    for n, t, c, h, d, _ in filas:
        print(f"{n:58} {t:16} {c:>4} {h:>11.4f} {d:>11.4f}")
    for n, v in red.items():
        print(f"{n:58} {'':16} {'':>4} {v:>11.4f}")
    k8s = next(f for f in filas if f[5] == "computo")
    print(f"\nCosto fijo del entorno: {total:.4f} USD/h = {total * hm:,.2f} USD/mes "
          f"(del cual el cluster k3s: {k8s[3] + k8s[4]:.4f} USD/h)")
    print(f"+ NAT Gateway por datos: {pr['otros']['nat_gateway_gb']} USD por GB que sale a Internet (variable)\n")

    k8s_h = k8s[3] + k8s[4]
    print(f"{'Escenario':26} {'pedidos/s':>9} {'pedidos/h':>10} {'USD/h':>8} {'USD/mes':>9} {'USD/1000 ped.':>13} "
          f"{'vCPU pods':>9} {'computo asignado USD/h':>22}")
    salida = []
    for nombre, rps, vcpu in esc:
        ph = rps * 3600
        c1000 = total / (ph / 1000) if ph else float("inf")
        asignado = k8s_h * vcpu / o.vcpu_cluster if vcpu is not None else None
        print(f"{nombre:26} {rps:>9.1f} {ph:>10,.0f} {total:>8.4f} {total * hm:>9,.2f} {c1000:>13.5f} "
              f"{'-' if vcpu is None else f'{vcpu:.2f}':>9} {'-' if asignado is None else f'{asignado:.4f}':>22}")
        salida.append([nombre, rps, round(ph), round(total, 4), round(total * hm, 2), round(c1000, 5),
                       vcpu if vcpu is not None else "", round(asignado, 4) if asignado is not None else ""])
    print("  (computo asignado = parte del costo de los 3 nodos que corresponde a las vCPU que solicitan los pods de\n"
          "   LogiAndes en ese escenario: es lo que cambia con el escalado; la factura NO cambia porque los nodos son fijos)")

    horario = 60 / 168
    print("\nRecomendaciones calculables (sobre el costo fijo):")
    print(f"  R1. Retirar app-2 y el ALB de la Tarea 2: {total_opt:.4f} USD/h "
          f"(ahorro {total - total_opt:.4f} USD/h = {(total - total_opt) * hm:,.2f} USD/mes, {100 * (1 - total_opt / total):.1f} %)")
    r2 = ((total_opt - discos_opt) * horario + discos_opt) * hm
    print(f"  R2. Apagar desarrollo fuera de horario (60 de 168 h/semana): instancias, NAT, IPv4 y NLB pagan {100 * horario:.0f} % "
          f"del tiempo; los discos, siempre -> aprox. {r2:,.2f} USD/mes junto con R1 ({100 * (1 - r2 / (total * hm)):.0f} % menos)")
    print("  R3. Escalado de NODOS (Cluster Autoscaler o Karpenter): hoy los 3 nodos k3s se pagan siempre; con 2 de noche")
    print(f"      el cluster costaria {(k8s[3] + k8s[4]) * 2 / 3:.4f} USD/h en esas horas.")
    print("  R4. Compromiso de uso para la base estable (Compute Savings Plans: hasta 66 % menos que bajo demanda).")
    if o.csv:
        os.makedirs(os.path.dirname(o.csv) or ".", exist_ok=True)
        with open(o.csv, "w", newline="") as f:
            w = csv.writer(f)
            w.writerow(["escenario", "pedidos_s", "pedidos_h", "usd_h", "usd_mes", "usd_por_1000_pedidos",
                        "vcpu_pods", "computo_asignado_usd_h"])
            w.writerows(salida)
        print(f"\nCSV: {o.csv}")


if __name__ == "__main__":
    main()
