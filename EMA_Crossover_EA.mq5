//+------------------------------------------------------------------+
//|                   EMA Crossover EA for MT5                        |
//|                  Works on Any Symbol/Timeframe                    |
//|                   EMA 10 vs EMA 25 Strategy                      |
//+------------------------------------------------------------------+

#property copyright "Copyright 2024"
#property link      "https://example.com"
#property version   "2.00"

#include <Trade\Trade.mqh>

// Input Parameters
input double LotSize = 0.01;           // ขนาด Lot คงที่ (Gold: 0.01 = 10 USD)
input int EMA_Fast = 10;               // EMA ที่รวดเร็ว (10)
input int EMA_Slow = 25;               // EMA ที่ช้า (25)
input int ATR_Period = 14;             // ATR Period สำหรับ AI
input double ATR_Multiplier = 2.0;     // ATR Multiplier (Gold: 2.0)
input double MinStopLoss = 50;         // Minimum Stop Loss (Pips) - Gold เหมาะ 40-60
input double MaxStopLoss = 200;        // Maximum Stop Loss (Pips) - Gold Volatile
input int Slippage = 10;               // Slippage สำหรับ Order (Gold: 8-12)
input bool UseAIStopLoss = true;       // เปิด/ปิด AI Stop Loss
input bool UseTrailingStop = true;     // เปิด/ปิด Trailing Stop
input double TrailingStop = 50;        // Trailing Stop Distance (Pips)
input double TrailingStep = 10;        // Trailing Step (Pips) - ขั้นต่ำในการเลื่อน SL

// Global Variables
int HandleEMA_Fast = INVALID_HANDLE;
int HandleEMA_Slow = INVALID_HANDLE;
int HandleATR = INVALID_HANDLE;           // ATR Indicator

double EMA_Fast_Current = 0;
double EMA_Fast_Previous = 0;
double EMA_Slow_Current = 0;
double EMA_Slow_Previous = 0;

bool BuySignalActive = false;
bool SellSignalActive = false;

ulong LastBuyTicket = 0;
ulong LastSellTicket = 0;

// AI Stop Loss Management
double AutoStopLoss = 50;  // ค่าเริ่มต้นจะอัปเดตแบบ AI

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
{
    // Create EMA Indicators
    HandleEMA_Fast = iMA(_Symbol, _Period, EMA_Fast, 0, MODE_EMA, PRICE_CLOSE);
    HandleEMA_Slow = iMA(_Symbol, _Period, EMA_Slow, 0, MODE_EMA, PRICE_CLOSE);
    HandleATR = iATR(_Symbol, _Period, ATR_Period);
    
    if (HandleEMA_Fast == INVALID_HANDLE || HandleEMA_Slow == INVALID_HANDLE || 
        HandleATR == INVALID_HANDLE)
    {
        Alert("Error creating indicators!");
        return INIT_FAILED;
    }
    
    Print("═══════════════════════════════════════════");
    Print("✅ EMA Crossover EA Initialized");
    Print("═══════════════════════════════════════════");
    Print("Symbol: ", _Symbol);
    Print("Timeframe: ", _Period, " minutes");
    Print("AI Stop Loss: ", (UseAIStopLoss ? "ENABLED ✓" : "DISABLED ✗"));
    Print("Lot Size: ", LotSize);
    Print("Min SL: ", MinStopLoss, " pips | Max SL: ", MaxStopLoss, " pips");
    Print("ATR Multiplier: ", ATR_Multiplier);
    Print("═══════════════════════════════════════════");
    
    return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
    // Release indicator handles
    if (HandleEMA_Fast != INVALID_HANDLE)
        IndicatorRelease(HandleEMA_Fast);
    
    if (HandleEMA_Slow != INVALID_HANDLE)
        IndicatorRelease(HandleEMA_Slow);
    
    if (HandleATR != INVALID_HANDLE)
        IndicatorRelease(HandleATR);
    
    Print("EA deinitialized!");
}

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
{
    // Check if we have enough bars
    if (Bars(_Symbol, _Period) < 50)
        return;
    
    // Copy EMA values
    double EMA_Fast_Array[2];
    double EMA_Slow_Array[2];
    
    if (CopyBuffer(HandleEMA_Fast, 0, 0, 2, EMA_Fast_Array) < 2 ||
        CopyBuffer(HandleEMA_Slow, 0, 0, 2, EMA_Slow_Array) < 2)
    {
        return;
    }
    
    // Store current and previous values
    EMA_Fast_Current = EMA_Fast_Array[1];  // Current bar
    EMA_Fast_Previous = EMA_Fast_Array[0]; // Previous bar
    EMA_Slow_Current = EMA_Slow_Array[1];
    EMA_Slow_Previous = EMA_Slow_Array[0];
    
    // Calculate AI Stop Loss dynamically
    if (UseAIStopLoss)
    {
        AutoStopLoss = CalculateAIStopLoss();
    }
    
    // Manage trailing stop for open positions
    ManageTrailingStop();

    // Close existing positions if signal reverses
    CheckCloseConditions();
    
    // Generate trading signals
    GenerateSignals();
    
    // Execute trades
    ExecuteTrades();
}

//+------------------------------------------------------------------+
//| Trailing Stop Management                                         |
//+------------------------------------------------------------------+
void ManageTrailingStop()
{
    if (!UseTrailingStop)
        return;

    double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    double TSL  = TrailingStop * point;
    double Step = TrailingStep * point;

    // --- BUY position ---
    if (LastBuyTicket > 0 && PositionSelectByTicket(LastBuyTicket))
    {
        double CurrentSL = PositionGetDouble(POSITION_SL);
        double Bid       = SymbolInfoDouble(_Symbol, SYMBOL_BID);
        double NewSL     = NormalizeDouble(Bid - TSL, _Digits);

        // Only move SL upward, and only if the improvement is at least one step
        if (NewSL > CurrentSL + Step)
        {
            CTrade trade;
            trade.PositionModify(LastBuyTicket, NewSL, PositionGetDouble(POSITION_TP));
        }
    }

    // --- SELL position ---
    if (LastSellTicket > 0 && PositionSelectByTicket(LastSellTicket))
    {
        double CurrentSL = PositionGetDouble(POSITION_SL);
        double Ask       = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
        double NewSL     = NormalizeDouble(Ask + TSL, _Digits);

        // Only move SL downward, and only if the improvement is at least one step
        if (CurrentSL == 0 || NewSL < CurrentSL - Step)
        {
            CTrade trade;
            trade.PositionModify(LastSellTicket, NewSL, PositionGetDouble(POSITION_TP));
        }
    }
}

//+------------------------------------------------------------------+
//| Check if we should close existing positions                      |
//+------------------------------------------------------------------+
void CheckCloseConditions()
{
    // Check for Buy position close signal
    if (LastBuyTicket > 0)
    {
        // Close buy if EMA_Fast crosses below EMA_Slow
        if (EMA_Fast_Previous > EMA_Slow_Previous && EMA_Fast_Current < EMA_Slow_Current)
        {
            Print("═══════════════════════════════════════════");
            Print("🔔 CLOSE BUY SIGNAL - XAUUSD 🔔");
            Print("EMA(10) crossed below EMA(25)");
            Print("═══════════════════════════════════════════");
            CloseTrade(LastBuyTicket, "BUY position closed - EMA crossover reversal");
            LastBuyTicket = 0;
            BuySignalActive = false;
        }
    }
    
    // Check for Sell position close signal
    if (LastSellTicket > 0)
    {
        // Close sell if EMA_Fast crosses above EMA_Slow
        if (EMA_Fast_Previous < EMA_Slow_Previous && EMA_Fast_Current > EMA_Slow_Current)
        {
            Print("═══════════════════════════════════════════");
            Print("🔔 CLOSE SELL SIGNAL - XAUUSD 🔔");
            Print("EMA(10) crossed above EMA(25)");
            Print("═══════════════════════════════════════════");
            CloseTrade(LastSellTicket, "SELL position closed - EMA crossover reversal");
            LastSellTicket = 0;
            SellSignalActive = false;
        }
    }
}

//+------------------------------------------------------------------+
//| Generate trading signals based on EMA crossover                  |
//+------------------------------------------------------------------+
void GenerateSignals()
{
    // Reset signals
    BuySignalActive = false;
    SellSignalActive = false;
    
    // BUY Signal: EMA_Fast crosses above EMA_Slow
    if (EMA_Fast_Previous <= EMA_Slow_Previous && EMA_Fast_Current > EMA_Slow_Current)
    {
        BuySignalActive = true;
        Print("═══════════════════════════════════════════");
        Print("🔔 BUY SIGNAL GENERATED - XAUUSD 🔔");
        Print("═══════════════════════════════════════════");
        Print("Time: ", TimeToString(TimeCurrent()));
        Print("EMA(10): ", DoubleToString(EMA_Fast_Current, 2));
        Print("EMA(25): ", DoubleToString(EMA_Slow_Current, 2));
        Print("Current Price: ", DoubleToString(iClose(_Symbol, _Period, 0), 2));
        Print("AI Stop Loss: ", DoubleToString(AutoStopLoss, 2), " pips");
        Print("═══════════════════════════════════════════");
    }
    
    // SELL Signal: EMA_Fast crosses below EMA_Slow
    if (EMA_Fast_Previous >= EMA_Slow_Previous && EMA_Fast_Current < EMA_Slow_Current)
    {
        SellSignalActive = true;
        Print("═══════════════════════════════════════════");
        Print("🔔 SELL SIGNAL GENERATED - XAUUSD 🔔");
        Print("═══════════════════════════════════════════");
        Print("Time: ", TimeToString(TimeCurrent()));
        Print("EMA(10): ", DoubleToString(EMA_Fast_Current, 2));
        Print("EMA(25): ", DoubleToString(EMA_Slow_Current, 2));
        Print("Current Price: ", DoubleToString(iClose(_Symbol, _Period, 0), 2));
        Print("AI Stop Loss: ", DoubleToString(AutoStopLoss, 2), " pips");
        Print("═══════════════════════════════════════════");
    }
}

//+------------------------------------------------------------------+
//| Execute trades based on signals                                  |
//+------------------------------------------------------------------+
void ExecuteTrades()
{
    // Only one trade at a time
    if (CountOpenPositions() > 0)
        return;
    
    // BUY Trade
    if (BuySignalActive)
    {
        OpenBuyTrade();
    }
    
    // SELL Trade
    if (SellSignalActive)
    {
        OpenSellTrade();
    }
}

//+------------------------------------------------------------------+
//| Open BUY trade                                                   |
//+------------------------------------------------------------------+
void OpenBuyTrade()
{
    CTrade trade;
    
    double Ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
    double SL = Ask - AutoStopLoss * SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    
    // TP ไม่กำหนด (TP = 0)
    double TP = 0;
    
    // Normalize volume
    double Volume = LotSize;
    
    trade.Buy(Volume, _Symbol, Ask, SL, TP, "GOLD BUY - EMA Crossover");
    
    if (trade.ResultOrder() > 0)
    {
        LastBuyTicket = trade.ResultOrder();
        double Profit_USD = (Ask - SL) * Volume * 100;  // Gold: 1 lot = 100 oz
        
        Print("═══════════════════════════════════════════");
        Print("✅ GOLD BUY TRADE OPENED ✅");
        Print("═══════════════════════════════════════════");
        Print("Ticket: ", LastBuyTicket);
        Print("Symbol: XAUUSD");
        Print("Lot Size: ", Volume);
        Print("Entry Price: ", DoubleToString(Ask, 2));
        Print("Stop Loss: ", DoubleToString(SL, 2));
        Print("SL Distance: ", DoubleToString(AutoStopLoss, 2), " pips");
        Print("Risk Amount: ~", DoubleToString(Profit_USD, 2), " USD");
        Print("Time: ", TimeToString(TimeCurrent()));
        Print("═══════════════════════════════════════════");
    }
    else
    {
        Print("❌ BUY Trade FAILED! Error=", GetLastError());
    }
}

//+------------------------------------------------------------------+
//| Open SELL trade                                                  |
//+------------------------------------------------------------------+
void OpenSellTrade()
{
    CTrade trade;
    
    double Bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double SL = Bid + AutoStopLoss * SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    
    // TP ไม่กำหนด (TP = 0)
    double TP = 0;
    
    // Normalize volume
    double Volume = LotSize;
    
    trade.Sell(Volume, _Symbol, Bid, SL, TP, "GOLD SELL - EMA Crossover");
    
    if (trade.ResultOrder() > 0)
    {
        LastSellTicket = trade.ResultOrder();
        double Profit_USD = (SL - Bid) * Volume * 100;  // Gold: 1 lot = 100 oz
        
        Print("═══════════════════════════════════════════");
        Print("✅ GOLD SELL TRADE OPENED ✅");
        Print("═══════════════════════════════════════════");
        Print("Ticket: ", LastSellTicket);
        Print("Symbol: XAUUSD");
        Print("Lot Size: ", Volume);
        Print("Entry Price: ", DoubleToString(Bid, 2));
        Print("Stop Loss: ", DoubleToString(SL, 2));
        Print("SL Distance: ", DoubleToString(AutoStopLoss, 2), " pips");
        Print("Risk Amount: ~", DoubleToString(Profit_USD, 2), " USD");
        Print("Time: ", TimeToString(TimeCurrent()));
        Print("═══════════════════════════════════════════");
    }
    else
    {
        Print("❌ SELL Trade FAILED! Error=", GetLastError());
    }
}

//+------------------------------------------------------------------+
//| Close trade by ticket                                            |
//+------------------------------------------------------------------+
void CloseTrade(ulong ticket, string comment)
{
    CTrade trade;
    
    // ดึงข้อมูล Position ก่อนปิด
    if (PositionSelectByTicket(ticket))
    {
        double OpenPrice = PositionGetDouble(POSITION_PRICE_OPEN);
        double CurrentPrice = PositionGetDouble(POSITION_PRICE_CURRENT);
        double Volume = PositionGetDouble(POSITION_VOLUME);
        ENUM_POSITION_TYPE Type = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
        
        // คำนวณ P&L
        double PnL = 0;
        if (Type == POSITION_TYPE_BUY)
            PnL = (CurrentPrice - OpenPrice) * Volume * 100;
        else
            PnL = (OpenPrice - CurrentPrice) * Volume * 100;
        
        // ปิด Position
        trade.PositionClose(ticket);
        
        if (trade.ResultRetcode() == TRADE_RETCODE_DONE)
        {
            Print("═══════════════════════════════════════════");
            Print("✅ POSITION CLOSED - XAUUSD ✅");
            Print("═══════════════════════════════════════════");
            Print("Ticket: ", ticket);
            Print("Comment: ", comment);
            Print("Open Price: ", DoubleToString(OpenPrice, 2));
            Print("Close Price: ", DoubleToString(CurrentPrice, 2));
            Print("Volume: ", Volume);
            Print("P&L: ", DoubleToString(PnL, 2), " USD");
            if (PnL > 0)
                Print("Result: ✅ PROFIT");
            else if (PnL < 0)
                Print("Result: ❌ LOSS");
            else
                Print("Result: ⚪ BREAK EVEN");
            Print("Time: ", TimeToString(TimeCurrent()));
            Print("═══════════════════════════════════════════");
        }
        else
        {
            Print("❌ Error closing position! Ticket=", ticket, " Error=", GetLastError());
        }
    }
}

//+------------------------------------------------------------------+
//| AI Stop Loss Calculation                                         |
//| ใช้ ATR วิเคราะห์ความผันผวน และปัจจัยหลายตัวในการคำนวณ SL      |
//+------------------------------------------------------------------+
double CalculateAIStopLoss()
{
    double ATR_Value = GetATRValue();
    
    if (ATR_Value <= 0)
        return MinStopLoss;  // ค่าเริ่มต้นถ้า ATR ไม่ได้
    
    // AI Logic: ปรับ Stop Loss ตามความผันผวน
    double AI_SL = ATR_Value * ATR_Multiplier;
    
    // เพิ่มปัจจัยจาก Price Action
    double PriceAction_Factor = AnalyzePriceAction();
    AI_SL = AI_SL * (1.0 + PriceAction_Factor);
    
    // เพิ่มปัจจัยจากความแข็งแกร่งของเทรนด์
    double Trend_Factor = AnalyzeTrendStrength();
    AI_SL = AI_SL * (1.0 + Trend_Factor);
    
    // จำกัด Stop Loss ให้อยู่ในช่วง Min-Max
    if (AI_SL < MinStopLoss)
        AI_SL = MinStopLoss;
    
    if (AI_SL > MaxStopLoss)
        AI_SL = MaxStopLoss;
    
    // แปลง pip ให้เป็นหน่วย Standard
    double SL_Pips = AI_SL / SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    
    return SL_Pips;
}

//+------------------------------------------------------------------+
//| Get ATR Value                                                    |
//+------------------------------------------------------------------+
double GetATRValue()
{
    double ATR_Array[1];
    
    if (CopyBuffer(HandleATR, 0, 0, 1, ATR_Array) < 1)
        return 0;
    
    return ATR_Array[0];
}

//+------------------------------------------------------------------+
//| Analyze Price Action                                             |
//| Return: ปัจจัยการปรับ -0.2 ถึง 0.2 (ลด/เพิ่ม SL)                |
//+------------------------------------------------------------------+
double AnalyzePriceAction()
{
    // ดึงข้อมูล High, Low, Close ของ 5 แท่งล่าสุด
    double High[5], Low[5], Close[5];
    
    if (CopyHigh(_Symbol, _Period, 0, 5, High) < 5 ||
        CopyLow(_Symbol, _Period, 0, 5, Low) < 5 ||
        CopyClose(_Symbol, _Period, 0, 5, Close) < 5)
        return 0;
    
    // หาว่ามี Volatility สูงหรือต่ำ
    double Range = High[0] - Low[0];
    double AvgRange = (High[1] - Low[1] + High[2] - Low[2] + High[3] - Low[3]) / 3.0;
    
    // ถ้า Range มากกว่า Average = Volatility สูง → เพิ่ม SL
    if (AvgRange > 0)
    {
        double RangeRatio = (Range / AvgRange) - 1.0;
        
        if (RangeRatio > 0.5)
            return 0.15;  // Volatility สูง +15%
        else if (RangeRatio < -0.3)
            return -0.1;  // Volatility ต่ำ -10%
    }
    
    return 0;
}

//+------------------------------------------------------------------+
//| Analyze Trend Strength                                           |
//| Return: ปัจจัยการปรับ -0.15 ถึง 0.15 (เทรนด์แข็งแกร่ง)         |
//+------------------------------------------------------------------+
double AnalyzeTrendStrength()
{
    // เทรนด์แข็งแกร่ง = EMA ห่างกันมาก → ลด SL
    // เทรนด์อ่อน = EMA ใกล้กัน → เพิ่ม SL
    
    double EMAsDistance = MathAbs(EMA_Fast_Current - EMA_Slow_Current);
    double AveragePrice = (EMA_Fast_Current + EMA_Slow_Current) / 2.0;
    
    if (AveragePrice == 0)
        return 0;
    
    double DistancePercent = (EMAsDistance / AveragePrice) * 100;
    
    // ถ้า Distance > 0.2% = เทรนด์แข็งแกร่ง → ลด SL
    if (DistancePercent > 0.2)
        return -0.15;  // เทรนด์แข็ง ลด SL -15%
    
    // ถ้า Distance < 0.05% = เทรนด์อ่อน → เพิ่ม SL
    else if (DistancePercent < 0.05)
        return 0.15;   // เทรนด์อ่อน เพิ่ม SL +15%
    
    return 0;
}

//+------------------------------------------------------------------+
//| Count open positions                                             |
//+------------------------------------------------------------------+
int CountOpenPositions()
{
    int count = 0;
    int total = PositionsTotal();
    
    for (int i = 0; i < total; i++)
    {
        ulong ticket = PositionGetTicket(i);
        
        if (ticket > 0)
        {
            if (PositionGetString(POSITION_SYMBOL) == _Symbol &&
                PositionGetInteger(POSITION_MAGIC) == 0) // 0 = no magic
            {
                count++;
            }
        }
    }
    
    return count;
}

