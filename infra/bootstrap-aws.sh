#!/usr/bin/env bash
# Confianza entre GitHub Actions y AWS mediante OIDC (sin claves estáticas en GitHub).
# Se ejecuta UNA vez, desde tu equipo y con el clúster ya creado.
#
# Uso: bash infra/bootstrap-aws.sh [owner/repositorio]      (por defecto, el remoto "origin")
set -euo pipefail
export MSYS_NO_PATHCONV=1

export AWS_REGION="${AWS_REGION:-us-east-2}"
CLUSTER="${EKS_CLUSTER_NAME:-sanosysalvos-eks}"
ROLE=sanosysalvos-gha-deploy
REPO="${1:-$(git remote get-url origin | sed -E 's#.*github\.com[:/]##; s#\.git$##')}"
OWNER="${REPO%%/*}"
NAME="${REPO##*/}"

ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
PROVIDER_ARN="arn:aws:iam::${ACCOUNT_ID}:oidc-provider/token.actions.githubusercontent.com"

echo "==> Proveedor OIDC de GitHub"
if ! aws iam get-open-id-connect-provider --open-id-connect-provider-arn "$PROVIDER_ARN" >/dev/null 2>&1; then
  aws iam create-open-id-connect-provider --url https://token.actions.githubusercontent.com \
    --client-id-list sts.amazonaws.com >/dev/null
fi

# Solo los jobs de este repositorio que usan el environment "production" pueden asumir el rol.
# Se aceptan los dos formatos de "sub" de GitHub (por nombre, o por nombre@id en repositorios nuevos).
trust="$(cat <<JSON
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": { "Federated": "${PROVIDER_ARN}" },
    "Action": "sts:AssumeRoleWithWebIdentity",
    "Condition": {
      "StringEquals": { "token.actions.githubusercontent.com:aud": "sts.amazonaws.com" },
      "StringLike": { "token.actions.githubusercontent.com:sub": [
        "repo:${REPO}:environment:production",
        "repo:${OWNER}@*/${NAME}@*:environment:production"
      ] }
    }
  }]
}
JSON
)"

# Mínimo privilegio: describir el clúster y administrar la observabilidad en CloudWatch y SNS
policy="$(cat <<JSON
{
  "Version": "2012-10-17",
  "Statement": [
    { "Effect": "Allow", "Action": "eks:DescribeCluster",
      "Resource": "arn:aws:eks:${AWS_REGION}:${ACCOUNT_ID}:cluster/${CLUSTER}" },
    { "Effect": "Allow",
      "Action": ["cloudwatch:PutMetricData", "cloudwatch:PutDashboard", "cloudwatch:PutMetricAlarm",
                 "logs:CreateLogGroup", "logs:DescribeLogGroups", "logs:PutRetentionPolicy", "logs:PutMetricFilter"],
      "Resource": "*" },
    { "Effect": "Allow", "Action": ["sns:CreateTopic", "sns:Subscribe", "sns:ListSubscriptionsByTopic"],
      "Resource": "arn:aws:sns:${AWS_REGION}:${ACCOUNT_ID}:NotificacionPorCorreo" }
  ]
}
JSON
)"

echo "==> Rol IAM ${ROLE} para ${REPO}"
if aws iam get-role --role-name "$ROLE" >/dev/null 2>&1; then
  aws iam update-assume-role-policy --role-name "$ROLE" --policy-document "$trust"
else
  aws iam create-role --role-name "$ROLE" --assume-role-policy-document "$trust" >/dev/null
fi
aws iam put-role-policy --role-name "$ROLE" --policy-name despliegue-y-observabilidad --policy-document "$policy"
ROLE_ARN="arn:aws:iam::${ACCOUNT_ID}:role/${ROLE}"

echo "==> Acceso del rol al clúster ${CLUSTER}"
if ! aws eks describe-access-entry --cluster-name "$CLUSTER" --principal-arn "$ROLE_ARN" >/dev/null 2>&1; then
  # Un rol recién creado tarda unos segundos en propagarse desde IAM a EKS: se reintenta
  for attempt in $(seq 1 12); do
    aws eks create-access-entry --cluster-name "$CLUSTER" --principal-arn "$ROLE_ARN" >/dev/null && break
    [ "$attempt" -lt 12 ] || { echo "No se pudo crear el access entry para ${ROLE_ARN}" >&2; exit 1; }
    echo "Esperando la propagación del rol (intento ${attempt})..."
    sleep 10
  done
fi
# Administrador del clúster porque el pipeline instala Istio (CRDs y recursos de todo el clúster)
aws eks associate-access-policy --cluster-name "$CLUSTER" --principal-arn "$ROLE_ARN" \
  --policy-arn arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy \
  --access-scope type=cluster >/dev/null

cat <<EOF

Listo. En GitHub > Settings > Secrets and variables > Actions define:
  Variables:
    AWS_ROLE_ARN        ${ROLE_ARN}
    AWS_REGION          ${AWS_REGION}
    EKS_CLUSTER_NAME    ${CLUSTER}
    ALERT_EMAIL         (correo que recibirá las alarmas)
    EKS_DEPLOY_ENABLED  true
  Secrets del environment "production":
    DB_PASSWORD         resultado de: openssl rand -hex 16
    JWT_SECRET          resultado de: openssl rand -base64 48
EOF
