#!/usr/bin/env bash
# Auditoría automatizada de cumplimiento: renderiza los manifiestos y aplica los controles.
# Requiere kubectl, Python 3 y PyYAML. Genera audit-report.md y falla si algo incumple.
set -euo pipefail

cd "$(dirname "$0")/.."
rendered="$(mktemp)"
trap 'rm -f "$rendered"' EXIT
kubectl kustomize k8s >"$rendered"

PYTHON="$(command -v python || command -v python3)"
"$PYTHON" scripts/audit_compliance.py "$rendered"
