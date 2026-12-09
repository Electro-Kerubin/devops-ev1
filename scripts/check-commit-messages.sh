#!/usr/bin/env bash
# Verifica que los commits de un rango sigan Conventional Commits (ver CONTRIBUTING.md).
# Los commits de fusión ("Merge ...") y de reversión ("Revert ...") se aceptan.
#
# Uso: scripts/check-commit-messages.sh BASE HEAD     (ejemplo: origin/develop HEAD)
set -euo pipefail

BASE="${1:?Uso: scripts/check-commit-messages.sh BASE HEAD}"
HEAD_REF="${2:-HEAD}"
PATTERN='^(feat|fix|docs|refactor|test|ci|build|chore|perf|style)(\([a-z0-9._-]+\))?!?: .{3,}$'

invalid=0
total=0
while IFS=$'\t' read -r sha subject; do
  total=$((total + 1))
  if [[ "$subject" =~ $PATTERN ]] || [[ "$subject" =~ ^Revert\  ]]; then
    continue
  fi
  echo "::error::Commit ${sha:0:7} fuera de convención: \"$subject\""
  invalid=$((invalid + 1))
done < <(git log --no-merges --format='%H%x09%s' "${BASE}..${HEAD_REF}")

echo "Commits revisados: $total · fuera de convención: $invalid"
if [ "$invalid" -gt 0 ]; then
  echo "Formato esperado: tipo(ámbito opcional): descripción  (tipos: feat, fix, docs, refactor, test, ci, build, chore, perf, style)"
  exit 1
fi
