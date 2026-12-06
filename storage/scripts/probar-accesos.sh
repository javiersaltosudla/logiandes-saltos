#!/usr/bin/env bash
# Matriz de pruebas de acceso permitido y denegado por cuenta.
# Cada prueba compara el resultado real con el esperado; la salida queda en evidencias/.
set -uo pipefail
cd "$(dirname "$0")/.."
A=logiandes
SALIDA="evidencias/matriz-accesos-$(date +%Y%m%d-%H%M%S).txt"
mkdir -p muestras evidencias
echo "muestra de prueba $(date -u +%FT%TZ)" > muestras/prueba.txt
OK=0; FALLOS=0

prueba() {  # prueba <esperado: PERMITIDO|DENEGADO> <cuenta> <descripcion> <args de mc...>
  local esperado="$1" cuenta="$2" desc="$3"; shift 3
  local real msg
  if msg=$(scripts/mc.sh "$cuenta" "$@" 2>&1); then real=PERMITIDO; else real=DENEGADO; fi
  local veredicto=OK; [ "$real" = "$esperado" ] || veredicto=FALLO
  [ "$veredicto" = OK ] && OK=$((OK+1)) || FALLOS=$((FALLOS+1))
  printf '%-22s | %-46s | %-9s | %-9s | %s\n' "$cuenta" "$desc" "$esperado" "$real" "$veredicto" | tee -a "$SALIDA"
  [ "$real" = DENEGADO ] && echo "      -> $(echo "$msg" | tail -n1 | cut -c1-110)" | tee -a "$SALIDA"
}

printf '%-22s | %-46s | %-9s | %-9s | %s\n' CUENTA OPERACION ESPERADO REAL VEREDICTO | tee "$SALIDA"
# pgBackRest (respaldos): escribe y lee su bucket, no borra, no ve otros buckets
prueba PERMITIDO svc-pgbackrest "escribir pg-backups/prueba/obj.txt" cp /muestras/prueba.txt "$A/pg-backups/prueba/obj.txt"
prueba PERMITIDO svc-pgbackrest "leer pg-backups/prueba/obj.txt"     cat "$A/pg-backups/prueba/obj.txt"
prueba PERMITIDO svc-pgbackrest "listar pg-backups"                  ls "$A/pg-backups/prueba/"
prueba DENEGADO  svc-pgbackrest "borrar pg-backups/prueba/obj.txt"   rm "$A/pg-backups/prueba/obj.txt"
prueba DENEGADO  svc-pgbackrest "listar documentos"                  ls "$A/documentos/"
prueba DENEGADO  svc-pgbackrest "administrar (listar usuarios)"      admin user list "$A"
# Cuenta de expiracion: borra objetos (marca de borrado), pero no versiones concretas
VID=$(scripts/mc.sh admin ls --versions --json "$A/pg-backups/prueba/obj.txt" 2>/dev/null | jq -r 'select(.versionId!=null) | .versionId' | head -n1)
prueba DENEGADO  svc-pgbackrest-expire "borrar una version concreta (purga)" rm --version-id "$VID" "$A/pg-backups/prueba/obj.txt"
prueba PERMITIDO svc-pgbackrest-expire "borrar pg-backups/prueba/obj.txt"    rm "$A/pg-backups/prueba/obj.txt"
# Restauracion: solo lectura del repositorio
prueba PERMITIDO svc-pgrestore "listar pg-backups"                   ls "$A/pg-backups/"
prueba DENEGADO  svc-pgrestore "escribir pg-backups"                 cp /muestras/prueba.txt "$A/pg-backups/prueba/restore.txt"
# Servicio de documentos
prueba PERMITIDO svc-documentos "escribir documentos/prueba.txt"     cp /muestras/prueba.txt "$A/documentos/prueba.txt"
prueba PERMITIDO svc-documentos "leer documentos/prueba.txt"         cat "$A/documentos/prueba.txt"
prueba DENEGADO  svc-documentos "borrar documentos/prueba.txt"       rm "$A/documentos/prueba.txt"
prueba DENEGADO  svc-documentos "escribir evidencias"                cp /muestras/prueba.txt "$A/evidencias/prueba.txt"
prueba DENEGADO  svc-documentos "leer pg-backups"                    ls "$A/pg-backups/"
# Servicio de evidencias (fotos y firmas de entrega)
prueba PERMITIDO svc-evidencias "escribir evidencias/prueba.txt"     cp /muestras/prueba.txt "$A/evidencias/prueba.txt"
prueba DENEGADO  svc-evidencias "leer documentos/prueba.txt"         cat "$A/documentos/prueba.txt"
# Auditoria: solo lectura de los tres buckets
prueba PERMITIDO auditoria "listar buckets"                          ls "$A"
prueba PERMITIDO auditoria "leer documentos/prueba.txt"              cat "$A/documentos/prueba.txt"
prueba PERMITIDO auditoria "listar versiones de pg-backups"          ls --versions "$A/pg-backups/prueba/"
prueba DENEGADO  auditoria "escribir documentos"                     cp /muestras/prueba.txt "$A/documentos/auditoria.txt"
prueba DENEGADO  auditoria "borrar evidencias/prueba.txt"            rm "$A/evidencias/prueba.txt"

echo "Resultado: ${OK} pruebas como se esperaba, ${FALLOS} con resultado distinto. Detalle: ${SALIDA}" | tee -a "$SALIDA"
