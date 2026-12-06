#!/usr/bin/env bash
# NATS over TLS against a real nats-server (tls_live_test.hl): a throwaway
# CA, a server certificate for localhost, a client certificate; a
# nats-server in a container of its own with JetStream and TLS on,
# requiring a client certificate the CA signed (`verify: true`), its
# curves set to offer hybrid post-quantum X25519MLKEM768 first
# (`curve_preferences`, nats-server 2.12 or later; 2.11 does not know the
# name and offers none by default), so a client whose OpenSSL has it (3.5
# or later) negotiates it. Removes
# its container and files on exit.
#
#   realtime/nats/tests/tls_live.sh            # hale on PATH, docker
#   NATS_IMAGE=nats:2.12 POND_NATS_TLS_LIVE_PORT=14243 realtime/nats/tests/tls_live.sh
set -euo pipefail
cd "$(dirname "$0")/../../.."
image=${NATS_IMAGE:-nats:2.12-alpine}
port=${POND_NATS_TLS_LIVE_PORT:-14243}
work=$(mktemp -d)
name="pond-nats-tls-$$"
cleanup() { docker rm -f "$name" >/dev/null 2>&1 || true; rm -rf "$work"; }
trap cleanup EXIT

openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -sha256 -days 1 -nodes \
  -keyout "$work/ca.key" -out "$work/ca.crt" -subj "/CN=pond test CA" 2>/dev/null
cert() { # <name> <subject> [extension]
  openssl req -newkey ec -pkeyopt ec_paramgen_curve:P-256 -sha256 -nodes \
    -keyout "$work/$1.key" -out "$work/$1.csr" -subj "$2" 2>/dev/null
  openssl x509 -req -in "$work/$1.csr" -CA "$work/ca.crt" -CAkey "$work/ca.key" -CAcreateserial \
    -sha256 -days 1 -out "$work/$1.crt" ${3:+-extfile <(printf '%s' "$3")} 2>/dev/null
}
cert server "/CN=localhost" "subjectAltName=DNS:localhost,IP:127.0.0.1"
cert client "/CN=pond-client"
cat > "$work/nats.conf" <<CONF
port: 4222
jetstream: { store_dir: /tmp/js }
tls {
  cert_file: "/certs/server.crt"
  key_file: "/certs/server.key"
  ca_file: "/certs/ca.crt"
  verify: true
  curve_preferences: ["X25519MLKEM768", "X25519", "CurveP256"]
}
CONF
chmod 0644 "$work"/*

docker run -d --rm --name "$name" -p "127.0.0.1:$port:4222" -v "$work:/certs:ro" \
  "$image" -c /certs/nats.conf >/dev/null
for i in $(seq 1 50); do (echo > "/dev/tcp/127.0.0.1/$port") 2>/dev/null && break; sleep 0.2; done
sleep 0.5

NATS_TLS_URL="tls://localhost:$port" NATS_TLS_PLAIN_URL="nats://localhost:$port" \
  NATS_TLS_CA="$work/ca.crt" NATS_TLS_CERT="$work/client.crt" NATS_TLS_KEY="$work/client.key" \
  hale test realtime/nats/tests/tls_live_test.hl
