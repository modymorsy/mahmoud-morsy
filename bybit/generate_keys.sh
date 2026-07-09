#!/usr/bin/env bash
# Generates an RSA-2048 key pair for Bybit OpenAPI RSA-SHA256 authentication.
# Bybit expects a PKCS#1 v1.5 signature scheme; a standard PKCS#8-wrapped
# public key (SubjectPublicKeyInfo) is accepted for the "Upload Public Key"
# step in API Management.
#
# Usage: ./generate_keys.sh [output-dir]
set -euo pipefail

OUT_DIR="${1:-./keys}"
mkdir -p "$OUT_DIR"
chmod 700 "$OUT_DIR"

PRIVATE_KEY="$OUT_DIR/bybit_private_key.pem"
PUBLIC_KEY="$OUT_DIR/bybit_public_key.pem"

openssl genrsa -out "$PRIVATE_KEY" 2048
openssl rsa -in "$PRIVATE_KEY" -pubout -out "$PUBLIC_KEY"
chmod 600 "$PRIVATE_KEY"

echo "Private key: $PRIVATE_KEY (keep secret, never commit)"
echo "Public key:  $PUBLIC_KEY (upload to Bybit API Management)"
