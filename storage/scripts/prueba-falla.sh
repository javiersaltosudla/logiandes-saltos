#!/usr/bin/env bash
# Tolerancia a fallos con EC:2 en 4 unidades (2 de datos + 2 de paridad por objeto):
#   - Lectura: necesita 2 unidades (tolera perder 2).
#   - Escritura: necesita 3 unidades (cuorum = paridad + 1 cuando paridad = mitad; tolera perder 1).
# La prueba detiene minio3 y luego minio4, y registra lo que funciona en cada etapa.
set -uo pipefail
cd "$(dirname "$0")/.."
DC=(docker compose -f compose/docker-compose.yml)
A=logiandes
SALIDA="evidencias/prueba-falla-$(date +%Y%m%d-%H%M%S).txt"
mkdir -p muestras evidencias
head -c 5M /dev/urandom > muestras/objeto-5MiB.bin
hora() { date -u +%T; }
intento() {  # intento <descripcion> <args de mc>
  local d="$1"; shift
  if scripts/mc.sh admin "$@" >/dev/null 2>&1; then r=EXITO; else r=FALLA; fi
  printf '[%s] %-50s %s\n' "$(hora)" "$d" "$r" | tee -a "$SALIDA"
}
etapa() { echo "== $(hora) $*" | tee -a "$SALIDA"; }

etapa "Etapa 0: 4/4 nodos en linea"
scripts/mc.sh admin admin info "$A" | tee -a "$SALIDA"
intento "escribir documentos/falla/antes.bin"   cp /muestras/objeto-5MiB.bin "$A/documentos/falla/antes.bin"
sha_antes=$(sha256sum muestras/objeto-5MiB.bin | cut -d' ' -f1)

etapa "Etapa 1: se detiene minio3 (3/4 en linea)"
"${DC[@]}" stop minio3 | tee -a "$SALIDA"; sleep 5
intento "leer documentos/falla/antes.bin"        cat "$A/documentos/falla/antes.bin"
intento "escribir documentos/falla/con-3-nodos.bin" cp /muestras/objeto-5MiB.bin "$A/documentos/falla/con-3-nodos.bin"

etapa "Etapa 2: se detiene ademas minio4 (2/4 en linea)"
"${DC[@]}" stop minio4 | tee -a "$SALIDA"; sleep 5
intento "leer documentos/falla/antes.bin"        cat "$A/documentos/falla/antes.bin"
intento "leer documentos/falla/con-3-nodos.bin"  cat "$A/documentos/falla/con-3-nodos.bin"
intento "escribir documentos/falla/con-2-nodos.bin (se espera FALLA)" cp /muestras/objeto-5MiB.bin "$A/documentos/falla/con-2-nodos.bin"
sha_leido=$(scripts/mc.sh admin cat "$A/documentos/falla/antes.bin" 2>/dev/null | sha256sum | cut -d' ' -f1)
echo "Integridad con 2/4 nodos: original=${sha_antes:0:16}... leido=${sha_leido:0:16}..." | tee -a "$SALIDA"

etapa "Etapa 3: se reinician minio3 y minio4; reparacion automatica (healing)"
"${DC[@]}" start minio3 minio4 | tee -a "$SALIDA"; sleep 20
scripts/mc.sh admin admin info "$A" | tee -a "$SALIDA"
intento "escribir documentos/falla/despues.bin"  cp /muestras/objeto-5MiB.bin "$A/documentos/falla/despues.bin"
echo "Detalle: $SALIDA"
