# Almacenamiento de objetos (Tarea 4)

Clúster S3 compatible de **PGSTY Silo** (fork de MinIO, ver ADR-0008) con cuatro nodos, una unidad EBS por nodo, código de borrado **EC:2** y TLS de extremo a extremo; cifrado **SSE-KMS** con **PGSTY KES** y **OpenBao** (fork de HashiCorp Vault con la misma API; claves por dominio), y cuentas por servicio con políticas de mínimo privilegio. pgBackRest lo usa como `repo2`.

```
             TLS                    TLS (passthrough)              TLS
pgBackRest ───────► HAProxy :9000 ────────────────────► minio1..4 :9000  (EC:2, /mnt/data1..4)
servicios                                                   │ mTLS (API key)
                                                            ▼
                                                     KES :7373 ──TLS+AppRole──► OpenBao :8200 (Raft, Shamir 3/2)
```

| Ruta | Contenido |
|---|---|
| `compose/docker-compose.yml` | OpenBao, KES, minio1..4, HAProxy y el cliente `mc` (perfil `herramientas`) |
| `compose/.env.example` | Imágenes fijadas por versión y nombres de las variables secretas (sin valores) |
| `haproxy/haproxy.cfg` | Balanceo TCP con verificación de salud por HTTPS (`/minio/health/live`) |
| `openbao/openbao.hcl`, `openbao/kes-politica.hcl` | OpenBao persistente (Raft) con TLS y auditoría declarativa; política para KES |
| `kes/config.yml` | KES: política de la identidad de Silo, almacén de claves OpenBao (K/V v2 + AppRole) |
| `politicas/*.json` | Políticas IAM por cuenta (mínimo privilegio) |
| `scripts/` | Despliegue, pruebas y operación (ver abajo) |
| `evidencias/` | Salidas de las pruebas |

Fuera de Git (`.gitignore`): `tls/`, `datos/`, `secretos/`, `compose/.env`, `muestras/` y `openbao-init*.json`.

## Despliegue
```bash
# WSL, raíz del repositorio
(cd infra/envs/dev && tofu apply)                       # enable_storage = true, enable_nat_gateway = true
./storage/scripts/generar-tls-almacenamiento.sh         # certificados con la CA de laboratorio (data/tls)
tar -C storage -czf - . | ssh logiandes-storage 'tar -C /opt/logiandes-storage -xzf -'

# VM de almacenamiento (ssh logiandes-storage; cd /opt/logiandes-storage)
scripts/generar-secretos.sh                             # compose/.env y secretos/servicios.env (600)
docker compose -f compose/docker-compose.yml pull
scripts/openbao-inicializar.sh                          # init 3/2 + desellado; copiar ~/openbao-init.json a WSL y borrarlo
scripts/openbao-configurar.sh                           # K/V v2, política y AppRole de KES
docker compose -f compose/docker-compose.yml up -d      # KES, minio1..4, HAProxy
scripts/configurar-buckets.sh                           # claves por dominio, buckets, versionado, SSE-KMS, cuotas, ILM
scripts/crear-cuentas.sh                                # políticas y cuentas por servicio
```

## Pruebas
| Script | Qué demuestra |
|---|---|
| `scripts/probar-accesos.sh` | Matriz de accesos permitidos y denegados por cuenta |
| `scripts/prueba-falla.sh` | Lectura con 2/4 nodos y escritura con 3/4 (EC:2) |
| `scripts/rotacion-claves.sh` | Rotación a `clave-documentos-2` con objetos antiguos legibles y re-cifrado opcional |
| `scripts/retirar-clave.sh clave-documentos` | La clave retirada ya no cifra, pero sigue descifrando versiones antiguas |
| `scripts/prueba-desellado.sh` | Con OpenBao sellado los objetos no se leen; el desellado los recupera |
| `scripts/openbao-desellar.sh` | Procedimiento de desellado (dos custodios) |

## pgBackRest (repo2)
```bash
# pg1, pg2 y pg3
sudo logiandes-configurar-repo2.sh respaldo
# primario
sudo -u postgres pgbackrest --stanza=logiandes stanza-create   # crea la stanza en todos los repos (repo1 ya existe)
sudo -u postgres pgbackrest --stanza=logiandes --repo=2 check
sudo -u postgres logiandes-respaldo.sh full 2
sudo -u postgres pgbackrest --stanza=logiandes --repo=2 verify
# pgrestore
sudo logiandes-configurar-repo2.sh restauracion
sudo logiandes-restaurar-prueba-repo2.sh
```
La cuenta `svc-pgbackrest` no puede borrar datos: solo el puntero `latest`, que pgBackRest reescribe al final de cada respaldo (sin esa excepción el respaldo termina con 403), y nunca versiones. Por eso `expire-auto=n`: el repo1 se expira en `logiandes-respaldo.sh` y el repo2 con `logiandes-expirar-repo2.sh` (cuenta `svc-pgbackrest-expire`, que no puede purgar versiones). El ciclo de vida del bucket elimina las versiones no actuales a los 7 días.

Antes de apagar o destruir el almacenamiento, desactive el repo2 en los nodos (`sudo logiandes-configurar-repo2.sh quitar`): con el repo2 inaccesible, el archivado de WAL falla y el WAL se acumula en el primario.
