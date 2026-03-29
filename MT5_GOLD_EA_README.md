# MT5 Gold EA — EMA Crossover with AI Risk Management

**Version**: 6.0
**Symbol**: XAUUSD (Gold) / GOLD
**Strategy**: EMA(8) × EMA(21) Crossover — H1 Optimized
**Risk Stack**: AI Dynamic SL · Take Profit · Breakeven Stop · Trailing Stop · Max Hold Days
**Backtest**: 2024.01.01–2026.03.28 · H1 · XM Global · 99% quality

---

## What's New in v6

| Feature | v5 | v6 |
|---------|----|----|
| `TP_RR_Ratio` | 3.0 (TP hit 4.2%) | **1.5** (target 20%+) |
| `SL_Max_USD` | $80 | **$50** (cap big losers) |
| Breakeven Stop | — | **NEW** — SL moves to entry+$2 after +$15 profit |

---

## Key Features

✅ **EMA 8/21 Crossover** — generates ~13 trades/month on H1 Gold
✅ **AI Stop Loss (USD-based)** — ATR×2 clamped to $15–$50, expressed as price distance
✅ **Take Profit** — TP = SL × 1.5 (R:R 1:1.5), closes trade before reversal
✅ **Breakeven Stop** — moves SL to entry after +$15 profit, eliminates breakeven losers
✅ **Trailing Stop** — activates at +$20, trails $15 behind price
✅ **Max Hold Days = 14** — force-closes to prevent swap drain on long-held positions
✅ **Magic Number** — isolates EA positions from manual trades
✅ **Bar Guard** — signals fire once per closed bar (not every tick)

---

## AI Stop Loss System

Three-factor dynamic SL, **all in USD price distance**:

```
Base SL = ATR(14, closed bar) × 2.0
        ↓
× Price Action factor  (±10–15% based on recent bar range vs average)
        ↓
× Trend Strength factor (±15% based on EMA(8/21) gap %)
        ↓
Clamp: $15 minimum  ←→  $50 maximum
```

Gold H1 ATR ≈ $20–$35/bar → Base SL typically $20–$50 → TP at $30–$75

---

## Input Parameters

### Trade Settings

| Parameter | Value | Description |
|-----------|-------|-------------|
| `LotSize` | 0.01 | Lot per trade (~$1/pip) |
| `MagicNumber` | 20240101 | EA identifier |

### EMA Settings

| Parameter | Value | Description |
|-----------|-------|-------------|
| `EMA_Fast` | 8 | Fast EMA period |
| `EMA_Slow` | 21 | Slow EMA period |

### AI Stop Loss (in USD)

| Parameter | Value | Description |
|-----------|-------|-------------|
| `UseAIStopLoss` | true | Enable AI dynamic SL |
| `ATR_Period` | 14 | ATR lookback bars |
| `ATR_Multiplier` | 2.0 | SL multiplier |
| `SL_Min_USD` | 15.0 | Min SL distance ($15) |
| `SL_Max_USD` | 50.0 | Max SL distance ($50) |

### Take Profit

| Parameter | Value | Description |
|-----------|-------|-------------|
| `UseTP` | true | Enable take profit |
| `TP_RR_Ratio` | 1.5 | TP = SL × 1.5 |

### Breakeven Stop (NEW v6)

| Parameter | Value | Description |
|-----------|-------|-------------|
| `UseBreakeven` | true | Enable breakeven protection |
| `Breakeven_Trigger_USD` | 15.0 | Move SL to entry when profit ≥ $15 |
| `Breakeven_Buffer_USD` | 2.0 | SL = entry + $2 (tiny lock-in) |

### Max Hold Time

| Parameter | Value | Description |
|-----------|-------|-------------|
| `MaxHoldDays` | 14 | Force-close after 14 days |

### Trailing Stop (in USD)

| Parameter | Value | Description |
|-----------|-------|-------------|
| `UseTrailingStop` | true | Enable trailing stop |
| `Trail_Activate_USD` | 20.0 | Start trailing when profit ≥ $20 |
| `Trail_Distance_USD` | 15.0 | Trail $15 behind price |
| `Trail_Step_USD` | 5.0 | Min $5 step to move SL |

### Execution

| Parameter | Value | Description |
|-----------|-------|-------------|
| `Slippage` | 10 | Slippage in points |

---

## Trading Logic

### Entry Signals (bar-level, once per closed H1 bar)

**BUY**: EMA(8) crosses ABOVE EMA(21) on last closed bar

```
fastPrev <= slowPrev  AND  fastCurr > slowCurr
→ Open BUY at Ask
  SL = Ask − AutoSL_USD
  TP = Ask + AutoSL_USD × 1.5
```

**SELL**: EMA(8) crosses BELOW EMA(21) on last closed bar

```
fastPrev >= slowPrev  AND  fastCurr < slowCurr
→ Open SELL at Bid
  SL = Bid + AutoSL_USD
  TP = Bid − AutoSL_USD × 1.5
```

### Exit Priority (per tick)

1. **Breakeven** — SL to entry+$2 when +$15 profit (fires once)
2. **Trailing Stop** — trails when +$20 profit, $15 behind
3. **Max Hold** — force close after 14 days
4. **Reverse Crossover** — EMA crosses back (bar-level)
5. **SL hit** — price reaches stop loss
6. **TP hit** — price reaches take profit

### Position Rules

- Max 1 active position at any time
- Fixed lot size — no Martingale, no scaling
- Magic number isolates from manual trades

---

## Installation

1. Copy `EMA_Crossover_EA_v6.mq5` to:

   ```
   C:\Users\[Name]\AppData\Roaming\MetaQuotes\Terminal\[ID]\MQL5\Experts\
   ```

2. Compile in MetaEditor (`Ctrl+E` → open file → `Ctrl+Shift+F9`)

3. Attach to GOLD/XAUUSD H1 chart in MT5

4. Verify Journal tab shows:

   ```
   ✅ EMA Crossover EA v6.0 Initialized
   EMA: 8/21
   AI SL: $15–$50
   TP: ON  RR: 1.5×
   Breakeven: ON  Trigger: $15
   ```

---

## Backtest Setup

```
Symbol:     GOLD / XAUUSD
Period:     H1
Date:       2024.01.01 – present
Model:      Every tick
Deposit:    $10,000
Leverage:   1:100
```

---

## Performance History

| Version | Period | Trades | Win% | Net P&L | PF | Max DD | Avg Hold |
|---------|--------|--------|------|---------|----|--------|---------|
| v3 (H1) | 3 mo | 344 | 53% | −$61 | 0.84 | 0.69% | 10 min |
| v4 (H1) | 27 mo | 26 | 42% | +$351 | 3.08 | 1.19% | 21 days |
| v5 (H1) | 27 mo | 358 | 62% | +$414 | 1.14 | 3.67% | 12.4 hrs |
| **v6** | 27 mo | TBD | TBD | TBD | TBD | TBD | TBD |

**Target for v6**: PF > 1.3, avg win > avg loss, TP hit rate > 20%

---

## Code Architecture

```
EMA_Crossover_EA_v6.mq5
├─ Input Parameters (grouped)
├─ Global Variables
├─ OnInit()                    — create indicators, set magic number
├─ OnDeinit()                  — release indicator handles
├─ OnTick()                    — main loop
│   ├─ ManageBreakeven()       — every tick: move SL to entry [NEW v6]
│   ├─ ManageTrailingStop()    — every tick: trail SL
│   ├─ CheckMaxHoldTime()      — every tick: force-close if > 14 days
│   ├─ [bar guard]             — iTime(_Period,1) check
│   ├─ CalculateAIStopLoss_USD() — once per bar
│   ├─ CheckCloseConditions()  — once per bar: reverse crossover exit
│   ├─ GenerateSignals()       — once per bar: detect new crossover
│   └─ ExecuteTrades()         — once per bar: open if signal
├─ OpenBuyTrade()
├─ OpenSellTrade()
├─ CloseTrade()
├─ CalculateAIStopLoss_USD()
├─ GetATR_USD()
├─ AnalyzePriceAction()
├─ AnalyzeTrendStrength()
└─ CountOpenPositions()
```

---

## Troubleshooting

### No trades generating

- Check `EMA_Fast=8`, `EMA_Slow=21` in Inputs tab
- Verify `Allow Algorithmic Trading` is enabled
- Check Journal tab for "BUY/SELL SIGNAL" messages
- Ensure chart is GOLD/XAUUSD H1

### Avg hold time too short (< 1 hr)

- Indicates bar guard not working — re-compile and reload
- Check that `EMA_Crossover_EA_v6` (not v4/v5) is loaded

### Too many SL hits

- Increase `ATR_Multiplier` to 2.5
- Reduce `SL_Min_USD` to allow ATR to set natural SL

### Large single losses

- `SL_Max_USD` capped at $50 — check this hasn't been changed
- Verify `UseBreakeven = true`

---

## Disclaimers

⚠️ **Risk Warning**: Trading involves risk of loss. Past backtest results do not guarantee future performance.
⚠️ **Demo First**: Always test on a demo account before live trading.
⚠️ **Market Conditions**: EA performance varies — works best in trending markets.

---

## Version History

### v6.0 — Current

- TP_RR_Ratio: 3.0 → **1.5** (TP hit rate 4.2% → target 20%+)
- SL_Max_USD: $80 → **$50** (cap single-trade losses)
- **Added Breakeven Stop** (`UseBreakeven`, `Breakeven_Trigger_USD`, `Breakeven_Buffer_USD`)

### v5.0

- EMA periods: 10/25 → 8/21 (26 → 358 trades over 27 months)
- Added Take Profit (`UseTP`, `TP_RR_Ratio = 3.0`)
- Added Max Hold Days (`MaxHoldDays = 14`) — prevents swap drain
- Trailing stop activation corrected to USD units

### v4.0

- SL expressed in USD price distance (`SL_Min_USD`, `SL_Max_USD`) — was raw points
- Trailing stop activation threshold corrected
- Contract size from `SYMBOL_TRADE_CONTRACT_SIZE` instead of hardcoded 100

### v3.0

- Added bar guard (`iTime(_Period,1)` check) — fixed 11,100 trades/87 days
- Fixed CopyBuffer indexing — use `[1]` and `[2]` for closed bars
- Added Magic Number
- ATR fetched from closed bar (index 1)

### v2.0

- AI Dynamic Stop Loss (ATR + Price Action + Trend Strength)
- Gold XAUUSD optimization
- Trailing Stop (with unit bugs, fixed in v4)

### v1.0

- Basic EMA crossover, fixed 50-pip stop loss

---

**Last Updated**: 2026-03-29
**Tested On**: XAUUSD/GOLD H1
**Broker**: XM Global (MT5)
**Minimum Account**: $1,000
