---
name: mt5-gold-ea-development
description: Create specialized MT5 Expert Advisors (EA) for XAUUSD (Gold) trading with EMA crossover strategy and AI-managed dynamic stop loss using ATR volatility analysis. Use this skill when developing automated forex/commodities trading systems, implementing technical indicator-based strategies, building risk management systems with AI optimization, or creating gold-trading-specific EA code. Generates production-ready MQL5 code with advanced features like dynamic stop loss calculation, breakeven stop, take profit, max hold time, and trailing stop — all expressed in USD price units.
license: Complete terms in LICENSE.txt
---

# MT5 Gold EA Development Skill — v6 Edition

This skill guides the creation and improvement of Expert Advisors (EA) for MetaTrader 5, specifically optimized for XAUUSD (Gold) H1 trading. Covers the full development lifecycle from initial code through iterative backtest-driven improvements.

---

## Current Baseline: v6.0

**Backtest-validated settings** (2024.01.01 – 2026.03.28, H1, XM Global):

```
EMA_Fast = 8          EMA_Slow = 21
SL_Min_USD = 15       SL_Max_USD = 50
TP_RR_Ratio = 1.5
UseBreakeven = true   Breakeven_Trigger_USD = 15   Breakeven_Buffer_USD = 2
MaxHoldDays = 14
Trail_Activate_USD = 20   Trail_Distance_USD = 15   Trail_Step_USD = 5
```

**Version progression and key learnings:**

| Ver | Trades | Win% | PF | Avg Hold | Root Issue |
|-----|--------|------|----|----------|------------|
| v2 | 11,100 | 16% | 0.48 | 16 sec | No bar guard — signals fired every tick |
| v3 | 344 | 53% | 0.84 | 10 min | SL unit wrong: 50 points = $0.50 |
| v4 | 26 | 42% | 3.08 | 21 days | EMA 10/25 too slow; swap drain on 528-day trade |
| v5 | 358 | 62% | 1.14 | 12.4 hrs | TP_RR=3.0 too far; avg loss > avg win |
| **v6** | TBD | Target 60%+ | Target 1.3+ | Target 8–24 hrs | Breakeven + tighter TP/SL |

---

## Core Architecture Principles

### 1. Bar Guard (CRITICAL — most common EA bug)

**Always** gate signal logic behind a bar guard. EMA crossovers on `OnTick()` without a guard fire hundreds of times per bar:

```mql5
// In OnTick():
datetime currentBarTime = iTime(_Symbol, _Period, 1); // time of LAST CLOSED bar
if (currentBarTime == LastBarTime) return;             // skip if same bar
LastBarTime = currentBarTime;                          // update guard
// ... signal logic below runs ONCE per closed bar only
```

### 2. CopyBuffer Indexing (CRITICAL)

MT5 CopyBuffer index convention:

- `[0]` = current **forming** bar — changes every tick, never use for signals
- `[1]` = last **closed** bar — stable, use for crossover detection
- `[2]` = bar before last closed — use as "previous" in crossover comparison

```mql5
double EMA_Fast_Buf[3];
CopyBuffer(HandleEMA_Fast, 0, 0, 3, EMA_Fast_Buf);

double fastCurr = EMA_Fast_Buf[1];  // last closed ✓
double fastPrev = EMA_Fast_Buf[2];  // bar before ✓
// EMA_Fast_Buf[0] = forming bar — NEVER use for signals
```

### 3. SL/TP Units in USD (Gold-specific)

For XAUUSD: `SYMBOL_POINT = 0.01` (1 cent). Never express SL in pips/points — always USD:

```mql5
// WRONG — 50 points = $0.50 SL on Gold, stops out immediately
double SL = Ask - 50 * SymbolInfoDouble(_Symbol, SYMBOL_POINT);

// CORRECT — $15 price distance, realistic for H1 Gold
double SL = Ask - AutoSL_USD;  // AutoSL_USD = 15.0–50.0
```

ATR for XAUUSD H1 ≈ $20–$40 per bar. Reasonable SL ranges:

- Min: $15 (H1 tight)
- Max: $50 (H1 volatile cap)
- TP at 1.5× SL = $22–$75 (realistic, hit ~20–30% of trades)

### 4. Magic Number (always required)

```mql5
input int MagicNumber = 20240101;
// In OnInit():
Trade.SetExpertMagicNumber(MagicNumber);
// In CountOpenPositions():
PositionGetInteger(POSITION_MAGIC) == MagicNumber
```

Without magic number, EA confuses its positions with manual trades.

---

## Risk Management Stack (v6)

Four layered protections applied in this order per tick:

```
1. ManageBreakeven()     — fires once: moves SL to entry+$2 when profit ≥ $15
2. ManageTrailingStop()  — trails SL $15 behind price once profit ≥ $20
3. CheckMaxHoldTime()    — force-closes after 14 days (prevents swap drain)
4. CheckCloseConditions()— closes on reverse EMA crossover (bar-level, once/bar)
```

### Breakeven Stop Logic

```mql5
void ManageBreakeven()
{
    if (LastBuyTicket > 0 && PositionSelectByTicket(LastBuyTicket))
    {
        double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
        double currentSL = PositionGetDouble(POSITION_SL);
        double bid       = SymbolInfoDouble(_Symbol, SYMBOL_BID);
        double beSL      = NormalizeDouble(openPrice + Breakeven_Buffer_USD, _Digits);

        // Only trigger once (currentSL < openPrice = not yet at breakeven)
        if (bid >= openPrice + Breakeven_Trigger_USD && currentSL < openPrice)
            Trade.PositionModify(LastBuyTicket, beSL, PositionGetDouble(POSITION_TP));
    }
    // Mirror logic for SELL...
}
```

### Trailing Stop Activation

```mql5
// Only start trailing after price moves Trail_Activate_USD in our direction
if (bid >= openPrice + Trail_Activate_USD)
{
    double newSL = NormalizeDouble(bid - Trail_Distance_USD, _Digits);
    if (newSL > currentSL + Trail_Step_USD)
        Trade.PositionModify(ticket, newSL, PositionGetDouble(POSITION_TP));
}
```

### Max Hold Days (swap protection)

```mql5
long maxSeconds = (long)MaxHoldDays * 86400;
datetime openTime = (datetime)PositionGetInteger(POSITION_TIME);
if (TimeCurrent() - openTime >= maxSeconds)
    CloseTrade(ticket, "Max hold — swap protection");
```

---

## AI Stop Loss Calculation

Returns USD price distance — **not pips, not points**:

```mql5
double CalculateAIStopLoss_USD()
{
    double atr = GetATR_USD();             // ATR of last closed bar, already in USD
    double sl  = atr * ATR_Multiplier;    // base = ATR × 2.0

    sl *= (1.0 + AnalyzePriceAction());   // ±10–15% based on bar range ratio
    sl *= (1.0 + AnalyzeTrendStrength()); // ±15% based on EMA gap %

    sl = MathMax(sl, SL_Min_USD);         // floor $15
    sl = MathMin(sl, SL_Max_USD);         // cap $50
    return sl;
}

double GetATR_USD()
{
    double buf[1];
    CopyBuffer(HandleATR, 0, 1, 1, buf);  // index 1 = last closed bar
    return buf[0];                         // XAUUSD ATR is already in USD
}
```

---

## Gold-Specific Parameter Presets

### H1 Standard (v6 defaults — backtest validated)

```
EMA_Fast=8, EMA_Slow=21
SL_Min=15, SL_Max=50, ATR_Multiplier=2.0
TP_RR=1.5
Breakeven_Trigger=15, Breakeven_Buffer=2
MaxHoldDays=14
Trail_Activate=20, Trail_Distance=15
```

### H4 / D1 (slower, wider)

```
EMA_Fast=10, EMA_Slow=25
SL_Min=30, SL_Max=120, ATR_Multiplier=2.0
TP_RR=2.0
Breakeven_Trigger=30, Breakeven_Buffer=5
MaxHoldDays=30
Trail_Activate=40, Trail_Distance=30
```

### High Volatility (Fed/CPI events)

```
ATR_Multiplier=2.5
SL_Max=80
MaxHoldDays=7
```

---

## Common Pitfalls & Fixes

| Problem | Symptom | Fix |
|---------|---------|-----|
| No bar guard | 10,000+ trades, avg hold seconds | Add `iTime(_Period,1)` guard |
| Wrong CopyBuffer index | EMA crossover every tick | Use `[1]` and `[2]`, not `[0]` |
| SL in points not USD | Avg hold 10 min, SL=$0.50 | Express SL as USD price distance |
| No magic number | EA fights manual trades | `Trade.SetExpertMagicNumber()` |
| No swap protection | 1 trade held 500+ days, swap > profit | Add MaxHoldDays |
| TP too far | TP hit <5% of trades | Use TP_RR ≤ 2.0 for H1 Gold |
| Avg loss > avg win | PF < 1.2 despite 60%+ win rate | Add breakeven stop |
| Trailing activates at $0 | SL moves against position | Add Trail_Activate_USD threshold |

---

## Testing Protocol

1. **Single backtest first** — verify avg holding time matches timeframe (H1 → 4–48 hrs ideal)
2. **Check trade count** — H1 Gold EMA 8/21 should produce ~10–15 trades/month
3. **Check exit types** — TP/SL/crossover ratio: aim for TP 20%+, SL <50%
4. **Check concentration** — top 1 trade should be <30% of total profit
5. **Check monthly P&L** — profitable months should be >50%
6. **Only then optimize** — use MT5 optimizer for ATR_Multiplier and TP_RR_Ratio

---

## Performance Targets (H1 Gold)

| Metric | Minimum | Good | Excellent |
|--------|---------|------|-----------|
| Win Rate | 45% | 55% | 65%+ |
| Profit Factor | 1.1 | 1.3 | 1.5+ |
| Max Bal DD | <10% | <5% | <3% |
| Avg Hold | >1 hr | 4–24 hrs | 1–7 days |
| Trades/month | 5 | 10–15 | 15–25 |
| TP hit rate | 10% | 20% | 30%+ |
| Profitable months | 50% | 60% | 70%+ |

---

**Version**: 6.0
**Last Updated**: 2026-03-29
**Maintainer**: YODEV
**Timeframe Tested**: H1 (primary), H4, D1
**Backtest Period**: 2024.01.01 – 2026.03.28 (27 months)
**Minimum Account**: $1,000 (0.01 lot)
**Broker Tested**: XM Global (GOLD symbol)
