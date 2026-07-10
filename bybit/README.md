# Bybit Trade Execution Setup

This repo is configured to use the [bybit-exchange/skills](https://github.com/bybit-exchange/skills)
trading skill, authenticated via RSA-SHA256 (self-generated key pair).

## Authentication method: RSA-SHA256

1. Generate a key pair with `bybit/generate_keys.sh` (uses OpenSSL, RSA-2048,
   PKCS#1 v1.5 signing — matches Bybit's OpenAPI requirement).
2. Upload the **public key** to Bybit under
   API Management → Create New Key → "Connect via RSA" (Bybit binds an API
   key to the uploaded public key).
3. Keep the **private key** local only. Never commit it, paste it into a
   prompt, or check it into version control — `.gitignore` already excludes
   `*.pem`, `*.key`, and `bybit/keys/`.
4. Point the skill at the private key via an environment variable:

   ```bash
   export BYBIT_API_KEY="<key id returned by Bybit>"
   export BYBIT_API_PRIVATE_KEY_PATH="/absolute/path/to/bybit_private_key.pem"
   export BYBIT_ENV="testnet"   # switch to "mainnet" only when ready for real funds
   ```

## One-time setup (so you never retype exports)

Save your credentials to a file that Git Bash loads automatically on every
new terminal:

```bash
mkdir -p ~/.bybit
cat > ~/.bybit/env <<'EOF'
export BYBIT_API_KEY="<your key id>"
export BYBIT_API_PRIVATE_KEY_PATH="$HOME/.bybit/bybit_private_key.pem"
export BYBIT_ENV="mainnet"
EOF
chmod 600 ~/.bybit/env
echo 'source ~/.bybit/env' >> ~/.bashrc
```

Open a new Git Bash window (so `~/.bashrc` reloads), `cd` into the repo, and
from then on just run `./bybit/balance.sh` or `./bybit/verify_connection.sh`
directly — no exports needed.

## Checking your balance

```bash
./bybit/balance.sh
```

Prints total equity / wallet balance / available balance for the UNIFIED
account. Requires network access to Bybit (won't work from inside this
sandbox — run it on your own machine).

## Verifying the connection

Run this on a machine with real network access to Bybit (not inside this
sandbox — outbound calls to `api.bybit.com` are blocked here by network
policy). It checks clock drift and does a read-only RSA-signed auth test:

```bash
export BYBIT_API_KEY="<your key id>"
export BYBIT_API_PRIVATE_KEY_PATH="/absolute/path/to/bybit_private_key.pem"
export BYBIT_ENV="mainnet"   # or "testnet"
./bybit/verify_connection.sh
```

It prints server/local clock drift, then calls
`GET /v5/account/wallet-balance?accountType=UNIFIED` with an RSA-SHA256
signature and reports `retCode`. `retCode: 0` means the public key is
correctly bound to the API key and signing works end to end.

## SLX/USDT momentum strategy (signal-only)

```bash
python3 bybit/slx_strategy.py
```

Fetches public SLX/USDT (linear perpetual) kline data from Bybit — no API
key needed, since market data is public — and prints a `BUY` / `SELL` /
`HOLD` signal. The logic is a Donchian-channel breakout (default 20-candle
lookback) confirmed by an EMA(9)/EMA(21) trend filter, with an ATR-based
stop-loss (1.5x ATR) and take-profit (3x ATR, ~2:1 reward:risk).

This script **never places an order**. It only prints the signal and
suggested levels; acting on it (actually submitting the trade) is a manual
step using your own judgment, and mainnet orders still require the explicit
`CONFIRM` step described above. SLX is a low-liquidity, high-volatility
token — size positions conservatively.

Options: `--symbol`, `--interval` (minutes, or `D`/`W`/`M`), `--lookback`,
`--ema-fast`, `--ema-slow`, `--atr-period`, `--limit`. Run
`python3 bybit/slx_strategy.py --help` for details.

Like the other scripts here, this needs real network access to
`api.bybit.com` and won't work from inside this sandbox — run it on your own
machine.

## Signing

Requests are signed with RSA-SHA256 over:

- GET: `{timestamp}{apiKey}{recvWindow}{queryString}`
- POST: `{timestamp}{apiKey}{recvWindow}{compactJsonBody}`

Signature output is base64-encoded PKCS#1 v1.5.

## Safety rules enforced by the skill

- Mainnet write operations (orders, transfers, etc.) require an explicit
  `CONFIRM` from the user via a confirmation card before execution.
- Testnet operations execute without confirmation.
- API keys/secrets are always masked in output and never hardcoded into
  generated scripts.
- Start on `BYBIT_ENV=testnet` and use a sub-account with a limited balance
  and Read+Trade-only permissions before enabling mainnet trading.
