//+------------------------------------------------------------------+
//|              EMA Crossover EA for MT5  v5.0                      |
//|              XAUUSD (Gold) — H1 Optimized                        |
//|                                                                  |
//|  CHANGELOG v5.0 (fixes from v4 2-year backtest):                |
//|  [1] EMA_Fast  10 → 8   / EMA_Slow 25 → 21  (more signals)     |
//|  [2] Added Take Profit  TP = SL × TP_RR_Ratio  (default 3×)    |
//|  [3] Added MaxHoldDays = 14  (force-close before swap drains)   |
//|  [4] SL_Max_USD  120 → 80   (tighter cap on volatile days)      |
//|  [5] Trail_Activate_USD  25 → 20  (trail sooner)                |
//|  [6] Trail_Distance_USD  20 → 15  (tighter trail)               |
//|  [7] Version string + comment updated                            |
//+------------------------------------------------------------------+

#property copyright "Copyright 2024"
#property link      "https://example.com"
#property version   "5.00"                    // [7] was "4.00"

#include <Trade\Trade.mqh>

//--- Input Parameters
input group "=== Trade Settings ==="
input double LotSize         = 0.01;
input int    MagicNumber     = 20240101;

input group "=== EMA Settings ==="
input int    EMA_Fast        = 8;             // [1] was 10
input int    EMA_Slow        = 21;            // [1] was 25

input group "=== AI Stop Loss (in USD) ==="
input bool   UseAIStopLoss   = true;
input int    ATR_Period      = 14;
input double ATR_Multiplier  = 2.0;
input double SL_Min_USD      = 15.0;         // unchanged
input double SL_Max_USD      = 80.0;         // [4] was 120.0

input group "=== Take Profit ==="
input bool   UseTP           = true;          // [2] NEW — enable/disable TP
input double TP_RR_Ratio     = 3.0;          // [2] NEW — TP = SL distance × 3.0

input group "=== Max Hold Time ==="
input int    MaxHoldDays     = 14;            // [3] NEW — force-close after 14 days

input group "=== Trailing Stop (in USD) ==="
input bool   UseTrailingStop     = true;
input double Trail_Activate_USD  = 20.0;     // [5] was 25.0
input double Trail_Distance_USD  = 15.0;     // [6] was 20.0
input double Trail_Step_USD      = 5.0;      // unchanged

input group "=== Execution ==="
input int    Slippage        = 10;

//--- Global Variables
int    HandleEMA_Fast   = INVALID_HANDLE;
int    HandleEMA_Slow   = INVALID_HANDLE;
int    HandleATR        = INVALID_HANDLE;

double EMA_Fast_Buf[3];
double EMA_Slow_Buf[3];

bool   BuySignalActive  = false;
bool   SellSignalActive = false;

ulong  LastBuyTicket    = 0;
ulong  LastSellTicket   = 0;

datetime LastBarTime    = 0;
double   AutoSL_USD     = 20.0;

CTrade Trade;

//+------------------------------------------------------------------+
//| OnInit                                                           |
//+------------------------------------------------------------------+
int OnInit()
{
    HandleEMA_Fast = iMA(_Symbol, _Period, EMA_Fast, 0, MODE_EMA, PRICE_CLOSE);
    HandleEMA_Slow = iMA(_Symbol, _Period, EMA_Slow, 0, MODE_EMA, PRICE_CLOSE);
    HandleATR      = iATR(_Symbol, _Period, ATR_Period);

    if (HandleEMA_Fast == INVALID_HANDLE ||
        HandleEMA_Slow == INVALID_HANDLE ||
        HandleATR      == INVALID_HANDLE)
    {
        Alert("❌ EA v5: Failed to create indicators!");
        return INIT_FAILED;
    }

    Trade.SetExpertMagicNumber(MagicNumber);
    Trade.SetDeviationInPoints(Slippage);

    double contractSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_CONTRACT_SIZE);

    Print("════════════════════════════════════════");
    Print("✅ EMA Crossover EA v5.0 Initialized");  // [7]
    Print("Symbol: ", _Symbol, "  TF: ", EnumToString(_Period));
    Print("EMA: ", EMA_Fast, "/", EMA_Slow);        // shows 8/21
    Print("Contract size: ", contractSize);
    Print("AI SL: ", UseAIStopLoss ? "ON" : "OFF",
          "  Range: $", SL_Min_USD, "–$", SL_Max_USD);
    Print("TP: ", UseTP ? "ON" : "OFF",
          "  RR Ratio: ", TP_RR_Ratio, "×");        // [2]
    Print("Max Hold: ", MaxHoldDays, " days");       // [3]
    Print("Trailing: ", UseTrailingStop ? "ON" : "OFF",
          "  Activate: $", Trail_Activate_USD,
          "  Dist: $", Trail_Distance_USD);
    Print("Magic: ", MagicNumber);
    Print("════════════════════════════════════════");

    return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| OnDeinit                                                         |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
    if (HandleEMA_Fast != INVALID_HANDLE) IndicatorRelease(HandleEMA_Fast);
    if (HandleEMA_Slow != INVALID_HANDLE) IndicatorRelease(HandleEMA_Slow);
    if (HandleATR      != INVALID_HANDLE) IndicatorRelease(HandleATR);
    Print("EA v5.0 deinitialized.");               // [7]
}

//+------------------------------------------------------------------+
//| OnTick                                                           |
//+------------------------------------------------------------------+
void OnTick()
{
    if (Bars(_Symbol, _Period) < 50) return;

    if (CopyBuffer(HandleEMA_Fast, 0, 0, 3, EMA_Fast_Buf) < 3) return;
    if (CopyBuffer(HandleEMA_Slow, 0, 0, 3, EMA_Slow_Buf) < 3) return;

    // Trailing stop — every tick
    if (UseTrailingStop) ManageTrailingStop();

    // [3] Max hold check — every tick (time-based, must run frequently)
    CheckMaxHoldTime();

    // Bar guard
    datetime currentBarTime = iTime(_Symbol, _Period, 1);
    if (currentBarTime == LastBarTime) return;
    LastBarTime = currentBarTime;

    if (UseAIStopLoss)
        AutoSL_USD = CalculateAIStopLoss_USD();

    CheckCloseConditions();
    GenerateSignals();
    ExecuteTrades();
}

//+------------------------------------------------------------------+
//| CheckMaxHoldTime — [3] NEW: force-close if held > MaxHoldDays   |
//+------------------------------------------------------------------+
void CheckMaxHoldTime()
{
    long maxSeconds = (long)MaxHoldDays * 86400;

    if (LastBuyTicket > 0 && PositionSelectByTicket(LastBuyTicket))
    {
        datetime openTime = (datetime)PositionGetInteger(POSITION_TIME);
        if (TimeCurrent() - openTime >= maxSeconds)
        {
            Print("⏰ MAX HOLD REACHED | BUY Ticket:", LastBuyTicket,
                  " Held:", (TimeCurrent()-openTime)/86400, " days");
            CloseTrade(LastBuyTicket, "Max hold days — swap protection");
            LastBuyTicket = 0;
        }
    }

    if (LastSellTicket > 0 && PositionSelectByTicket(LastSellTicket))
    {
        datetime openTime = (datetime)PositionGetInteger(POSITION_TIME);
        if (TimeCurrent() - openTime >= maxSeconds)
        {
            Print("⏰ MAX HOLD REACHED | SELL Ticket:", LastSellTicket,
                  " Held:", (TimeCurrent()-openTime)/86400, " days");
            CloseTrade(LastSellTicket, "Max hold days — swap protection");
            LastSellTicket = 0;
        }
    }
}

//+------------------------------------------------------------------+
//| GenerateSignals                                                  |
//+------------------------------------------------------------------+
void GenerateSignals()
{
    BuySignalActive  = false;
    SellSignalActive = false;

    double fastCurr = EMA_Fast_Buf[1];
    double slowCurr = EMA_Slow_Buf[1];
    double fastPrev = EMA_Fast_Buf[2];
    double slowPrev = EMA_Slow_Buf[2];

    if (fastPrev <= slowPrev && fastCurr > slowCurr)
    {
        BuySignalActive = true;
        Print("════════════════════════════════════════");
        Print("🔔 BUY SIGNAL | ", TimeToString(LastBarTime));
        Print("EMA", EMA_Fast, "[1]=", DoubleToString(fastCurr,2),
              "  EMA", EMA_Slow, "[1]=", DoubleToString(slowCurr,2));
        Print("SL: $", DoubleToString(AutoSL_USD,2),
              "  TP: $", DoubleToString(AutoSL_USD * TP_RR_Ratio,2)); // [2]
        Print("════════════════════════════════════════");
    }

    if (fastPrev >= slowPrev && fastCurr < slowCurr)
    {
        SellSignalActive = true;
        Print("════════════════════════════════════════");
        Print("🔔 SELL SIGNAL | ", TimeToString(LastBarTime));
        Print("EMA", EMA_Fast, "[1]=", DoubleToString(fastCurr,2),
              "  EMA", EMA_Slow, "[1]=", DoubleToString(slowCurr,2));
        Print("SL: $", DoubleToString(AutoSL_USD,2),
              "  TP: $", DoubleToString(AutoSL_USD * TP_RR_Ratio,2)); // [2]
        Print("════════════════════════════════════════");
    }
}

//+------------------------------------------------------------------+
//| CheckCloseConditions                                             |
//+------------------------------------------------------------------+
void CheckCloseConditions()
{
    double fastCurr = EMA_Fast_Buf[1];
    double slowCurr = EMA_Slow_Buf[1];
    double fastPrev = EMA_Fast_Buf[2];
    double slowPrev = EMA_Slow_Buf[2];

    if (LastBuyTicket > 0)
    {
        if (fastPrev >= slowPrev && fastCurr < slowCurr)
        {
            Print("🔔 CLOSE BUY — reverse crossover | ", TimeToString(LastBarTime));
            CloseTrade(LastBuyTicket, "BUY closed — reverse EMA cross");
            LastBuyTicket   = 0;
            BuySignalActive = false;
        }
    }

    if (LastSellTicket > 0)
    {
        if (fastPrev <= slowPrev && fastCurr > slowCurr)
        {
            Print("🔔 CLOSE SELL — reverse crossover | ", TimeToString(LastBarTime));
            CloseTrade(LastSellTicket, "SELL closed — reverse EMA cross");
            LastSellTicket   = 0;
            SellSignalActive = false;
        }
    }
}

//+------------------------------------------------------------------+
//| ExecuteTrades                                                    |
//+------------------------------------------------------------------+
void ExecuteTrades()
{
    if (CountOpenPositions() > 0) return;
    if (BuySignalActive)  OpenBuyTrade();
    if (SellSignalActive) OpenSellTrade();
}

//+------------------------------------------------------------------+
//| OpenBuyTrade                                                     |
//+------------------------------------------------------------------+
void OpenBuyTrade()
{
    double Ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
    double SL  = NormalizeDouble(Ask - AutoSL_USD, _Digits);

    // [2] NEW: TP = entry + (SL_distance × RR_ratio)
    double TP  = UseTP
                 ? NormalizeDouble(Ask + AutoSL_USD * TP_RR_Ratio, _Digits)
                 : 0;

    Trade.Buy(LotSize, _Symbol, Ask, SL, TP, "GOLD BUY - EMA v5"); // [7]

    if (Trade.ResultOrder() > 0)
    {
        LastBuyTicket = Trade.ResultOrder();
        Print("✅ BUY | Ticket:", LastBuyTicket,
              " Entry:", DoubleToString(Ask,2),
              " SL:", DoubleToString(SL,2),
              " TP:", DoubleToString(TP,2),          // [2]
              " (RR ", TP_RR_Ratio, "×)");
    }
    else
        Print("❌ BUY FAILED | RetCode:", Trade.ResultRetcode());
}

//+------------------------------------------------------------------+
//| OpenSellTrade                                                    |
//+------------------------------------------------------------------+
void OpenSellTrade()
{
    double Bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double SL  = NormalizeDouble(Bid + AutoSL_USD, _Digits);

    // [2] NEW: TP = entry - (SL_distance × RR_ratio)
    double TP  = UseTP
                 ? NormalizeDouble(Bid - AutoSL_USD * TP_RR_Ratio, _Digits)
                 : 0;

    Trade.Sell(LotSize, _Symbol, Bid, SL, TP, "GOLD SELL - EMA v5"); // [7]

    if (Trade.ResultOrder() > 0)
    {
        LastSellTicket = Trade.ResultOrder();
        Print("✅ SELL | Ticket:", LastSellTicket,
              " Entry:", DoubleToString(Bid,2),
              " SL:", DoubleToString(SL,2),
              " TP:", DoubleToString(TP,2),           // [2]
              " (RR ", TP_RR_Ratio, "×)");
    }
    else
        Print("❌ SELL FAILED | RetCode:", Trade.ResultRetcode());
}

//+------------------------------------------------------------------+
//| CloseTrade                                                       |
//+------------------------------------------------------------------+
void CloseTrade(ulong ticket, string comment)
{
    if (!PositionSelectByTicket(ticket)) return;

    double openPrice    = PositionGetDouble(POSITION_PRICE_OPEN);
    double currentPrice = PositionGetDouble(POSITION_PRICE_CURRENT);
    double volume       = PositionGetDouble(POSITION_VOLUME);
    ENUM_POSITION_TYPE type = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
    double contractSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_CONTRACT_SIZE);

    double pnl = (type == POSITION_TYPE_BUY)
                 ? (currentPrice - openPrice) * volume * contractSize
                 : (openPrice - currentPrice) * volume * contractSize;

    Trade.PositionClose(ticket);

    if (Trade.ResultRetcode() == TRADE_RETCODE_DONE)
        Print("✅ CLOSED | Ticket:", ticket,
              " PnL: $", DoubleToString(pnl,2),
              " | ", comment);
    else
        Print("❌ Close FAILED | Ticket:", ticket,
              " RetCode:", Trade.ResultRetcode());
}

//+------------------------------------------------------------------+
//| ManageTrailingStop                                               |
//+------------------------------------------------------------------+
void ManageTrailingStop()
{
    // --- BUY trailing ---
    if (LastBuyTicket > 0 && PositionSelectByTicket(LastBuyTicket))
    {
        double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
        double currentSL = PositionGetDouble(POSITION_SL);
        double bid       = SymbolInfoDouble(_Symbol, SYMBOL_BID);

        if (bid >= openPrice + Trail_Activate_USD)  // [5] activates at $20 now
        {
            double newSL = NormalizeDouble(bid - Trail_Distance_USD, _Digits); // [6] trails $15
            if (newSL > currentSL + Trail_Step_USD)
                Trade.PositionModify(LastBuyTicket, newSL,
                                     PositionGetDouble(POSITION_TP));
        }
    }

    // --- SELL trailing ---
    if (LastSellTicket > 0 && PositionSelectByTicket(LastSellTicket))
    {
        double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
        double currentSL = PositionGetDouble(POSITION_SL);
        double ask       = SymbolInfoDouble(_Symbol, SYMBOL_ASK);

        if (ask <= openPrice - Trail_Activate_USD)  // [5]
        {
            double newSL = NormalizeDouble(ask + Trail_Distance_USD, _Digits); // [6]
            if (currentSL == 0 || newSL < currentSL - Trail_Step_USD)
                Trade.PositionModify(LastSellTicket, newSL,
                                     PositionGetDouble(POSITION_TP));
        }
    }
}

//+------------------------------------------------------------------+
//| CalculateAIStopLoss_USD                                          |
//+------------------------------------------------------------------+
double CalculateAIStopLoss_USD()
{
    double atr = GetATR_USD();
    if (atr <= 0) return SL_Min_USD;

    double sl = atr * ATR_Multiplier;
    sl *= (1.0 + AnalyzePriceAction());
    sl *= (1.0 + AnalyzeTrendStrength());

    sl = MathMax(sl, SL_Min_USD);
    sl = MathMin(sl, SL_Max_USD);    // [4] max now $80 instead of $120

    Print("AI SL: ATR=$", DoubleToString(atr,2),
          " × ", ATR_Multiplier, " → $", DoubleToString(sl,2));
    return sl;
}

//+------------------------------------------------------------------+
//| GetATR_USD                                                       |
//+------------------------------------------------------------------+
double GetATR_USD()
{
    double buf[1];
    if (CopyBuffer(HandleATR, 0, 1, 1, buf) < 1) return 0;
    return buf[0];
}

//+------------------------------------------------------------------+
//| AnalyzePriceAction                                               |
//+------------------------------------------------------------------+
double AnalyzePriceAction()
{
    double high[6], low[6];
    if (CopyHigh(_Symbol, _Period, 1, 6, high) < 6) return 0;
    if (CopyLow (_Symbol, _Period, 1, 6, low)  < 6) return 0;

    double currRange = high[0] - low[0];
    double avgRange  = 0;
    for (int i = 1; i < 6; i++) avgRange += (high[i] - low[i]);
    avgRange /= 5.0;

    if (avgRange <= 0) return 0;
    double ratio = (currRange / avgRange) - 1.0;
    if (ratio >  0.5) return  0.15;
    if (ratio < -0.3) return -0.10;
    return 0;
}

//+------------------------------------------------------------------+
//| AnalyzeTrendStrength                                             |
//+------------------------------------------------------------------+
double AnalyzeTrendStrength()
{
    double fast = EMA_Fast_Buf[1];
    double slow = EMA_Slow_Buf[1];
    if (fast <= 0 || slow <= 0) return 0;

    double pct = (MathAbs(fast - slow) / ((fast + slow) / 2.0)) * 100.0;
    if (pct > 0.2) return -0.15;
    if (pct < 0.05) return  0.15;
    return 0;
}

//+------------------------------------------------------------------+
//| CountOpenPositions                                               |
//+------------------------------------------------------------------+
int CountOpenPositions()
{
    int count = 0;
    for (int i = 0; i < PositionsTotal(); i++)
    {
        ulong ticket = PositionGetTicket(i);
        if (ticket > 0 &&
            PositionGetString(POSITION_SYMBOL)  == _Symbol &&
            PositionGetInteger(POSITION_MAGIC)  == MagicNumber)
            count++;
    }
    return count;
}