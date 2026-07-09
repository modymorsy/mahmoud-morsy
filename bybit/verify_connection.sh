#!/usr/bin/env bash
# Runs Bybit OpenAPI "Step 3" connection verification with RSA-SHA256 auth:
#   1. Clock sync check against GET /v5/market/time
#   2. Auth test against GET /v5/account/wallet-balance?accountType=UNIFIED
#
# Run this on a machine that actually has network access to Bybit.
# Never hardcode key material here — everything comes from env vars.
#
# Required env vars:
#   BYBIT_API_KEY                 API key id (bound to the uploaded public key)
#   BYBIT_API_PRIVATE_KEY_PATH    Path to the local RSA private key (PEM)
# Optional:
#   BYBIT_ENV                     "testnet" (default) or "mainnet"
#   BYBIT_RECV_WINDOW             Default 5000 (ms)
set -euo pipefail

: "${BYBIT_API_KEY:?Set BYBIT_API_KEY}"
: "${BYBIT_API_PRIVATE_KEY_PATH:?Set BYBIT_API_PRIVATE_KEY_PATH}"
[[ -r "$BYBIT_API_PRIVATE_KEY_PATH" ]] || { echo "Private key not readable: $BYBIT_API_PRIVATE_KEY_PATH" >&2; exit 1; }

ENV="${BYBIT_ENV:-testnet}"
RECV_WINDOW="${BYBIT_RECV_WINDOW:-5000}"

if [[ "$ENV" == "mainnet" ]]; then
  BASE_URL="https://api.bybit.com"
else
  BASE_URL="https://api-testnet.bybit.com"
fi

masked_key="${BYBIT_API_KEY:0:5}...${BYBIT_API_KEY: -4}"
echo "== Bybit connection verification (${ENV}) =="
echo "API key: ${masked_key}"

# --- Step 1: clock sync ---
time_resp="$(curl -sS -m 15 "${BASE_URL}/v5/market/time")"
server_sec="$(echo "$time_resp" | grep -o '"timeSecond":"[0-9]*"' | grep -o '[0-9]*')"
local_sec="$(date +%s)"

if [[ -z "$server_sec" ]]; then
  echo "Could not reach ${BASE_URL}/v5/market/time. Response: $time_resp" >&2
  exit 1
fi

drift=$(( local_sec - server_sec ))
drift_abs=${drift#-}
echo "Server time: ${server_sec}s | Local time: ${local_sec}s | Drift: ${drift}s"
if (( drift_abs > 5 )); then
  echo "Clock drift exceeds 5s. Sync your system clock before continuing." >&2
  exit 1
fi
echo "Clock sync OK."

# --- Step 2: RSA-signed auth test ---
timestamp_ms="$(($(date +%s%N)/1000000))"
query_string="accountType=UNIFIED"
sign_str="${timestamp_ms}${BYBIT_API_KEY}${RECV_WINDOW}${query_string}"

signature="$(printf '%s' "$sign_str" \
  | openssl dgst -sha256 -sign "$BYBIT_API_PRIVATE_KEY_PATH" \
  | openssl base64 -A)"

response="$(curl -sS -m 15 \
  -H "X-BAPI-API-KEY: ${BYBIT_API_KEY}" \
  -H "X-BAPI-TIMESTAMP: ${timestamp_ms}" \
  -H "X-BAPI-SIGN: ${signature}" \
  -H "X-BAPI-SIGN-TYPE: 2" \
  -H "X-BAPI-RECV-WINDOW: ${RECV_WINDOW}" \
  "${BASE_URL}/v5/account/wallet-balance?${query_string}")"

echo "Auth test response:"
echo "$response"

ret_code="$(echo "$response" | grep -o '"retCode":[0-9]*' | grep -o '[0-9]*' || true)"
if [[ "$ret_code" == "0" ]]; then
  echo "Auth OK — RSA signing verified against ${ENV}."
else
  echo "Auth test did not return retCode 0. Check retCode/retMsg above." >&2
  echo "Common causes: public key not uploaded/bound to this API key, wrong BYBIT_ENV, or insufficient permissions." >&2
  exit 1
fi
