# Rate day 📉🏦🪙

**What moves when the Fed moves?** This is an event study of every Fed rate change since 2015. It compares tech stocks (QQQ or the S&P 500) with bank stocks, gold, bitcoin, stablecoin supply and the 10-year Treasury yield, from 5 trading days before each decision to 10 days after.

![Average move around scheduled Fed cuts](output/event_study.png)

> **Why I built this.** I trade tech stocks and options. Before every Fed meeting I wondered whether to hedge, sit out or lean in. I wanted data instead of headlines: what has actually happened to tech, and to the assets that are supposed to hedge it, around past decisions.

## What the data says

These results cover scheduled meetings from 2015 through December 2026: 9 cuts and 20 hikes. They show the move from the close before each decision to 5 trading days after.

| | After cuts | After hikes |
|---|---|---|
| QQQ (tech) | −0.7% on average, up 44% of the time | flat, up 60% of the time |
| Bank stocks (KBE) | −1.0%, up 44% of the time | **−1.6%, up only 25% of the time** |
| Gold (GLD) | **+1.0%, up 78% of the time** | +0.5%, up 60% of the time |
| Bitcoin | −0.1% | −3.4%, up 35% of the time |

1. **Cuts haven't reliably lifted tech.** QQQ tends to rally *into* a cut, gaining about 1.6% by the day before, and then gives some of it back. That's the classic "buy the rumor, sell the news" pattern.
2. **Gold is the most consistent responder to cuts.** It rose after 7 of the 9 scheduled cuts.
3. **Bank stocks don't like hikes in the short run.** They fell in the week after 3 of every 4 hikes.
4. **Including the March 2020 emergency cuts changes the story.** With them in, every asset's average after a cut looks much worse. That's why the report separates scheduled meetings from emergencies.

These are small samples and past averages. They're not a forecast and not investment advice.

## The interactive report

Open `output/rate_day.html` in a browser. You can switch between cuts and hikes, include or exclude the emergency cuts, and change the benchmark between QQQ and the S&P 500. The page also shows:
- which assets move with tech, using 60-day and 3-year correlations
- a row for every single decision

## How it works

```
R/fetch_data.R      downloads prices (Yahoo Finance), yields and Fed target rate (FRED), stablecoin supply (DefiLlama)
R/analysis.R        aligns everything to trading days, builds event windows, averages, correlations
R/build_report.R    writes the interactive page and the chart above
run.R               runs all three
```

```bash
Rscript run.R    # needs R 4.x with data.table, jsonlite and ggplot2
```

**Method notes**
- **Day 0** is the first trading day on or after the announcement. A Sunday emergency cut counts on Monday.
- **Bitcoin and stablecoins** trade every day, so their last value is carried onto US trading days.
- **Stablecoin prices** stay pinned near $1, so the analysis tracks *supply* (dollars in circulation) instead. That data starts in late 2017.
- **Yields** move in basis points, so they are shown as changes, not percentages.
- **Fed decisions** come from FRED's target-rate series when it is reachable. Otherwise the code uses `data/fed_rate_changes.csv`, which lists rate changes through December 2025 and should be extended when new changes happen.

## What I'd build next

- **Hold meetings:** decisions where the Fed didn't move, which needs the Fed's meeting calendar
- **Surprise vs expected:** separate decisions the market expected from ones it didn't, using fed funds futures
- **Options-implied moves:** feeds into my [options pricing project](https://github.com/moksha06/options-pricing-mc)
