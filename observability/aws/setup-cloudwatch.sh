#!/usr/bin/env bash
# CloudWatch como código (idempotente): retención de logs, métricas de errores a partir de los logs,
# alarmas con notificación por correo (SNS) y el dashboard DevOps.
#
# Variables: AWS_REGION, EKS_CLUSTER_NAME y, opcional, ALERT_EMAIL (suscripción al tema SNS).
# Requisito: add-on amazon-cloudwatch-observability instalado en el clúster.
set -euo pipefail
export MSYS_NO_PATHCONV=1     # Git Bash: no convertir en rutas de Windows los nombres que empiezan con "/"

DIR="$(cd "$(dirname "$0")" && pwd)"
export AWS_REGION="${AWS_REGION:-us-east-2}"
CLUSTER="${EKS_CLUSTER_NAME:-sanosysalvos-eks}"
K8S_NAMESPACE=sanosysalvos
LOG_GROUP="/aws/containerinsights/${CLUSTER}/application"
TOPIC_NAME=NotificacionPorCorreo
DASHBOARD=sanosysalvos-devops

ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"

echo "==> Tema SNS ${TOPIC_NAME}"
TOPIC_ARN="$(aws sns create-topic --name "$TOPIC_NAME" --query TopicArn --output text)"
if [ -n "${ALERT_EMAIL:-}" ]; then
  existing="$(aws sns list-subscriptions-by-topic --topic-arn "$TOPIC_ARN" \
    --query "length(Subscriptions[?Endpoint=='${ALERT_EMAIL}'])" --output text)"
  if [ "$existing" = "0" ]; then
    aws sns subscribe --topic-arn "$TOPIC_ARN" --protocol email --notification-endpoint "$ALERT_EMAIL" >/dev/null
    echo "Suscripción creada: hay que confirmarla desde el correo recibido."
  fi
fi

echo "==> Log group ${LOG_GROUP} (retención 7 días)"
found="$(aws logs describe-log-groups --log-group-name-prefix "$LOG_GROUP" \
  --query "length(logGroups[?logGroupName=='${LOG_GROUP}'])" --output text)"
[ "$found" != "0" ] || aws logs create-log-group --log-group-name "$LOG_GROUP"
aws logs put-retention-policy --log-group-name "$LOG_GROUP" --retention-in-days 7

echo "==> Métricas de errores y advertencias a partir de los logs JSON de la aplicación"
log_metric() {   # nivel nombre-metrica
  aws logs put-metric-filter --log-group-name "$LOG_GROUP" --filter-name "geolocation-$1" \
    --filter-pattern "{ (\$.kubernetes.namespace_name = \"${K8S_NAMESPACE}\") && (\$.log_processed.level = \"$1\") }" \
    --metric-transformations "metricName=$2,metricNamespace=Sanosysalvos/App,metricValue=1,defaultValue=0"
}
log_metric ERROR ErrorLogCount
log_metric WARN  WarnLogCount

echo "==> Alarmas"
# alarm nombre descripcion namespace metrica estadistica periodo umbral operador datos-ausentes dimensiones...
alarm() {
  local name="$1" description="$2" namespace="$3" metric="$4" statistic="$5" period="$6" threshold="$7" operator="$8" missing="$9"
  shift 9
  local dimensions=()
  [ "$#" -eq 0 ] || dimensions=(--dimensions "$@")
  aws cloudwatch put-metric-alarm --alarm-name "sanosysalvos-${name}" --alarm-description "$description" \
    --namespace "$namespace" --metric-name "$metric" --statistic "$statistic" \
    --period "$period" --evaluation-periods 1 --threshold "$threshold" --comparison-operator "$operator" \
    --treat-missing-data "$missing" --alarm-actions "$TOPIC_ARN" --ok-actions "$TOPIC_ARN" "${dimensions[@]}"
}
C="Name=ClusterName,Value=${CLUSTER}"
N="Name=Namespace,Value=${K8S_NAMESPACE}"
P="Name=PodName,Value=geolocation-service"

alarm cpu-nodos "CPU de los nodos >= 80 %" ContainerInsights node_cpu_utilization \
  Maximum 300 80 GreaterThanOrEqualToThreshold notBreaching "$C"
alarm cpu-aplicacion "CPU de la aplicacion >= 80 % de su limite" ContainerInsights pod_cpu_utilization_over_pod_limit \
  Maximum 300 80 GreaterThanOrEqualToThreshold notBreaching "$C" "$N" "$P"
alarm reinicios "3 o mas reinicios de contenedores de la aplicacion" ContainerInsights pod_number_of_container_restarts \
  Maximum 300 3 GreaterThanOrEqualToThreshold notBreaching "$C" "$N" "$P"
# Cuenta replicas LISTAS (readiness): un pod en ejecucion que no puede atender trafico no cuenta
alarm disponibilidad "Menos de 2 replicas listas para recibir trafico" ContainerInsights replicas_ready \
  Minimum 60 2 LessThanThreshold breaching "$C" "$N" "$P"
alarm errores-log "5 o mas logs ERROR en 5 minutos" Sanosysalvos/App ErrorLogCount \
  Sum 300 5 GreaterThanOrEqualToThreshold notBreaching

echo "==> Dashboard ${DASHBOARD}"
body="$(sed -e "s/__REGION__/${AWS_REGION}/g" -e "s/__CLUSTER__/${CLUSTER}/g" -e "s/__ACCOUNT__/${ACCOUNT_ID}/g" "$DIR/dashboard.json")"
aws cloudwatch put-dashboard --dashboard-name "$DASHBOARD" --dashboard-body "$body" \
  --query DashboardValidationMessages --output json

echo "OK: https://${AWS_REGION}.console.aws.amazon.com/cloudwatch/home?region=${AWS_REGION}#dashboards/dashboard/${DASHBOARD}"
