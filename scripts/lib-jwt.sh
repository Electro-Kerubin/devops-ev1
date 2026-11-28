#!/usr/bin/env bash
# Funciones compartidas por los scripts de prueba. Se usa con "source", no se ejecuta.
# Requiere openssl. JWT_SECRET (Base64) debe ser igual al del despliegue;
# el valor por defecto es el de desarrollo local (docker-compose.yml).
JWT_SECRET="${JWT_SECRET:-c2Fub3N5c2Fsdm9zLXNlY3JldC1rZXktcGFyYS1qd3QtMjAyNg==}"

b64url() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }

# make_jwt [sujeto] [segundos de vigencia]
make_jwt() {
  local sub="${1:-smoke-test}" ttl="${2:-300}" header payload sig hexkey exp
  exp=$(( $(date +%s) + ttl ))
  header=$(printf '{"alg":"HS256","typ":"JWT"}' | b64url)
  payload=$(printf '{"sub":"%s","exp":%s}' "$sub" "$exp" | b64url)
  hexkey=$(printf '%s' "$JWT_SECRET" | base64 -d | od -An -vtx1 | tr -d ' \n')
  sig=$(printf '%s.%s' "$header" "$payload" | openssl dgst -sha256 -mac HMAC -macopt "hexkey:$hexkey" -binary | b64url)
  printf '%s.%s.%s' "$header" "$payload" "$sig"
}
