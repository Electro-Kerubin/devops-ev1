#!/usr/bin/env bash
# Instala o actualiza (es idempotente) la observabilidad del clúster del contexto actual de kubectl:
# Istio con CNI, Prometheus, Grafana, Kiali, Jaeger y la configuración de telemetría.
# Lo ejecuta el pipeline en cada despliegue; también funciona en Git Bash.
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=versions.env
source "$DIR/versions.env"

# Descarga istioctl en la versión fijada y verifica su checksum antes de usarlo
ensure_istioctl() {
  local asset bin cache base expected tmp
  case "$(uname -s)" in
    Linux*)       asset="istioctl-${ISTIO_VERSION}-linux-amd64.tar.gz"; bin=istioctl ;;
    MINGW*|MSYS*) asset="istioctl-${ISTIO_VERSION}-win-amd64.zip";      bin=istioctl.exe ;;
    Darwin*)      asset="istioctl-${ISTIO_VERSION}-osx-arm64.tar.gz";   bin=istioctl ;;
    *) echo "Sistema no soportado: $(uname -s)" >&2; exit 1 ;;
  esac
  cache="$HOME/.cache/istioctl/${ISTIO_VERSION}"
  ISTIOCTL="$cache/$bin"
  [ -x "$ISTIOCTL" ] && return 0

  base="https://github.com/istio/istio/releases/download/${ISTIO_VERSION}"
  tmp="$(mktemp -d)"
  curl -sSfL --retry 3 -o "$tmp/$asset" "$base/$asset"
  expected="$(curl -sSfL --retry 3 "$base/$asset.sha256" | awk '{print $1}')"
  echo "$expected  $tmp/$asset" | sha256sum -c - >/dev/null
  mkdir -p "$cache"
  case "$asset" in
    *.zip) unzip -oq "$tmp/$asset" -d "$cache" ;;
    *)     tar -xzf "$tmp/$asset" -C "$cache" ;;
  esac
  rm -rf "$tmp"
  chmod +x "$ISTIOCTL"
}

ensure_istioctl

echo "==> Istio ${ISTIO_VERSION}"
"$ISTIOCTL" install -f "$DIR/istio/operator.yaml" -y

echo "==> Prometheus, Grafana, Kiali y Jaeger (misma versión que Istio)"
for addon in prometheus grafana kiali jaeger; do
  kubectl apply -f "https://raw.githubusercontent.com/istio/istio/${ISTIO_VERSION}/samples/addons/${addon}.yaml"
done

echo "==> Telemetría (logs de acceso y trazas)"
kubectl apply -f "$DIR/istio/telemetry.yaml"

for deployment in istiod istio-ingressgateway prometheus grafana kiali jaeger; do
  kubectl -n istio-system rollout status "deployment/${deployment}" --timeout=300s
done
kubectl -n istio-system rollout status daemonset/istio-cni-node --timeout=300s

echo "OK: capa de observabilidad lista. Consolas (sin exponerlas a internet):"
echo "  $ISTIOCTL dashboard kiali | grafana | prometheus | jaeger"
