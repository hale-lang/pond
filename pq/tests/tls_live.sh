#!/usr/bin/env bash
# pq over TLS against a real Postgres (tls_live_test.hl): a throwaway CA,
# a server certificate for localhost, a client certificate; Postgres in a
# container of its own with TLS on, SCRAM passwords, and every TLS
# connection required to present a client certificate the CA signed
# (pg_hba `hostssl ... scram-sha-256 clientcert=verify-ca`), so the server
# offers SCRAM-SHA-256-PLUS; the role pond_trust, which the test creates,
# is let in by trust. Its key exchange groups are set to offer
# hybrid post-quantum X25519MLKEM768 first (`ssl_groups`, Postgres 18 or
# later; Postgres 17 and earlier offer P-256 alone, whatever the client
# asks), so a client whose OpenSSL has it (3.5 or later) negotiates it.
# Removes its container and files on exit.
#
#   pq/tests/tls_live.sh            # hale on PATH, docker
#   POND_PG_IMAGE=postgres:18 POND_PG_TLS_LIVE_PORT=15544 pq/tests/tls_live.sh   # 18 or later
set -euo pipefail
cd "$(dirname "$0")/../.."
image=${POND_PG_IMAGE:-postgres:18-alpine}
port=${POND_PG_TLS_LIVE_PORT:-15544}
password=pond-tls-test
work=$(mktemp -d)
name="pond-pq-tls-$$"
cleanup() { docker rm -f "$name" >/dev/null 2>&1 || true; rm -rf "$work"; }
trap cleanup EXIT

# the CA, the server's certificate (localhost) and a client's, all ECDSA
# P-256 signed with SHA-256 (tls-server-end-point hashes it with SHA-256)
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -sha256 -days 1 -nodes \
  -keyout "$work/ca.key" -out "$work/ca.crt" -subj "/CN=pond test CA" 2>/dev/null
cert() { # <name> <subject> [extension]
  openssl req -newkey ec -pkeyopt ec_paramgen_curve:P-256 -sha256 -nodes \
    -keyout "$work/$1.key" -out "$work/$1.csr" -subj "$2" 2>/dev/null
  openssl x509 -req -in "$work/$1.csr" -CA "$work/ca.crt" -CAkey "$work/ca.key" -CAcreateserial \
    -sha256 -days 1 -out "$work/$1.crt" ${3:+-extfile <(printf '%s' "$3")} 2>/dev/null
}
cert server "/CN=localhost" "subjectAltName=DNS:localhost,IP:127.0.0.1"
cert client "/CN=postgres"
printf 'local all all trust\nhostssl all pond_trust all trust clientcert=verify-ca\nhostssl all all all scram-sha-256 clientcert=verify-ca\n' > "$work/pg_hba.conf"
chmod 0644 "$work"/*

docker run -d --rm --name "$name" -p "127.0.0.1:$port:5432" \
  -e POSTGRES_PASSWORD="$password" -e POSTGRES_INITDB_ARGS=--auth-host=scram-sha-256 \
  -v "$work:/certs-in:ro" --entrypoint sh "$image" -c '
    mkdir -p /certs && cp /certs-in/server.crt /certs-in/server.key /certs-in/ca.crt /certs-in/pg_hba.conf /certs/
    chown -R postgres /certs && chmod 0600 /certs/server.key
    exec docker-entrypoint.sh postgres -c ssl=on -c ssl_cert_file=/certs/server.crt \
      -c ssl_key_file=/certs/server.key -c ssl_ca_file=/certs/ca.crt -c hba_file=/certs/pg_hba.conf \
      -c password_encryption=scram-sha-256 -c ssl_groups=X25519MLKEM768:X25519:prime256v1' >/dev/null
for i in $(seq 1 60); do
  docker exec "$name" pg_isready -h localhost -U postgres >/dev/null 2>&1 && \
    docker logs "$name" 2>&1 | grep -q 'database system is ready to accept connections' && break
  sleep 1
done
sleep 1

POND_PG_TLS_PORT=$port POND_PG_TLS_PASSWORD=$password POND_PG_TLS_CA="$work/ca.crt" \
  POND_PG_TLS_CERT="$work/client.crt" POND_PG_TLS_KEY="$work/client.key" \
  hale test pq/tests/tls_live_test.hl
