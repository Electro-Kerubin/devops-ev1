#!/usr/bin/env bash
# Publica en CloudWatch (namespace Sanosysalvos/CICD) las métricas del pipeline que muestra el dashboard.
#
# Variables:
#   DEPLOY_STATUS  success | failure                        (obligatoria)
#   DEPLOY_START   inicio del despliegue (epoch en segundos) -> DeploymentDurationSeconds
#   DEPLOY_END     fin del despliegue (por defecto, ahora)
#   COMMIT_TIME    fecha del commit (epoch en segundos)      -> LeadTimeSeconds (solo si fue exitoso)
#   ERROR_RATE     tasa 5xx medida tras el despliegue (%)    -> PostDeployErrorRate
#   JACOCO_CSV     reporte CSV de JaCoCo                     -> CoverageLine y CoverageBranch
#   GITHUB_RUN_ID, GITHUB_REPOSITORY y GITHUB_TOKEN (opcional en repositorios públicos)
#                  duración de los jobs de la ejecución      -> BuildDurationSeconds, TestDurationSeconds, CiDurationSeconds
set -euo pipefail
export MSYS_NO_PATHCONV=1

STATUS="${DEPLOY_STATUS:?Falta DEPLOY_STATUS (success|failure)}"
DIMENSIONS='[{"Name":"Service","Value":"geolocation-service"},{"Name":"Environment","Value":"production"}]'
now="$(date +%s)"
data=()

add() {   # nombre valor unidad
  data+=("{\"MetricName\":\"$1\",\"Value\":$2,\"Unit\":\"$3\",\"Dimensions\":$DIMENSIONS}")
  echo "  $1 = $2 ($3)"
}

echo "Métricas del pipeline:"
if [ "$STATUS" = "success" ]; then
  add DeploymentSuccess 1 Count
  add DeploymentFailure 0 Count
  [ -z "${COMMIT_TIME:-}" ] || add LeadTimeSeconds "$(( now - COMMIT_TIME ))" Seconds
else
  add DeploymentSuccess 0 Count
  add DeploymentFailure 1 Count
fi
[ -z "${DEPLOY_START:-}" ] || add DeploymentDurationSeconds "$(( ${DEPLOY_END:-$now} - DEPLOY_START ))" Seconds
[ -z "${ERROR_RATE:-}" ] || add PostDeployErrorRate "$ERROR_RATE" Percent

if [ -n "${GITHUB_RUN_ID:-}" ] && [ -n "${GITHUB_REPOSITORY:-}" ]; then
  # Tiempos de build y de CI de esta ejecución, a partir de las fechas de inicio y fin de cada job
  auth=()
  [ -z "${GITHUB_TOKEN:-}" ] || auth=(-H "Authorization: Bearer ${GITHUB_TOKEN}")
  if durations="$(curl -sSf "${auth[@]}" -H 'Accept: application/vnd.github+json' \
      "https://api.github.com/repos/${GITHUB_REPOSITORY}/actions/runs/${GITHUB_RUN_ID}/jobs?per_page=100" |
      python3 "$(dirname "$0")/ci_durations.py")" && [ -n "$durations" ]; then
    read -r build_s test_s ci_s <<<"$durations"
    add BuildDurationSeconds "$build_s" Seconds
    add TestDurationSeconds "$test_s" Seconds
    add CiDurationSeconds "$ci_s" Seconds
  else
    echo "  (sin tiempos de build: la API de GitHub no devolvió los jobs)"
  fi
fi

if [ -f "${JACOCO_CSV:-}" ]; then
  # Columnas: ...,BRANCH_MISSED(6),BRANCH_COVERED(7),LINE_MISSED(8),LINE_COVERED(9),...
  read -r line branch < <(awk -F, 'NR > 1 { bm += $6; bc += $7; lm += $8; lc += $9 }
    END { printf "%.2f %.2f\n", (lc + lm ? lc * 100 / (lc + lm) : 0), (bc + bm ? bc * 100 / (bc + bm) : 100) }' "$JACOCO_CSV")
  add CoverageLine "$line" Percent
  add CoverageBranch "$branch" Percent
fi

joined="$(IFS=,; echo "${data[*]}")"
aws cloudwatch put-metric-data --namespace Sanosysalvos/CICD --metric-data "[${joined}]"
echo "OK: métricas publicadas"
