#!/bin/sh
set -e

CERT_DIR="/etc/nginx/certs"
CRT="$CERT_DIR/dev.crt"
KEY="$CERT_DIR/dev.key"

mkdir -p "$CERT_DIR"

if [ ! -f "$CRT" ] || [ ! -f "$KEY" ]; then
  echo "Generating self-signed TLS cert..."
  apk add --no-cache openssl >/dev/null

  openssl req -x509 -nodes -newkey rsa:2048 \
    -keyout "$KEY" -out "$CRT" -days 3650 \
    -subj "/CN=localhost" \
    -addext "subjectAltName=DNS:localhost,IP:127.0.0.1"
fi

exec nginx -g "daemon off;"
