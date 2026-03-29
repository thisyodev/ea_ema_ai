//+------------------------------------------------------------------+
//|              EMA Crossover EA for MT5  v6.0                      |
//|              XAUUSD (Gold) — H1 Optimized                        |
//|                                                                  |
//|  CHANGELOG v6.0 (fixes from v5 2-year backtest):                |
//|  [1] TP_RR_Ratio  3.0 → 1.5  (TP hit 4.2% → expect ~25%+)     |
//|  [2] SL_Max_USD   80  → 50   (cap big losers $80 → $50)        |
//|  [3] Added Breakeven Stop — move SL to entry after +1×SL USD    |
//|      prevents $21 avg loss from crossover-reversal trades       |
//+------------------------------------------------------------------+

#property copyright "Copyright 2024"
#property link      "https://example.com"
#property version   "6.00"

#include <Trade\Trade.mqh>

//--- Input Parameters
input group "=== Trade Settings ==="
input double LotSize              = 0.01;
input int    MagicNumber          = 20240101;

input group "=== EMA Settings ==="
input int    EMA_Fast             = 8;       // unchanged from v5
input int    EMA_Slow             = 21;      // unchanged from v5

input group "=== AI Stop Loss (in USD) ==="
input bool   UseAIStopLoss        = true;
input int    ATR_Period           = 14;
input double ATR_Multiplier       = 2.0;
input double SL_Min_USD           = 15.0;   // unchanged
input double SL_Max_USD           = 50.0;   // [2] was 80.0

input group "=== Take Profit ==="
input bool   UseTP                = true;
input double TP_RR_Ratio          = 1.5;    // [1] was 3.0

input group "=== Breakeven Stop ==="
input bool   UseBreakeven         = true;           // [3] NEW
input double Breakeven_Trigger_USD = 15.0;          // [3] NEW — move SL to entry when profit ≥ $15
input double Breakeven_Buffer_USD  = 2.0;           // [3] NEW — SL = entry + $2 (lock tiny profit)

input group "=== Max Hold Time ==="
input int    MaxHoldDays          = 14;     // unchanged

input group "=== Trailing Stop (in USD) ==="
input bool   UseTrailingStop      = true;
input double Trail_Activate_USD   = 20.0;  // unchanged
input double Trail_Distance_USD   = 15.0;  // unchanged
input double Trail_Step_USD       = 5.0;   // unchanged

input group "=== Execution ==="
input int    Slippage             = 10;

//--- Global Variables
int    HandleEMA_Fast = INVALID_HANDLE;
int    HandleEMA_Slow = INVALID_HANDLE;
int    HandleATR      = INVALID_HANDLE;

double EMA_Fast_Buf[3];
double EMA_Slow_Buf[3];

bool   BuySignalActive  = false;
bool   SellSignalActive = false;

ulong  LastBuyTicket  = 0;
ulong  LastSellTicket = 0;

datetime LastBarTime  = 0;
double   AutoSL_USD   = 20.0;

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
        Alert("❌ EA v6: Failed to create indicators!");
        return INIT_FAILED;
    }

    Trade.SetExpertMagicNumber(MagicNumber);
    Trade.SetDeviationInPoints(Slippage);

    Print("════════════════════════════════════════");
    Print("✅ EMA Crossover EA v6.0 Initialized");
    Print("Symbol: ", _Symbol, "  TF: ", EnumToString(_Period));
    Print("EMA: ", EMA_Fast, "/", EMA_Slow);
    Print("AI SL: $", SL_Min_USD, "–$", SL_Max_USD);
    Print("TP: ", UseTP ? "ON" : "OFF", "  RR: ", TP_RR_Ratio, "×");
    Print("Breakeven: ", UseBreakeven ? "ON" : "OFF",
          "  Trigger: $", Breakeven_Trigger_USD,
          "  Buffer: $", Breakeven_Buffer_USD);
    Print("Max Hold: ", MaxHoldDays, " days");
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
    Print("EA v6.0 deinitialized.");
}

//+------------------------------------------------------------------+
//| OnTick                                                           |
//+------------------------------------------------------------------+
void OnTick()
{
    if (Bars(_Symbol, _Period) < 50) return;

    if (CopyBuffer(HandleEMA_Fast, 0, 0, 3, EMA_Fast_Buf) < 3) return;
    if (CopyBuffer(HandleEMA_Slow, 0, 0, 3, EMA_Slow_Buf) < 3) return;

    // Per-tick management (price-sensitive)
    if (UseBreakeven)    ManageBreakeven();
    if (UseTrailingStop) ManageTrailingStop();
    CheckMaxHoldTime();

    // Bar guard — signal logic once per closed bar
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
//| ManageBreakeven — [3] NEW                                        |
//| Move SL to entry+buffer when profit ≥ Breakeven_Trigger_USD     |
//+------------------------------------------------------------------+
void ManageBreakeven()
{
    // --- BUY breakeven ---
    if (LastBuyTicket > 0 && PositionSelectByTicket(LastBuyTicket))
    {
        double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
        double currentSL = PositionGetDouble(POSITION_SL);
        double bid       = SymbolInfoDouble(_Symbol, SYMBOL_BID);
        double beSL      = NormalizeDouble(openPrice + Breakeven_Buffer_USD, _Digits);

        // Only trigger once: when price moves up by Trigger amount AND current SL is still below entry
        if (bid >= openPrice + Breakeven_Trigger_USD && currentSL < openPrice)
        {
            Trade.PositionModify(LastBuyTicket, beSL,
                                 PositionGetDouble(POSITION_TP));
            Print("🔒 BREAKEVEN SET | BUY Ticket:", LastBuyTicket,
                  " SL moved to $", DoubleToString(beSL,2),
                  " (+$", Breakeven_Buffer_USD, " buffer)");
        }
    }

    // --- SELL breakeven ---
    if (LastSellTicket > 0 && PositionSelectByTicket(LastSellTicket))
    {
        double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
        double currentSL = PositionGetDouble(POSITION_SL);
        double ask       = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
        double beSL      = NormalizeDouble(openPrice - Breakeven_Buffer_USD, _Digits);

        // Only trigger once: when price moves down by Trigger amount AND current SL still above entry
        if (ask <= openPrice - Breakeven_Trigger_USD && currentSL > openPrice)
        {
            Trade.PositionModify(LastSellTicket, beSL,
                                 PositionGetDouble(POSITION_TP));
            Print("🔒 BREAKEVEN SET | SELL Ticket:", LastSellTicket,
                  " SL moved to $", DoubleToString(beSL,2),
                  " (-$", Breakeven_Buffer_USD, " buffer)");
        }
    }
}

//+------------------------------------------------------------------+
//| CheckMaxHoldTime                                                 |
//+------------------------------------------------------------------+
void CheckMaxHoldTime()
{
    long maxSeconds = (long)MaxHoldDays * 86400;

    if (LastBuyTicket > 0 && PositionSelectByTicket(LastBuyTicket))
    {
        datetime openTime = (datetime)PositionGetInteger(POSITION_TIME);
        if (TimeCurrent() - openTime >= maxSeconds)
        {
            Print("⏰ MAX HOLD | BUY Ticket:", LastBuyTicket,
                  " Held:", (TimeCurrent()-openTime)/86400, " days");
            CloseTrade(LastBuyTicket, "Max hold — swap protection");
            LastBuyTicket = 0;
        }
    }

    if (LastSellTicket > 0 && PositionSelectByTicket(LastSellTicket))
    {
        datetime openTime = (datetime)PositionGetInteger(POSITION_TIME);
        if (TimeCurrent() - openTime >= maxSeconds)
        {
            Print("⏰ MAX HOLD | SELL Ticket:", LastSellTicket,
                  " Held:", (TimeCurrent()-openTime)/86400, " days");
            CloseTrade(LastSellTicket, "Max hold — swap protection");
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
        Print("EMA", EMA_Fast, "=", DoubleToString(fastCurr,2),
              "  EMA", EMA_Slow, "=", DoubleToString(slowCurr,2));
        Print("SL: $", DoubleToString(AutoSL_USD,2),
              "  TP: $", DoubleToString(AutoSL_USD * TP_RR_Ratio,2),
              " (RR 1:", TP_RR_Ratio, ")");
        Print("════════════════════════════════════════");
    }

    if (fastPrev >= slowPrev && fastCurr < slowCurr)
    {
        SellSignalActive = true;
        Print("════════════════════════════════════════");
        Print("🔔 SELL SIGNAL | ", TimeToString(LastBarTime));
        Print("EMA", EMA_Fast, "=", DoubleToString(fastCurr,2),
              "  EMA", EMA_Slow, "=", DoubleToString(slowCurr,2));
        Print("SL: $", DoubleToString(AutoSL_USD,2),
              "  TP: $", DoubleToString(AutoSL_USD * TP_RR_Ratio,2),
              " (RR 1:", TP_RR_Ratio, ")");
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
    double TP  = UseTP ? NormalizeDouble(Ask + AutoSL_USD * TP_RR_Ratio, _Digits) : 0;

    Trade.Buy(LotSize, _Symbol, Ask, SL, TP, "GOLD BUY - EMA v6");

    if (Trade.ResultOrder() > 0)
    {
        LastBuyTicket = Trade.ResultOrder();
        Print("✅ BUY | Ticket:", LastBuyTicket,
              " Entry:", DoubleToString(Ask,2),
              " SL:", DoubleToString(SL,2),
              " TP:", DoubleToString(TP,2));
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
    double TP  = UseTP ? NormalizeDouble(Bid - AutoSL_USD * TP_RR_Ratio, _Digits) : 0;

    Trade.Sell(LotSize, _Symbol, Bid, SL, TP, "GOLD SELL - EMA v6");

    if (Trade.ResultOrder() > 0)
    {
        LastSellTicket = Trade.ResultOrder();
        Print("✅ SELL | Ticket:", LastSellTicket,
              " Entry:", DoubleToString(Bid,2),
              " SL:", DoubleToString(SL,2),
              " TP:", DoubleToString(TP,2));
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
              " PnL: $", DoubleToString(pnl,2), " | ", comment);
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

        if (bid >= openPrice + Trail_Activate_USD)
        {
            double newSL = NormalizeDouble(bid - Trail_Distance_USD, _Digits);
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

        if (ask <= openPrice - Trail_Activate_USD)
        {
            double newSL = NormalizeDouble(ask + Trail_Distance_USD, _Digits);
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
    sl = MathMin(sl, SL_Max_USD);   // [2] cap at $50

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
    if (pct > 0.2)  return -0.15;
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
            PositionGetString(POSITION_SYMBOL) == _Symbol &&
            PositionGetInteger(POSITION_MAGIC) == MagicNumber)
            count++;
    }
    return count;
}