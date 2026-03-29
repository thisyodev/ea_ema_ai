# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

This is a **MetaTrader 5 (MT5) Expert Advisor (EA)** for automated gold (XAUUSD) trading. The EA implements an EMA crossover strategy with a dynamic AI-driven stop loss engine, take profit, breakeven stop, and max hold time protection. The sole source file is `EMA_Crossover_EA_v6.mq5`, written in **MQL5** (MetaQuotes Language 5).

## Current Version: v6.0

### Version History Summary

| Ver | Key Change | Result |
|-----|-----------|--------|
| v2 | Original EMA 10/25 | Bug: no bar guard → 11,100 trades/87 days |
| v3 | Bar guard + correct CopyBuffer index | SL unit wrong ($0.50 stop) |
| v4 | SL in USD ($15–$120) | Too few signals (26 trades/27 months), swap drain |
| v5 | EMA 8/21, TP, MaxHoldDays=14 | TP_RR=3.0 too far (4.2% hit rate), avg loss > avg win |
| **v6** | **TP_RR=1.5, SL_Max=$50, Breakeven stop** | **Target: avg win > avg loss** |

## Build & Compile

MQL5 is compiled exclusively through MetaTrader 5's built-in **MetaEditor** — there is no command-line build system.

1. Open MetaEditor from MT5: `Ctrl+E`
2. Open `EMA_Crossover_EA_v6.mq5`
3. Compile: `Ctrl+Shift+F9`
4. The compiled `.ex5` binary is generated automatically in the same directory

**Installation path for MT5:**

```
C:\Users\[YourName]\AppData\Roaming\MetaQuotes\Terminal\[TerminalID]\MQL5\Experts\
```

## Testing

There is no automated test suite. Testing is done through MT5's built-in **Strategy Tester**:

- `View → Strategy Tester` (`Ctrl+R`)
- Select `EMA_Crossover_EA_v6`, symbol `GOLD`, timeframe `H1`
- Use **Every tick** model for the most accurate results
- Recommended test period: 2024.01.01 – present

## Architecture

The EA is entirely contained in `EMA_Crossover_EA_v6.mq5`. It follows MT5's event-driven model:

| Callback | Purpose |
|----------|---------|
| `OnInit()` | Create indicator handles for EMA(8), EMA(21), ATR(14); set magic number |
| `OnTick()` | Main loop — breakeven, trailing, max hold (every tick); bar guard for signals |
| `OnDeinit()` | Release all indicator handles |

**Call flow inside `OnTick()`:**

1. `ManageBreakeven()` — move SL to entry+buffer when profit ≥ trigger (every tick)
2. `ManageTrailingStop()` — trail SL once profit ≥ activation (every tick)
3. `CheckMaxHoldTime()` — force-close if held > MaxHoldDays (every tick)
4. **Bar guard** — `iTime(_Period, 1)` check, remaining logic runs once per closed bar only
5. `CalculateAIStopLoss_USD()` — compute SL in USD and store in `AutoSL_USD`
6. `CheckCloseConditions()` — close on reverse EMA crossover
7. `GenerateSignals()` — detect new EMA(8/21) crossovers
8. `ExecuteTrades()` — open position if signal active and no open position

**AI Stop Loss Engine (`CalculateAIStopLoss_USD`):**

- **Base:** `ATR(14) × ATR_Multiplier(2.0)` → raw USD price distance
- **Factor 1 — Price Action** (`AnalyzePriceAction`): ±10–15% based on recent bar range vs average
- **Factor 2 — Trend Strength** (`AnalyzeTrendStrength`): ±15% based on EMA gap %; strong trend tightens SL
- **Clamp:** bounded by `SL_Min_USD=$15` / `SL_Max_USD=$50`
- Returns USD price distance (used directly as `Ask - AutoSL_USD` for BUY SL)

**Breakeven Stop (`ManageBreakeven`) — v6 NEW:**

- Runs every tick
- BUY: when `Bid ≥ openPrice + Breakeven_Trigger_USD ($15)`, moves SL to `openPrice + Breakeven_Buffer_USD ($2)`
- SELL: when `Ask ≤ openPrice - Breakeven_Trigger_USD`, moves SL to `openPrice - Breakeven_Buffer_USD`
- Fires only once per trade (condition: `currentSL < openPrice` for BUY)
- Prevents losers that "should have been winners" from eating full SL

## Key Input Parameters

All user configuration is through MT5's Inputs tab (no external config files):

```mql5
// Trade Settings
LotSize                = 0.01
MagicNumber            = 20240101

// EMA Settings
EMA_Fast               = 8      // was 10 in v2–v4
EMA_Slow               = 21     // was 25 in v2–v4

// AI Stop Loss (in USD price distance)
UseAIStopLoss          = true
ATR_Period             = 14
ATR_Multiplier         = 2.0
SL_Min_USD             = 15.0   // $15 minimum SL distance
SL_Max_USD             = 50.0   // $50 maximum (was $80 in v5, $120 in v4)

// Take Profit
UseTP                  = true
TP_RR_Ratio            = 1.5    // TP = SL × 1.5 (was 3.0 in v5)

// Breakeven Stop (NEW v6)
UseBreakeven           = true
Breakeven_Trigger_USD  = 15.0   // Move SL to entry when profit ≥ $15
Breakeven_Buffer_USD   = 2.0    // SL = entry + $2 (tiny lock-in profit)

// Max Hold Time
MaxHoldDays            = 14     // Force-close after 14 days (swap protection)

// Trailing Stop
UseTrailingStop        = true
Trail_Activate_USD     = 20.0   // Start trailing when profit ≥ $20
Trail_Distance_USD     = 15.0   // Trail $15 behind price
Trail_Step_USD         = 5.0    // Min $5 improvement to move SL

// Execution
Slippage               = 10
```

## MQL5 Language Notes

- MQL5 syntax resembles C++; uses `#include <Trade\Trade.mqh>` from MT5's standard library
- `Print()` writes to MT5's Journal tab (primary debugging tool)
- Indicator values are fetched via handles (`iMA`, `iATR`) and copied with `CopyBuffer()`
- `CTrade` class handles order execution with magic number filtering
- Bar guard uses `iTime(_Symbol, _Period, 1)` — time of last **closed** bar (index 1)
- EMA buffer: `[0]` = forming bar (skip), `[1]` = last closed bar ✓, `[2]` = bar before ✓
- ATR fetched at index 1 (closed bar) for stability
- All SL/TP distances are in USD price units (not pips/points)
  - Gold: 1 point = $0.01, so $15 = 1500 points
  - SL set as: `Ask - AutoSL_USD` (BUY) / `Bid + AutoSL_USD` (SELL)

## Known Issues Fixed Per Version

| Bug | Fixed In | Description |
|-----|----------|-------------|
| No bar guard | v3 | `OnTick()` checked crossover every tick → 11,100 trades |
| CopyBuffer index wrong | v3 | `[1]`=forming used as signal source → noise |
| SL unit = points not USD | v4 | `50 points × 0.01 = $0.50` → instant stop out |
| No magic number | v3 | EA competed with manual trades |
| Trailing activation wrong unit | v4 | `100 points = $1.00` → never actually activated |
| Too few signals | v5 | EMA 10/25 → 26 trades/27 months; fixed with EMA 8/21 |
| Swap drain (528-day trade) | v5 | MaxHoldDays=14 added |
| TP too far (4.2% hit rate) | v6 | TP_RR 3.0 → 1.5 |
| Avg loss > avg win | v6 | SL_Max $80→$50 + Breakeven stop added |
