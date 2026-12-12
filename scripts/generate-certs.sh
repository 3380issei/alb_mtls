#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
dir="$root/certs"
mkdir -p "$dir"
cd "$dir"

# --- CA (Trust Store に載せる発行元) ---
openssl req -x509 -sha256 -newkey rsa:4096 \
  -keyout ca.key -out ca.crt -days 365 -nodes \
  -subj "/CN=alb-mtls-lab-ca" \
  -addext "basicConstraints=critical,CA:TRUE" \
  -addext "keyUsage=critical,keyCertSign,cRLSign,digitalSignature"

# --- Client cert (X.509 v3 + clientAuth。ALB mTLS は v1 非対応) ---
cat > client_ext.cnf <<'EOF'
basicConstraints = CA:FALSE
keyUsage = digitalSignature, keyEncipherment
extendedKeyUsage = clientAuth
EOF

openssl req -new -newkey rsa:2048 \
  -keyout client.key -out client.csr -nodes \
  -subj "/CN=alb-mtls-client"

openssl x509 -req -sha256 -days 365 \
  -in client.csr -CA ca.crt -CAkey ca.key \
  -CAcreateserial -out client.crt \
  -extfile client_ext.cnf

# --- Server cert (ACM にインポートし ALB HTTPS に付ける。クライアント証明書とは別物) ---
openssl req -x509 -sha256 -newkey rsa:2048 \
  -keyout server.key -out server.crt -days 365 -nodes \
  -subj "/CN=alb-mtls-test.invalid"

echo
echo "generated files:"
ls -l ca.crt ca.key client.crt client.key server.crt server.key
echo
echo "client cert X.509 version / EKU:"
openssl x509 -in client.crt -noout -text | grep -E 'Version:|Extended Key Usage|TLS Web Client'
