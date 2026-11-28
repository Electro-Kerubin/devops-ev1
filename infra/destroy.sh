#!/usr/bin/env bash
# Elimina todo lo que genera costo: aplicación (volumen EBS), balanceador y clúster EKS.
# Es irreversible: pide escribir el nombre del clúster para confirmar.
set -euo pipefail
export MSYS_NO_PATHCONV=1

export AWS_REGION="${AWS_REGION:-us-east-2}"
CLUSTER="${EKS_CLUSTER_NAME:-sanosysalvos-eks}"

read -r -p "Escribe el nombre del clúster (${CLUSTER}) para BORRARLO: " answer
[ "$answer" = "$CLUSTER" ] || { echo "Cancelado."; exit 1; }

aws eks update-kubeconfig --name "$CLUSTER"
# Primero lo que crea recursos de AWS fuera del clúster; si no, quedan huérfanos y siguen cobrando
kubectl delete namespace sanosysalvos --ignore-not-found --timeout=300s          # volumen EBS
kubectl -n istio-system delete service istio-ingressgateway --ignore-not-found --timeout=300s   # balanceador
sleep 60
eksctl delete cluster --name "$CLUSTER" --region "$AWS_REGION" --disable-nodegroup-eviction --wait

for suffix in application dataplane host performance; do
  aws logs delete-log-group --log-group-name "/aws/containerinsights/${CLUSTER}/${suffix}" 2>/dev/null || true
done

cat <<EOF
Clúster eliminado. Comprobaciones finales:
  1. En GitHub, cambiar la variable EKS_DEPLOY_ENABLED a false.
  2. En la consola de AWS (${AWS_REGION}) revisar que no queden Load Balancers, volúmenes EBS ni NAT Gateways.
  3. El dashboard, las alarmas y el tema SNS se conservan (costo mínimo); borrarlos cuando se haya evaluado.
EOF
