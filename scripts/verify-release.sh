#!/usr/bin/env bash
# Gate posterior al despliegue: genera tráfico y consulta en Prometheus la tasa de respuestas 5xx
# del microservicio. Si supera el umbral, termina con error (el pipeline hace rollback).
#
# Uso: scripts/verify-release.sh BASE_URL
# Variables: MAX_ERROR_RATE (porcentaje, por defecto 5), TRAFFIC_SECONDS (por defecto 60)
set -euo pipefail

BASE_URL="${1:?Uso: scripts/verify-release.sh BASE_URL}"
MAX_ERROR_RATE="${MAX_ERROR_RATE:-5}"
TRAFFIC_SECONDS="${TRAFFIC_SECONDS:-60}"
PROM=http://localhost:19090

kubectl -n istio-system port-forward svc/prometheus 19090:9090 >/dev/null &
PORT_FORWARD=$!
trap 'kill "$PORT_FORWARD" 2>/dev/null || true' EXIT
for _ in $(seq 1 30); do
  curl -sf "$PROM/-/ready" >/dev/null && break
  sleep 2
done

bash "$(dirname "$0")/generate-traffic.sh" "$BASE_URL" "$TRAFFIC_SECONDS"
sleep 30    # dos ciclos de recolección de Prometheus (15 s)

window="$(( TRAFFIC_SECONDS + 30 ))s"
selector='reporter="destination",destination_workload_namespace="sanosysalvos",destination_workload="geolocation-service"'

query() {   # consulta PromQL -> número (0 si no hay series)
  curl -sSf --get "$PROM/api/v1/query" --data-urlencode "query=$1" |
    python3 -c 'import json,sys; r=json.load(sys.stdin)["data"]["result"]; print(r[0]["value"][1] if r else 0)'
}

total="$(query "sum(increase(istio_requests_total{${selector}}[${window}]))")"
errors="$(query "sum(increase(istio_requests_total{${selector},response_code=~\"5..\"}[${window}]))")"
rate="$(awk -v e="$errors" -v t="$total" 'BEGIN { printf "%.2f", (t > 0 ? e * 100 / t : 100) }')"

echo "Peticiones: $total · errores 5xx: $errors · tasa: ${rate}% (máximo ${MAX_ERROR_RATE}%)"
[ -z "${GITHUB_ENV:-}" ] || echo "ERROR_RATE=$rate" >>"$GITHUB_ENV"

if awk -v t="$total" 'BEGIN { exit !(t <= 0) }'; then
  echo "::error::Prometheus no registró tráfico: no se puede validar el despliegue"
  exit 1
fi
if awk -v r="$rate" -v m="$MAX_ERROR_RATE" 'BEGIN { exit !(r > m) }'; then
  echo "::error::Tasa de error ${rate}% superior al máximo ${MAX_ERROR_RATE}%"
  exit 1
fi
echo "OK: el despliegue cumple el objetivo de errores"
