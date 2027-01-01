# Choosing the fees

`fetch.py` downloads every round of the BTC, ETH, SOL and OKB feeds on X Layer. `fees.py` finds the smallest fee that stops positions held on both sides from costing the pool money. `stress.py` attacks the result.

```bash
pip install numpy
python3 sim/fetch.py && python3 sim/fees.py && python3 sim/stress.py
```

Results on 89,204 rounds up to 1 January 2027 (BTC, ETH and OKB from May 2024, SOL from March 2026):

- **Without fees the pool loses** on two-sided positions in every market and holding time tested. Trimming at a price step of about 0.5% is slightly generous to traders.
- **0.05% to open, 0.05% to close and 0.10% a day** covers it from 1 hour to 30 days at 5x to 30x, on average in every market. The smallest daily fee that worked was 0.073%.
- **Exceptions after fees:** two-sided 24-hour trades on OKB in the second half of 2025, 24-hour trades opened in the wildest 5% of SOL and OKB markets, 7-day trades in the wildest OKB markets, and 7-day SOL shorts (about break-even).
- **One-sided crowds are the main risk.** With half the pool reserved by traders all on one side, its worst drop was 56% to 73%. The engine's 15% limit cut that to between 21% and 31% across several markets.
- **OKB alone is too risky.** The pool's worst drop was 68% with two-sided trades, and it lost money overall against trend followers. Start with BTC.

These tests replay the past, use 24-hour trades for the pool, and leave out the crowd fee. They do not predict returns.
