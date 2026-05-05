//+------------------------------------------------------------------+
//|                                                GoldMaster_EA.mq5 |
//|                                  Copyright 2026, Antigravity     |
//|                                                                  |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026, Antigravity"
#property link      ""
#property version   "2.00" // Updated to Assistant Version
#property indicator_chart_window
#include <Trade\Trade.mqh>

//--- Input parameters
//--- Risk & Signals
input double InpRiskPercent = 1.0;          // Risk per trade (%)
input double InpStopLossPips = 50.0;        // Default Stop Loss (pips)
input double InpTakeProfitPips = 100.0;     // Default Take Profit (pips)
input bool   InpSendPush = true;            // Send Push Notifications to Phone

//--- Account Settings
input double InpMarginCallLevel = 50.0;     // Broker Margin Call Level (%)
input int    InpLeverage = 100;             // Account Leverage (e.g., 100 for 1:100)

//--- Session Settings (Broker Time)
input int    InpStartHour = 15;             // Session Start Hour (e.g. 15 for 8 AM NY if broker is GMT+3)
input int    InpStartMinute = 0;            // Session Start Minute
input int    InpEndHour = 23;               // Session End Hour
input int    InpEndMinute = 0;              // Session End Minute

//--- Globals
double lastSuggestedLot = 0.0;
double lastLiquidationPrice = 0.0;
CTrade trade;

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
  {
   Print("GoldMaster Assistant Initialized.");
   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   Comment(""); // Clear screen comment
   Print("GoldMaster Assistant Deinitialized.");
  }

//+------------------------------------------------------------------+
//| Check if current time is within trading session                  |
//+------------------------------------------------------------------+
bool IsTradingSession()
  {
   MqlDateTime dt;
   TimeCurrent(dt);
   
   int currentMinutes = dt.hour * 60 + dt.min;
   int startMinutes = InpStartHour * 60 + InpStartMinute;
   int endMinutes = InpEndHour * 60 + InpEndMinute;
   
   if(startMinutes < endMinutes)
      return (currentMinutes >= startMinutes && currentMinutes <= endMinutes);
   else
      return (currentMinutes >= startMinutes || currentMinutes <= endMinutes);
  }

//+------------------------------------------------------------------+
//| Calculate Lot Size based on risk                                 |
//+------------------------------------------------------------------+
double CalculateLotSize(double sl_distance_points)
  {
   if(sl_distance_points <= 0) return 0.01;
   
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   double riskAmount = balance * (InpRiskPercent / 100.0);
   
   double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   
   if(tickSize == 0 || tickValue == 0) return 0.01;
   
   double pointValue = tickValue / (tickSize / _Point);
   double lotStep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   
   double calculatedLot = riskAmount / (sl_distance_points * pointValue);
   calculatedLot = MathRound(calculatedLot / lotStep) * lotStep;
   
   if(calculatedLot < minLot) calculatedLot = minLot;
   if(calculatedLot > maxLot) calculatedLot = maxLot;
   
   return calculatedLot;
  }

//+------------------------------------------------------------------+
//| Calculate Estimated Liquidation Price                            |
//+------------------------------------------------------------------+
double CalculateLiquidation(double entryPrice, double lotSize, bool isBuy)
  {
   // Simplified margin call estimation. 
   // Formula: Margin Req = (ContractSize * LotSize * Price) / Leverage
   // Margin Call Hit when Equity <= Margin Req * (MarginCallLevel / 100)
   // This is an estimation for XAUUSD.
   
   double contractSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_CONTRACT_SIZE);
   double marginReq = (contractSize * lotSize * entryPrice) / InpLeverage;
   double marginCallEquity = marginReq * (InpMarginCallLevel / 100.0);
   
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   double maxLoss = balance - marginCallEquity;
   
   double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double lossPerPoint = lotSize * (tickValue / (tickSize / _Point));
   
   if(lossPerPoint <= 0) return 0.0;
   
   double pointsToLiquidation = maxLoss / lossPerPoint;
   
   if(isBuy)
      return entryPrice - (pointsToLiquidation * _Point);
   else
      return entryPrice + (pointsToLiquidation * _Point);
  }

//+------------------------------------------------------------------+
//| Update On-Screen Dashboard                                       |
//+------------------------------------------------------------------+
void UpdateDashboard(string signalType, double entryPrice)
  {
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   
   string dashboard = "\n";
   dashboard += "=== GOLDMASTER ASSISTANT ===\n";
   dashboard += "Balance: $" + DoubleToString(balance, 2) + "\n";
   dashboard += "Equity: $" + DoubleToString(equity, 2) + "\n";
   dashboard += "-----------------------------\n";
   
   if(signalType != "NONE")
     {
      dashboard += "SIGNAL: " + signalType + "\n";
      dashboard += "Suggested Lot (" + DoubleToString(InpRiskPercent, 1) + "%): " + DoubleToString(lastSuggestedLot, 2) + "\n";
      dashboard += "Est. Liquidation Price: " + DoubleToString(lastLiquidationPrice, 3) + "\n";
     }
   else
     {
      dashboard += "WAITING FOR SIGNAL...\n";
      // Calculate a theoretical lot size based on current ask just for info
      double slPoints = InpStopLossPips * 10;
      double theoreticalLot = CalculateLotSize(slPoints);
      dashboard += "Current Est. Lot Size: " + DoubleToString(theoreticalLot, 2) + "\n";
     }
     
   Comment(dashboard);
  }

//+------------------------------------------------------------------+
//| Draw Signal on Chart                                             |
//+------------------------------------------------------------------+
void DrawSignal(string type, datetime time, double price, double sl, double tp)
  {
   string arrowName = "SignalArrow_" + TimeToString(time);
   string slLineName = "SL_Line_" + TimeToString(time);
   string tpLineName = "TP_Line_" + TimeToString(time);
   
   if(type == "BUY")
     {
      ObjectCreate(0, arrowName, OBJ_ARROW_BUY, 0, time, price);
      ObjectSetInteger(0, arrowName, OBJPROP_COLOR, clrDodgerBlue);
     }
   else if(type == "SELL")
     {
      ObjectCreate(0, arrowName, OBJ_ARROW_SELL, 0, time, price);
      ObjectSetInteger(0, arrowName, OBJPROP_COLOR, clrRed);
     }
     
   // Draw SL Line
   ObjectCreate(0, slLineName, OBJ_HLINE, 0, 0, sl);
   ObjectSetInteger(0, slLineName, OBJPROP_COLOR, clrOrangeRed);
   ObjectSetInteger(0, slLineName, OBJPROP_STYLE, STYLE_DASH);
   
   // Draw TP Line
   ObjectCreate(0, tpLineName, OBJ_HLINE, 0, 0, tp);
   ObjectSetInteger(0, tpLineName, OBJPROP_COLOR, clrMediumSeaGreen);
   ObjectSetInteger(0, tpLineName, OBJPROP_STYLE, STYLE_DASH);
  }

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
  {
   string currentSignal = "NONE";
   double entryPrice = 0.0;
   
   if(!IsTradingSession()) 
     {
      UpdateDashboard("NONE (Out of Session)", 0);
      return;
     }
   
   // Check new bar
   static datetime lastBarTime = 0;
   datetime currentBarTime = iTime(_Symbol, PERIOD_H4, 0);
   
   if(lastBarTime != currentBarTime)
     {
      lastBarTime = currentBarTime;
      
      double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
      double slPoints = InpStopLossPips * 10;
      
      // Placeholder condition
      double sma[];
      int handle = iMA(_Symbol, PERIOD_H4, 14, 0, MODE_SMA, PRICE_CLOSE);
      CopyBuffer(handle, 0, 1, 1, sma);
      
      if(ArraySize(sma) > 0)
        {
         if(ask > sma[0] && ask < sma[0] + (50 * point)) // Dummy condition
           {
            currentSignal = "BUY";
            entryPrice = ask;
            lastSuggestedLot = CalculateLotSize(slPoints);
            lastLiquidationPrice = CalculateLiquidation(entryPrice, lastSuggestedLot, true);
            
            double sl = entryPrice - (slPoints * point);
            double tp = entryPrice + (InpTakeProfitPips * 10 * point);
            
            DrawSignal("BUY", currentBarTime, entryPrice, sl, tp);
            trade.Buy(lastSuggestedLot, _Symbol, ask, sl, tp, "GoldMaster Scalping");
            
            if(InpSendPush) SendNotification("GoldMaster BUY Signal on XAUUSD. Suggested Lot: " + DoubleToString(lastSuggestedLot, 2));
           }
         else if(bid < sma[0] && bid > sma[0] - (50 * point)) // Dummy condition
           {
            currentSignal = "SELL";
            entryPrice = bid;
            lastSuggestedLot = CalculateLotSize(slPoints);
            lastLiquidationPrice = CalculateLiquidation(entryPrice, lastSuggestedLot, false);
            
            double sl = entryPrice + (slPoints * point);
            double tp = entryPrice - (InpTakeProfitPips * 10 * point);
            
            DrawSignal("SELL", currentBarTime, entryPrice, sl, tp);
            trade.Sell(lastSuggestedLot, _Symbol, bid, sl, tp, "GoldMaster Scalping");
            
            if(InpSendPush) SendNotification("GoldMaster SELL Signal on XAUUSD. Suggested Lot: " + DoubleToString(lastSuggestedLot, 2));
           }
        }
     }
     
   UpdateDashboard(currentSignal, entryPrice);
  }
//+------------------------------------------------------------------+
