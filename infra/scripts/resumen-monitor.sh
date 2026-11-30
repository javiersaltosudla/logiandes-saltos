#!/usr/bin/env bash
# Resume el registro del monitor: total, fallidas, primera y ultima falla y respuestas por nodo.
# Uso: ./resumen-monitor.sh [evidencia-failover.log]
LOG="${1:-evidencia-failover.log}"
awk -F, '
  NR > 1 {
    total++
    if ($2 != "200") { fallas++; if (primera == "") primera = $1; ultima = $1 }
    nodos[$4]++
  }
  END {
    printf "Solicitudes totales:  %d\n", total
    printf "Solicitudes fallidas: %d\n", fallas
    if (fallas) printf "Primera falla: %s\nUltima falla:  %s\n", primera, ultima
    print "Respuestas por nodo:"
    for (n in nodos) printf "  %s: %d\n", n, nodos[n]
  }' "$LOG"
