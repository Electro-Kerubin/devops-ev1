#!/usr/bin/env bash
# Genera tráfico realista (éxitos y errores de cliente) para poblar métricas, logs, trazas y el grafo de Kiali.
#
# Uso: scripts/generate-traffic.sh BASE_URL [SEGUNDOS]      (por defecto 60 segundos)
# Variable opcional JWT_SECRET (Base64) igual a la del despliegue.
set -euo pipefail

BASE_URL="${1:?Uso: scripts/generate-traffic.sh BASE_URL [SEGUNDOS]}"
DURATION="${2:-60}"

# shellcheck source=lib-jwt.sh
source "$(dirname "$0")/lib-jwt.sh"

TOKEN="$(make_jwt traffic-generator $(( DURATION + 300 )))"
declare -A COUNT=()

# hit RUTA [argumentos extra de curl]
hit() {
  local path="$1" code
  shift
  code=$(curl -s -o /dev/null --max-time 10 -w '%{http_code}' "$@" "$BASE_URL$path" || true)
  COUNT[$code]=$(( ${COUNT[$code]:-0} + 1 ))
}

AUTH=(-H "Authorization: Bearer $TOKEN")
end=$(( $(date +%s) + DURATION ))

while [ "$(date +%s)" -lt "$end" ]; do
  hit /actuator/health
  hit /api/regiones "${AUTH[@]}"
  hit /api/comunas "${AUTH[@]}"
  hit /api/coordenadas "${AUTH[@]}"
  hit /api/geo/coordenadas "${AUTH[@]}"
  hit /api/mapa-calor "${AUTH[@]}"
  # Errores de cliente esperados: aparecen como WARN en los logs y como 4xx en las métricas
  hit /api/coordenadas/999999 "${AUTH[@]}"                                          # 404
  hit /api/coordenadas "${AUTH[@]}" -H 'Content-Type: application/json' -d '{}'     # 400
  hit /api/regiones                                                                 # 403 sin token
  sleep 1
done

echo "Respuestas por código HTTP (${DURATION}s contra ${BASE_URL}):"
for code in "${!COUNT[@]}"; do echo "  $code: ${COUNT[$code]}"; done | sort
