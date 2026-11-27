//+------------------------------------------------------------------+
//| XM GOLD BOT AI - Starter EA v0.1                                 |
//| Demo-first starter. XAUUSD only.                                 |
//| Attach to an XM MT5 XAUUSD M1 or M5 chart.                        |
//+------------------------------------------------------------------+
#property copyright "XM GOLD BOT AI"
#property version   "0.10"
#property strict

#include <Trade/Trade.mqh>
CTrade trade;

enum ENUM_BOT_MODE
{
   SIGNAL_ONLY = 0,       // Alerts only; does not place orders
   AUTO_DEMO_TEST = 1     // Places orders; use on DEMO only
};

input ENUM_BOT_MODE InpMode             = SIGNAL_ONLY;
input double        InpRiskPercent       = 0.5;     // Risk per trade (% of equity)
input double        InpDailyLossLimitPct = 2.0;     // Stop opening trades after daily equity loss
input int           InpMaxOpenPositions  = 1;
input double        InpRewardRisk        = 2.0;     // TP distance = SL distance x this value
input int           InpFastEMA           = 8;
input int           InpMidEMA            = 50;
input int           InpSlowEMA           = 200;
input int           InpRSIPeriod         = 10;
input double        InpBuyRSI             = 55.0;
input double        InpSellRSI            = 45.0;
input int           InpATRPeriod          = 14;
input double        InpATRStopMultiplier = 1.5;
input ulong         InpMagicNumber        = 22112026;
input int           InpMaxSpreadPoints   = 100;     // Adjust after checking XM symbol specs
input bool          InpEnablePushAlerts  = false;   // Configure MT5 notifications separately

int hFast = INVALID_HANDLE;
int hMid  = INVALID_HANDLE;
int hSlow = INVALID_HANDLE;
int hRSI  = INVALID_HANDLE;
int hATR  = INVALID_HANDLE;

datetime lastBarTime = 0;
int dayKey = -1;
double dayStartEquity = 0.0;
bool dailyLossLocked = false;

//+------------------------------------------------------------------+
int DateKey(datetime value)
{
   MqlDateTime dt;
   TimeToStruct(value, dt);
   return dt.year * 1000 + dt.day_of_year;
}

//+------------------------------------------------------------------+
bool IsGoldSymbol()
{
   // Allows common broker suffixes, e.g. XAUUSD#, XAUUSD.pro.
   return (StringFind(_Symbol, "XAUUSD") >= 0);
}

//+------------------------------------------------------------------+
void UpdateDailyGuard()
{
   int today = DateKey(TimeCurrent());
   if(today != dayKey)
   {
      dayKey = today;
      dayStartEquity = AccountInfoDouble(ACCOUNT_EQUITY);
      dailyLossLocked = false;
      Print("XM GOLD BOT AI: New server day. Daily equity baseline = ",
            DoubleToString(dayStartEquity, 2));
   }

   if(dayStartEquity > 0.0)
   {
      double lossPct = 100.0 * (dayStartEquity - AccountInfoDouble(ACCOUNT_EQUITY))
                       / dayStartEquity;
      if(lossPct >= InpDailyLossLimitPct)
         dailyLossLocked = true;
   }
}

//+------------------------------------------------------------------+
bool IsNewBar()
{
   datetime current = iTime(_Symbol, _Period, 0);
   if(current == 0 || current == lastBarTime)
      return false;
   lastBarTime = current;
   return true;
}

//+------------------------------------------------------------------+
bool ReadValue(int handle, int shift, double &value)
{
   double data[];
   ArraySetAsSeries(data, true);
   if(CopyBuffer(handle, 0, shift, 1, data) != 1)
      return false;
   value = data[0];
   return true;
}

//+------------------------------------------------------------------+
int CountOurPositions()
{
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;
      if(PositionSelectByTicket(ticket))
      {
         if(PositionGetString(POSITION_SYMBOL) == _Symbol &&
            (ulong)PositionGetInteger(POSITION_MAGIC) == InpMagicNumber)
            count++;
      }
   }
   return count;
}

//+------------------------------------------------------------------+
double NormalizeVolume(double volume)
{
   double minVol = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxVol = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double step   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

   if(step <= 0.0)
      return 0.0;

   volume = MathFloor(volume / step) * step;
   volume = MathMax(minVol, MathMin(maxVol, volume));

   int digits = 2;
   if(step >= 1.0) digits = 0;
   else if(step >= 0.1) digits = 1;
   else if(step >= 0.01) digits = 2;
   else if(step >= 0.001) digits = 3;

   return NormalizeDouble(volume, digits);
}

//+------------------------------------------------------------------+
double CalculateLots(double stopDistancePrice)
{
   double equity   = AccountInfoDouble(ACCOUNT_EQUITY);
   double riskCash = equity * InpRiskPercent / 100.0;
   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double tickVal  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);

   if(stopDistancePrice <= 0.0 || tickSize <= 0.0 || tickVal <= 0.0)
      return 0.0;

   double lossPerLot = (stopDistancePrice / tickSize) * tickVal;
   if(lossPerLot <= 0.0)
      return 0.0;

   return NormalizeVolume(riskCash / lossPerLot);
}

//+------------------------------------------------------------------+
bool GetSignal(bool &buySignal, double &atrValue)
{
   buySignal = false;
   double fast, mid, slow, rsi;

   // Use the last completed candle (shift 1), not the still-forming candle.
   if(!ReadValue(hFast, 1, fast) ||
      !ReadValue(hMid, 1, mid) ||
      !ReadValue(hSlow, 1, slow) ||
      !ReadValue(hRSI, 1, rsi) ||
      !ReadValue(hATR, 1, atrValue))
      return false;

   bool bullish = (fast > mid && mid > slow && rsi >= InpBuyRSI);
   bool bearish = (fast < mid && mid < slow && rsi <= InpSellRSI);

   if(bullish)
   {
      buySignal = true;
      return true;
   }
   if(bearish)
   {
      buySignal = false;
      return true;
   }
   return false;
}

//+------------------------------------------------------------------+
void SendSignalAlert(string direction, double rsi, double atr)
{
   string message = "XM GOLD BOT AI | " + _Symbol + " " +
                    EnumToString((ENUM_TIMEFRAMES)_Period) + " | " +
                    direction + " setup | RSI=" + DoubleToString(rsi, 1) +
                    " | ATR=" + DoubleToString(atr, _Digits) +
                    " | Signal only unless AUTO_DEMO_TEST is enabled.";
   Print(message);
   Alert(message);
   if(InpEnablePushAlerts)
      SendNotification(message);
}

//+------------------------------------------------------------------+
void TryOpenTrade(bool isBuy, double atrValue)
{
   if(InpMode != AUTO_DEMO_TEST)
   {
      Print("Signal-only mode: no order sent.");
      return;
   }

   // Hard safety: do not permit this starter EA to trade a live account.
   if(!((ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE)
        == ACCOUNT_TRADE_MODE_DEMO))
   {
      Print("SAFETY BLOCK: AUTO mode is restricted to an MT5 DEMO account.");
      Alert("XM GOLD BOT AI: AUTO mode blocked. Please use an XM DEMO account.");
      return;
   }

   if(dailyLossLocked)
   {
      Print("Daily loss guard active. No new trades.");
      return;
   }

   if(CountOurPositions() >= InpMaxOpenPositions)
   {
      Print("Maximum open position limit reached.");
      return;
   }

   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick))
      return;

   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(point <= 0.0)
      return;

   double spreadPoints = (tick.ask - tick.bid) / point;
   if(spreadPoints > InpMaxSpreadPoints)
   {
      Print("Spread filter blocked entry. Spread points = ",
            DoubleToString(spreadPoints, 1));
      return;
   }

   double stopDistance = atrValue * InpATRStopMultiplier;
   int stopsLevel = (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   double minStop = stopsLevel * point;
   stopDistance = MathMax(stopDistance, minStop + 2.0 * point);

   double entry = isBuy ? tick.ask : tick.bid;
   double sl = isBuy ? entry - stopDistance : entry + stopDistance;
   double tp = isBuy ? entry + stopDistance * InpRewardRisk
                     : entry - stopDistance * InpRewardRisk;

   sl = NormalizeDouble(sl, _Digits);
   tp = NormalizeDouble(tp, _Digits);

   double lots = CalculateLots(stopDistance);
   if(lots <= 0.0)
   {
      Print("Lot calculation failed. Check broker symbol tick size/value.");
      return;
   }

   trade.SetExpertMagicNumber(InpMagicNumber);
   trade.SetDeviationInPoints(30);

   bool result = false;
   if(isBuy)
      result = trade.Buy(lots, _Symbol, 0.0, sl, tp, "XM Gold Bot AI BUY");
   else
      result = trade.Sell(lots, _Symbol, 0.0, sl, tp, "XM Gold Bot AI SELL");

   if(!result)
   {
      Print("Order failed. Retcode=", trade.ResultRetcode(),
            " | ", trade.ResultRetcodeDescription());
   }
   else
   {
      Print("DEMO order sent: ", isBuy ? "BUY" : "SELL",
            " lots=", DoubleToString(lots, 2),
            " SL=", DoubleToString(sl, _Digits),
            " TP=", DoubleToString(tp, _Digits));
   }
}

//+------------------------------------------------------------------+
int OnInit()
{
   if(!IsGoldSymbol())
   {
      Print("This EA is designed for XAUUSD only. Current symbol: ", _Symbol);
      return INIT_FAILED;
   }

   if(InpRiskPercent <= 0.0 || InpRiskPercent > 1.0 ||
      InpDailyLossLimitPct <= 0.0 || InpDailyLossLimitPct > 3.0 ||
      InpMaxOpenPositions < 1 || InpMaxOpenPositions > 3 ||
      InpRewardRisk < 1.0)
   {
      Print("Invalid risk inputs. Use risk <= 1%, daily loss <= 3%, max positions <= 3.");
      return INIT_PARAMETERS_INCORRECT;
   }

   hFast = iMA(_Symbol, _Period, InpFastEMA, 0, MODE_EMA, PRICE_CLOSE);
   hMid  = iMA(_Symbol, _Period, InpMidEMA, 0, MODE_EMA, PRICE_CLOSE);
   hSlow = iMA(_Symbol, _Period, InpSlowEMA, 0, MODE_EMA, PRICE_CLOSE);
   hRSI  = iRSI(_Symbol, _Period, InpRSIPeriod, PRICE_CLOSE);
   hATR  = iATR(_Symbol, _Period, InpATRPeriod);

   if(hFast == INVALID_HANDLE || hMid == INVALID_HANDLE ||
      hSlow == INVALID_HANDLE || hRSI == INVALID_HANDLE ||
      hATR == INVALID_HANDLE)
   {
      Print("Failed to create indicator handles.");
      return INIT_FAILED;
   }

   trade.SetExpertMagicNumber(InpMagicNumber);
   UpdateDailyGuard();

   Print("XM GOLD BOT AI v0.1 initialized on ", _Symbol,
         " / ", EnumToString((ENUM_TIMEFRAMES)_Period),
         ". Mode=", InpMode == SIGNAL_ONLY ? "SIGNAL_ONLY" : "AUTO_DEMO_TEST");
   Print("Attach to XAUUSD M1 or M5. Start with SIGNAL_ONLY and Strategy Tester.");
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(hFast != INVALID_HANDLE) IndicatorRelease(hFast);
   if(hMid  != INVALID_HANDLE) IndicatorRelease(hMid);
   if(hSlow != INVALID_HANDLE) IndicatorRelease(hSlow);
   if(hRSI  != INVALID_HANDLE) IndicatorRelease(hRSI);
   if(hATR  != INVALID_HANDLE) IndicatorRelease(hATR);
}

//+------------------------------------------------------------------+
void OnTick()
{
   UpdateDailyGuard();

   if(!IsNewBar())
      return;

   if(Bars(_Symbol, _Period) < InpSlowEMA + 20)
      return;

   bool isBuy = false;
   double atr = 0.0;
   if(!GetSignal(isBuy, atr))
      return;

   double rsi = 0.0;
   ReadValue(hRSI, 1, rsi);

   SendSignalAlert(isBuy ? "BUY" : "SELL", rsi, atr);
   TryOpenTrade(isBuy, atr);
}
//+------------------------------------------------------------------+
