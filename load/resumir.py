#!/usr/bin/env python3
"""Resume una prueba de carga para la Tabla 1 del informe (Tarea 7, Pasos 4 y 5).

Uso:  load/resumir.py <registro.csv> <resumen-k6.json> --inicio <UTC> --fin-carga <UTC> [--objetivo-rps 30]
                     [--buscar-desde-s 170]   (en el pico: el disparo se busca desde el salto de carga)

Definiciones (resolucion: la del registro, 15 s):
  - disparo: primer registro, despues del inicio, en que pedidos-api supera un objetivo del HPA
    (solicitudes/s por replica lista > objetivo-rps, o CPU promedio > 60 % del request);
  - tiempo de reaccion: desde el disparo hasta que hay MAS replicas listas que en el disparo;
  - tiempo hasta el maximo: desde el disparo hasta alcanzar el maximo de replicas listas;
  - oscilacion: cambios de sentido (sube -> baja -> sube...) en las replicas deseadas por el HPA.
    Subir con la carga y bajar cuando termina es 1 cambio y es lo esperado; 2 o mas = oscilacion;
  - vaciado de colas: desde el fin de la carga hasta que cada cola queda por debajo de 20 mensajes.
p95 y tasa de error se toman de k6 (extremo a extremo, toda la prueba); el p95 maximo del pod
(Istio, ventanas de 1 min) se informa aparte.
"""
import argparse
import csv
import datetime as dt
import json


def hora(s):
    return dt.datetime.fromisoformat(s.replace("Z", "+00:00"))


def num(x):
    try:
        return float(x)
    except (TypeError, ValueError):
        return None


def main():
    p = argparse.ArgumentParser()
    p.add_argument("csv")
    p.add_argument("k6")
    p.add_argument("--inicio", required=True)
    p.add_argument("--fin-carga", required=True)
    p.add_argument("--objetivo-rps", type=float, default=30)
    p.add_argument("--buscar-desde-s", type=float, default=0,
                   help="segundos despues del inicio desde los que se busca el disparo (pico: 170)")
    a = p.parse_args()
    filas = list(csv.DictReader(open(a.csv)))
    k6 = json.load(open(a.k6))
    t_ini, t_fin = hora(a.inicio), hora(a.fin_carga)
    for f in filas:
        f["_t"] = hora(f["hora_utc"])
    carga = [f for f in filas if t_ini <= f["_t"] <= t_fin]
    if not carga:
        raise SystemExit("El registro no cubre la ventana de la prueba.")

    def serie(col, fs=filas):
        return [num(f.get(col)) for f in fs if num(f.get(col)) is not None]

    listas = serie("listas_pedidos-api", carga)
    rmin, rmax = (int(min(listas)), int(max(listas))) if listas else (0, 0)

    disparo = None
    t_busqueda = t_ini + dt.timedelta(seconds=a.buscar_desde_s)
    for f in [x for x in carga if x["_t"] >= t_busqueda]:
        rps, n, cpu = num(f["rps_api"]), num(f["listas_pedidos-api"]) or 1, num(f["cpu_api_prom_pct"])
        if (rps is not None and rps / n > a.objetivo_rps) or (cpu is not None and cpu > 60):
            disparo = f
            break
    reaccion = hasta_max = None
    if disparo:
        base = num(disparo["listas_pedidos-api"]) or 0
        for f in filas:
            if f["_t"] > disparo["_t"] and (num(f["listas_pedidos-api"]) or 0) > base:
                reaccion = (f["_t"] - disparo["_t"]).total_seconds()
                break
        for f in filas:
            if f["_t"] >= disparo["_t"] and (num(f["listas_pedidos-api"]) or 0) >= rmax:
                hasta_max = (f["_t"] - disparo["_t"]).total_seconds()
                break

    def cambios_de_sentido(valores):
        distintos = [x for i, x in enumerate(valores) if i == 0 or x != valores[i - 1]]
        sentidos = [1 if b > a_ else -1 for a_, b in zip(distintos, distintos[1:])]
        return sum(1 for s1, s2 in zip(sentidos, sentidos[1:]) if s1 != s2), distintos

    cambios, _ = cambios_de_sentido(serie("hpa_api_deseadas"))
    oscila = "No" if cambios <= 1 else f"Sí ({cambios} cambios de sentido)"

    p95_pod = max(serie("p95_api_ms", carga) or [0])
    err_pod = max(serie("error_5xx_pct", carga) or [0])
    pend = int(max(serie("pending") or [0]))
    cpu_nodo = max(serie("cpu_nodo_max_pct", carga) or [0])

    print(f"== Resumen: {k6.get('perfil')} ({k6.get('etiqueta')})  {a.inicio} -> {a.fin_carga}")
    print(f"k6 (extremo a extremo): {k6['pedidos_enviados']} pedidos, {k6['tasa_lograda_rps']}/s, p95 {k6['p95_ms']} ms, "
          f"p99 {k6['p99_ms']} ms, error {k6['tasa_error_pct']} %, 5xx {k6['respuestas_5xx']}, sin respuesta "
          f"{k6['sin_respuesta']}, sin token {k6.get('pedidos_sin_token', 0)}, descartadas por k6 {k6['iteraciones_descartadas']}, "
          f"VUs max {k6['vus_max']}")
    print(f"pedidos-api: replicas listas {rmin} a {rmax}; disparo "
          f"{disparo['hora_utc'] if disparo else 'no hubo'}; reaccion {reaccion if reaccion is not None else '-'} s; "
          f"hasta el maximo {hasta_max if hasta_max is not None else '-'} s; oscilacion: {oscila}")
    print(f"pod pedidos-api: p95 maximo (1 min) {p95_pod:.0f} ms; error 5xx maximo {err_pod:.2f} %; "
          f"CPU maxima de un nodo {cpu_nodo:.0f} %; pods en Pending (maximo) {pend}")
    for d in ("facturacion", "rastreo", "notificaciones"):
        s = serie(f"listas_{d}")
        c, seq = cambios_de_sentido(serie(f"deseadas_{d}"))
        osc = "no" if c <= 1 else f"SI, {c} cambios de sentido"
        print(f"{d}: replicas listas {int(min(s)) if s else '-'} a {int(max(s)) if s else '-'}; "
              f"oscilacion: {osc} ({' -> '.join(str(int(x)) for x in seq)})")
    for q in ("saga-pedidos", "credito", "despacho", "rastreo", "facturacion", "notificaciones"):
        s = serie(f"cola_{q}")
        vacia = None
        for f in filas:
            if f["_t"] >= t_fin and (num(f.get(f"cola_{q}")) or 0) < 20:
                vacia = (f["_t"] - t_fin).total_seconds()
                break
        print(f"cola q.{q}: maximo {int(max(s)) if s else '-'} mensajes; "
              f"vaciada {('%.0f s despues del fin de la carga' % vacia) if vacia is not None else 'no se vacio en el registro'}")
    print("\nFila para la Tabla 1 (Perfil | Replicas min./max. | Reaccion | p95 | Error | Oscilacion | Ajuste):")
    r = f"{int(reaccion)} s (máx. en {int(hasta_max)} s)" if reaccion is not None and hasta_max is not None else "sin escalado"
    print(f"| {k6.get('perfil')} | {rmin} / {rmax} | {r} | {k6['p95_ms']:.0f} ms | {k6['tasa_error_pct']:.2f} % | {oscila} | [ajuste] |")


if __name__ == "__main__":
    main()
