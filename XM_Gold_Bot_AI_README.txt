XM GOLD BOT AI — Starter EA v0.1

IMPORTANT
- This is starter source code, not a finished or validated trading system.
- It has not been compiled or tested in MetaTrader 5 in this environment.
- Default mode is SIGNAL_ONLY. It does not place trades by default.
- AUTO_DEMO_TEST contains a hard demo-account-only safety check.
- Do not use on a live account. Do not assume profitability.

STRATEGY IN THIS STARTER
- XAUUSD symbol only (symbol names containing XAUUSD, including common suffixes)
- Attach to M1 or M5
- EMA 8 / 50 / 200 alignment
- RSI(10) threshold confirmation
- ATR(14)-based stop distance
- Default reward:risk 1:2
- 0.5% default risk, 2% daily equity loss lock, 1 max open position
- Checks signals on completed candles

PHONE-ONLY REALITY
An Android phone can download/store this .mq5 file and monitor MT5, but MT5 Android cannot compile or run custom Expert Advisors. To compile and run it, you will eventually need MT5 desktop on a Windows computer or a Windows VPS. The website-to-EA connection and dashboard approval workflow are not implemented yet.

NEXT STEPS WHEN A WINDOWS MT5 ENVIRONMENT IS AVAILABLE
1. Open MetaEditor from MT5 desktop.
2. Create/open an Expert Advisor file and paste this source, or place the .mq5 file in MQL5/Experts.
3. Compile and resolve any compiler messages.
4. Run Strategy Tester on XAUUSD M1/M5 with realistic spread and commission.
5. Forward-test on an XM demo account in SIGNAL_ONLY first.
6. Only after validation, test AUTO_DEMO_TEST on demo with small risk.

Never share your XM password or investor password in chat. Use official XM/MetaTrader access only.
