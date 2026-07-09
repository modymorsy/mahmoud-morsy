#!/usr/bin/env bash
# Quick Bybit UNIFIED account balance check.
# Requires BYBIT_API_KEY, BYBIT_API_PRIVATE_KEY_PATH, BYBIT_ENV to already
# be set in your shell (see bybit/README.md "One-time setup").
set -euo pipefail

: "${BYBIT_API_KEY:?Set BYBIT_API_KEY (see bybit/README.md)}"
: "${BYBIT_API_PRIVATE_KEY_PATH:?Set BYBIT_API_PRIVATE_KEY_PATH (see bybit/README.md)}"
[[ -r "$BYBIT_API_PRIVATE_KEY_PATH" ]] || { echo "Private key not readable: $BYBIT_API_PRIVATE_KEY_PATH" >&2; exit 1; }

ENV="${BYBIT_ENV:-testnet}"
RECV_WINDOW="${BYBIT_RECV_WINDOW:-5000}"
if [[ "$ENV" == "mainnet" ]]; then
  BASE_URL="https://api.bybit.com"
else
  BASE_URL="https://api-testnet.bybit.com"
fi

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

ret_code="$(echo "$response" | grep -o '"retCode":[0-9]*' | grep -o '[0-9]*' || true)"
if [[ "$ret_code" != "0" ]]; then
  echo "Request failed:" >&2
  echo "$response" >&2
  exit 1
fi

equity="$(echo "$response" | grep -o '"totalEquity":"[^"]*"' | cut -d'"' -f4)"
available="$(echo "$response" | grep -o '"totalAvailableBalance":"[^"]*"' | cut -d'"' -f4)"
wallet="$(echo "$response" | grep -o '"totalWalletBalance":"[^"]*"' | cut -d'"' -f4)"

echo "Bybit ${ENV} — UNIFIED account"
echo "  Total equity:      \$${equity}"
echo "  Wallet balance:     \$${wallet}"
echo "  Available balance:  \$${available}"
