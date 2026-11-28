#!/usr/bin/env bash
# Provoca incidentes controlados para comprobar que la observabilidad los detecta (y capturar evidencia).
#
# Uso: bash observability/demo/incident.sh <accion>
#   db-down    detiene PostgreSQL: errores en logs, readiness en falso, alarma de disponibilidad
#   db-up      lo restablece
#   fault-on   inyecta errores 503 con Istio (visibles en Kiali y Grafana)
#   fault-off  quita la inyección de fallas
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
NS=sanosysalvos

case "${1:-}" in
  db-down)   kubectl -n "$NS" scale statefulset/postgres --replicas=0 ;;
  db-up)     kubectl -n "$NS" scale statefulset/postgres --replicas=1
             kubectl -n "$NS" rollout status statefulset/postgres --timeout=180s ;;
  fault-on)  kubectl -n "$NS" apply -f "$DIR/fault-injection.yaml" ;;
  fault-off) kubectl -n "$NS" apply -f "$DIR/../../k8s/istio.yaml" ;;
  *) echo "Uso: $0 db-down|db-up|fault-on|fault-off" >&2; exit 1 ;;
esac
