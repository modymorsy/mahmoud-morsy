#!/usr/bin/env python3
"""Momentum/breakout signal generator for SLX/USDT (Bybit linear perpetual).

Signal-only: this script never places orders. It fetches public kline data
(no API key required), computes a Donchian-channel breakout confirmed by an
EMA trend filter, and prints a BUY / SELL / HOLD signal with a suggested
ATR-based stop-loss and take-profit. Acting on the signal (placing the order)
is a separate, manual step — use the existing bybit/ scripts and follow the
mainnet confirmation rule in bybit/README.md.

Usage:
    python3 bybit/slx_strategy.py
    python3 bybit/slx_strategy.py --symbol SLXUSDT --interval 240 --lookback 20

No environment variables or credentials are required — market data is public.
"""
import argparse
import json
import sys
import urllib.error
import urllib.request

MAINNET_URL = "https://api.bybit.com"
TESTNET_URL = "https://api-testnet.bybit.com"


def fetch_klines(base_url, symbol, interval, limit):
    url = (
        f"{base_url}/v5/market/kline"
        f"?category=linear&symbol={symbol}&interval={interval}&limit={limit}"
    )
    req = urllib.request.Request(url, headers={"User-Agent": "slx-strategy/1.0"})
    with urllib.request.urlopen(req, timeout=15) as resp:
        payload = json.loads(resp.read().decode())

    if payload.get("retCode") != 0:
        raise RuntimeError(f"Bybit API error: {payload.get('retCode')} {payload.get('retMsg')}")

    rows = payload["result"]["list"]
    if not rows:
        raise RuntimeError(f"No kline data returned for {symbol}")

    # Bybit returns newest-first; reverse to chronological order.
    rows = list(reversed(rows))
    candles = [
        {
            "start": int(r[0]),
            "open": float(r[1]),
            "high": float(r[2]),
            "low": float(r[3]),
            "close": float(r[4]),
            "volume": float(r[5]),
        }
        for r in rows
    ]
    return candles


def ema(values, period):
    if len(values) < period:
        return [None] * len(values)
    k = 2 / (period + 1)
    out = [None] * (period - 1)
    seed = sum(values[:period]) / period
    out.append(seed)
    prev = seed
    for v in values[period:]:
        prev = v * k + prev * (1 - k)
        out.append(prev)
    return out


def atr(candles, period):
    trs = []
    for i, c in enumerate(candles):
        if i == 0:
            trs.append(c["high"] - c["low"])
            continue
        prev_close = candles[i - 1]["close"]
        tr = max(
            c["high"] - c["low"],
            abs(c["high"] - prev_close),
            abs(c["low"] - prev_close),
        )
        trs.append(tr)

    if len(trs) < period:
        return [None] * len(trs)

    out = [None] * (period - 1)
    seed = sum(trs[:period]) / period
    out.append(seed)
    prev = seed
    for tr in trs[period:]:
        prev = (prev * (period - 1) + tr) / period
        out.append(prev)
    return out


def donchian(candles, lookback, index):
    """High/low of the `lookback` candles strictly before `index`."""
    start = index - lookback
    if start < 0:
        return None, None
    window = candles[start:index]
    return max(c["high"] for c in window), min(c["low"] for c in window)


def build_signal(candles, lookback, ema_fast_period, ema_slow_period, atr_period):
    closes = [c["close"] for c in candles]
    ema_fast = ema(closes, ema_fast_period)
    ema_slow = ema(closes, ema_slow_period)
    atr_vals = atr(candles, atr_period)

    i = len(candles) - 1
    last = candles[i]
    donchian_high, donchian_low = donchian(candles, lookback, i)

    fast, slow, atr_now = ema_fast[i], ema_slow[i], atr_vals[i]
    if None in (donchian_high, donchian_low, fast, slow, atr_now):
        raise RuntimeError(
            "Not enough candles for the configured lookback/EMA/ATR periods — "
            "increase --limit."
        )

    trend_up = fast > slow
    trend_down = fast < slow
    breakout_up = last["close"] > donchian_high
    breakout_down = last["close"] < donchian_low

    if breakout_up and trend_up:
        signal = "BUY"
        entry = last["close"]
        stop = entry - 1.5 * atr_now
        target = entry + 3 * atr_now
    elif breakout_down and trend_down:
        signal = "SELL"
        entry = last["close"]
        stop = entry + 1.5 * atr_now
        target = entry - 3 * atr_now
    else:
        signal = "HOLD"
        entry = stop = target = None

    return {
        "close": last["close"],
        "ema_fast": fast,
        "ema_slow": slow,
        "donchian_high": donchian_high,
        "donchian_low": donchian_low,
        "atr": atr_now,
        "trend_up": trend_up,
        "trend_down": trend_down,
        "breakout_up": breakout_up,
        "breakout_down": breakout_down,
        "signal": signal,
        "entry": entry,
        "stop": stop,
        "target": target,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--symbol", default="SLXUSDT", help="Trading pair (default: SLXUSDT)")
    parser.add_argument("--interval", default="240", help="Kline interval in minutes, or D/W/M (default: 240 = 4h)")
    parser.add_argument("--lookback", type=int, default=20, help="Donchian channel lookback in candles (default: 20)")
    parser.add_argument("--ema-fast", type=int, default=9, dest="ema_fast", help="Fast EMA period (default: 9)")
    parser.add_argument("--ema-slow", type=int, default=21, dest="ema_slow", help="Slow EMA period (default: 21)")
    parser.add_argument("--atr-period", type=int, default=14, dest="atr_period", help="ATR period (default: 14)")
    parser.add_argument("--limit", type=int, default=200, help="Number of candles to fetch, max 1000 (default: 200)")
    parser.add_argument("--env", choices=["mainnet", "testnet"], default="mainnet",
                         help="Market data source (default: mainnet — real prices; testnet often lacks this symbol)")
    args = parser.parse_args()

    base_url = MAINNET_URL if args.env == "mainnet" else TESTNET_URL

    try:
        candles = fetch_klines(base_url, args.symbol, args.interval, args.limit)
        result = build_signal(candles, args.lookback, args.ema_fast, args.ema_slow, args.atr_period)
    except (urllib.error.URLError, RuntimeError) as exc:
        print(f"Error: {exc}", file=sys.stderr)
        sys.exit(1)

    print(f"== {args.symbol} momentum/breakout signal ({args.env}, interval={args.interval}) ==")
    print(f"Close:            {result['close']:.6g}")
    print(f"EMA{args.ema_fast}/EMA{args.ema_slow}:      {result['ema_fast']:.6g} / {result['ema_slow']:.6g} "
          f"({'uptrend' if result['trend_up'] else 'downtrend' if result['trend_down'] else 'flat'})")
    print(f"Donchian({args.lookback}) hi/lo: {result['donchian_high']:.6g} / {result['donchian_low']:.6g}")
    print(f"ATR({args.atr_period}):          {result['atr']:.6g}")
    print()
    print(f"SIGNAL: {result['signal']}")

    if result["signal"] != "HOLD":
        print(f"  Entry (last close): {result['entry']:.6g}")
        print(f"  Stop-loss (1.5x ATR):  {result['stop']:.6g}")
        print(f"  Take-profit (3x ATR):  {result['target']:.6g}  (~2:1 reward:risk)")
    else:
        print("  No breakout confirmed by trend — no trade suggested this bar.")

    print()
    print("This is a signal only — no order was placed. SLX is a low-liquidity,")
    print("high-volatility token; size any position accordingly and confirm")
    print("execution manually (mainnet orders require explicit CONFIRM per")
    print("bybit/README.md).")


if __name__ == "__main__":
    main()
