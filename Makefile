# LogiAndes - Proyecto Final. Punto de entrada unico (WSL Ubuntu, raiz del repositorio).
#   make preflight     herramientas, archivos locales (sin secretos en Git) y acceso a AWS
#   make up            despliegue completo desde cero con tiempos por fase (RTO de perdida total)
#   make test          prueba de humo de todo el sistema
#   make down          destruye todo el entorno (pide confirmacion)
#   make tunel         abre el tunel SSH en segundo plano (6443 API de k8s, 8443 borde)
#   make grafana       port-forward de Grafana en http://localhost:3000
#   make e2e           flujo de extremo a extremo con usuario del portal y traza distribuida
#   make respaldo      prueba de restauracion desde repo2 con control de integridad
#   make latencia-db   latencia de las consultas principales (pg_stat_statements)
#   make experimentos  los tres experimentos obligatorios, uno tras otro (lance la carga en otra terminal)
#   make alerta-demo   demostracion de la alerta de quema del presupuesto de error
#   make carga         prueba de rampa con escalado hacia arriba y hacia abajo (PF)
#   make costos        tabla FinOps (edite ESCENARIOS con los valores medidos)
#   make <fase>        una fase suelta: infra datos almacenamiento mensajeria kubernetes plataforma observabilidad generador
SHELL := /bin/bash
.ONESHELL:
.SHELLFLAGS := -euo pipefail -c
ENV_SVC := source $$HOME/.logiandes-servicios.env
FASES := infra datos almacenamiento mensajeria kubernetes plataforma observabilidad generador
ESCENARIOS ?= --escenario "Capacidad minima (noche)=5" --escenario "Carga media=50" --escenario "Pico 3x=150"

.PHONY: preflight up test down tunel grafana e2e respaldo latencia-db experimentos alerta-demo carga costos $(FASES)

preflight:
	@for h in tofu kubectl helm istioctl jq python3 ssh curl openssl; do \
	  command -v $$h >/dev/null && echo "OK  $$h" || { echo "FALTA $$h"; exit 1; }; done
	@test -f infra/envs/dev/terraform.tfvars || { echo "FALTA infra/envs/dev/terraform.tfvars"; exit 1; }
	@test -f $$HOME/.logiandes-secretos.env || { echo "FALTA ~/.logiandes-secretos.env"; exit 1; }
	@test -n "$${TF_VAR_state_passphrase:-}" || { echo "FALTA TF_VAR_state_passphrase (frase del cifrado del estado): read -rsp 'Frase: ' TF_VAR_state_passphrase; export TF_VAR_state_passphrase"; exit 1; }
	@grep -Eq '^Include (~/.ssh/)?logiandes.conf' $$HOME/.ssh/config || { echo "FALTA 'Include logiandes.conf' en ~/.ssh/config"; exit 1; }
	@! git ls-files | grep -E '(\.tfvars$$|\.tfstate|openbao-init|/tls/.*\.(key|pem)$$|kubeconfig\.ya?ml$$|(secretos|servicios)[^/]*\.env$$|(^|/)\.env$$)' || { echo "Hay archivos sensibles versionados"; exit 1; }
	@aws sts get-caller-identity --query Arn --output text >/dev/null && echo "OK  credenciales de AWS"
	@echo "Preflight correcto."

up: preflight
	infra/scripts/desplegar-todo.sh

$(FASES):
	infra/scripts/desplegar-todo.sh $@ 

test:
	$(ENV_SVC); infra/scripts/probar-todo.sh

down:
	infra/scripts/destruir-todo.sh

tunel:
	source infra/scripts/comun-pf.sh; tunel_arriba; echo "Tunel abierto (PID $$(cat $$HOME/.logiandes-tunel.pid))"

grafana:
	kubectl -n monitoreo port-forward svc/kps-grafana 3000:80

e2e:
	$(ENV_SVC); services/scripts/flujo-e2e.sh

respaldo:
	data/scripts/prueba-restauracion-pf.sh

latencia-db:
	data/scripts/latencia-consultas.sh

experimentos:
	$(ENV_SVC); for e in nodo primario consumidor; do chaos/experimento.sh $$e; sleep 120; done

alerta-demo:
	chaos/alerta-demo.sh

carga:
	$(ENV_SVC); load/ejecutar.sh rampa pf

costos:
	finops/costos.py $(ESCENARIOS) --csv finops/evidencias/costos.csv
