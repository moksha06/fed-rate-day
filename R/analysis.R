# Event study: how do tech stocks, bank stocks, gold, bitcoin, stablecoin supply and Treasury
# yields move in the days around a Fed rate decision? Writes output/results.json.

suppressPackageStartupMessages({
  library(data.table)
  library(jsonlite)
})

WINDOW <- -5:10          # trading days around the decision (day 0 = decision day)
CORR_DAYS <- 60          # rolling correlation window
dir.create("output", showWarnings = FALSE)

# ---------- 1. Load and align everything to US trading days ----------
prices <- fread("data/prices.csv")[, date := as.IDate(date)]
wide <- dcast(prices, date ~ asset, value.var = "close")
setkey(wide, date)
days <- wide[!is.na(QQQ), .(date)]           # NYSE trading calendar, taken from QQQ

# Carry the last value forward onto trading days (bitcoin and stablecoins also trade on weekends)
on_trading_days <- function(dt, col) {
  x <- dt[, .(date = as.IDate(date), v = get(col))][!is.na(v)]
  setkey(x, date)
  x[days, roll = TRUE][, v]
}

panel <- data.table(date = days$date)
for (a in c("QQQ", "SPY", "KBE", "GLD", "BTC")) panel[[a]] <- on_trading_days(wide, a)

stable <- fread("data/stablecoins.csv")
panel$STABLE <- on_trading_days(stable, "value")

# Yields: FRED if it was reachable, otherwise Yahoo (^TNX = 10-year, ^IRX = 3-month)
if (file.exists("data/fred.csv")) {
  fred <- fread("data/fred.csv")
  panel$Y10 <- on_trading_days(fred[series == "UST10Y"], "value")
  yield_source <- "FRED DGS10"
} else {
  panel$Y10 <- on_trading_days(wide, "TNX")
  yield_source <- "Yahoo ^TNX"
}

# ---------- 2. Fed decisions ----------
if (file.exists("data/fred.csv") && nrow(fred[series == "FED_UPPER"]) > 0) {
  tgt <- fred[series == "FED_UPPER"][order(date)]
  tgt[, change_bp := round((value - shift(value)) * 100)]
  ev <- tgt[!is.na(change_bp) & change_bp != 0]
  # FRED dates the new target from its effective date, the day after the announcement
  ev <- ev[, .(announced = as.IDate(date) - 1L, change_bp)]
  rate_source <- "FRED DFEDTARU"
} else {
  ev <- fread("data/fed_rate_changes.csv")[, .(announced = as.IDate(announced), change_bp)]
  rate_source <- "data/fed_rate_changes.csv"
}
ev[, type := fifelse(change_bp > 0, "Hikes", "Cuts")]
# Day 0 is the first trading day on or after the announcement (a Sunday cut counts on Monday)
ev[, i0 := findInterval(as.integer(announced) - 1L, as.integer(panel$date)) + 1L]
ev <- ev[i0 + min(WINDOW) >= 1 & i0 + max(WINDOW) <= nrow(panel)]
ev[, day0 := panel$date[i0]]
# The two March 2020 COVID cuts were unscheduled emergencies during a crash; they can dominate averages
ev[, emergency := announced %in% as.IDate(c("2020-03-03", "2020-03-15"))]

# ---------- 3. Event-study paths ----------
pct_assets <- c("QQQ", "SPY", "KBE", "GLD", "BTC", "STABLE")
path_for <- function(i0, col) {
  idx <- i0 + WINDOW
  base <- panel[[col]][i0 + min(WINDOW)]
  if (col == "Y10") (panel[[col]][idx] - base) * 100      # basis points
  else (panel[[col]][idx] / base - 1) * 100                # percent
}
# Headline move: from the close before the decision to 5 trading days after
after5 <- function(i0, col) {
  pre <- panel[[col]][i0 - 1L]; post <- panel[[col]][i0 + 5L]
  if (col == "Y10") (post - pre) * 100 else (post / pre - 1) * 100
}
study <- function(e) {
  paths <- rbindlist(lapply(seq_len(nrow(e)), function(k) {
    rbindlist(lapply(c(pct_assets, "Y10"), function(col)
      data.table(type = e$type[k], day0 = e$day0[k], asset = col, t = WINDOW, v = path_for(e$i0[k], col))))
  }))
  kpis <- rbindlist(lapply(c(pct_assets, "Y10"), function(col) {
    x <- e[, .(type, m = mapply(after5, i0, MoreArgs = list(col = col)))]
    x[, .(asset = col, v = mean(m, na.rm = TRUE), up_share = mean(m > 0, na.rm = TRUE), n = sum(!is.na(m))), by = type]
  }))
  list(paths = paths, avg_paths = paths[, .(v = mean(v, na.rm = TRUE)), by = .(type, asset, t)], kpis = kpis)
}
all_ev <- study(ev)
sched_ev <- study(ev[emergency == FALSE])
paths <- all_ev$paths

# ---------- 4. Who moves with tech? Correlations of daily changes ----------
chg <- panel[, .(date,
  QQQ = QQQ / shift(QQQ) - 1, SPY = SPY / shift(SPY) - 1, KBE = KBE / shift(KBE) - 1,
  GLD = GLD / shift(GLD) - 1, BTC = BTC / shift(BTC) - 1, STABLE = STABLE / shift(STABLE) - 1,
  Y10 = Y10 - shift(Y10))][-1]
corr_table <- function(bench) {
  others <- setdiff(c("QQQ", "SPY", "KBE", "BTC", "STABLE", "GLD", "Y10"), bench)
  recent <- tail(chg, CORR_DAYS); since3y <- chg[date >= max(date) - 365 * 3]
  rbindlist(lapply(others, function(a) data.table(
    asset = a,
    recent = cor(recent[[bench]], recent[[a]], use = "complete.obs"),
    three_year = cor(since3y[[bench]], since3y[[a]], use = "complete.obs"))))
}

# Per-decision table: 5-day move for each asset
for (col in c(pct_assets, "Y10")) ev[[paste0("a5_", col)]] <- mapply(after5, ev$i0, MoreArgs = list(col = col))
events_out <- lapply(seq_len(nrow(ev)), function(k) list(
  announced = as.character(ev$announced[k]), change_bp = ev$change_bp[k], type = ev$type[k],
  emergency = ev$emergency[k],
  after5 = setNames(lapply(c(pct_assets, "Y10"), function(c) { v <- ev[[paste0("a5_", c)]][k]; if (is.na(v)) NULL else round(v, 3) }),
                    c(pct_assets, "Y10"))))
write_json(events_out, "output/events.json", auto_unbox = TRUE, null = "null", pretty = TRUE)

# A headline written from the data rather than assumed
sk <- sched_ev$kpis
q <- sk[type == "Cuts" & asset == "QQQ"]; g <- sk[type == "Cuts" & asset == "GLD"]
headline <- if (g$up_share > q$up_share && g$v > q$v) {
  sprintf("Fed cuts haven't reliably lifted tech. Gold rose after %d%% of them.", round(g$up_share * 100))
} else {
  sprintf("After Fed cuts, tech rose %d%% of the time. Here's what moved with it.", round(q$up_share * 100))
}

# ---------- 5. Save ----------
res <- list(
  headline = headline,
  generated = format(Sys.time(), "%Y-%m-%d"),
  data_through = as.character(max(panel$date)),
  sources = list(prices = "Yahoo Finance (adjusted close)", yields = yield_source,
                 decisions = rate_source, stablecoins = "DefiLlama, total USD-pegged supply"),
  window = WINDOW,
  events = ev[, .(announced = as.character(announced), day0 = as.character(day0), change_bp, type, emergency)],
  counts = list(all = as.list(table(ev$type)), scheduled = as.list(table(ev[emergency == FALSE]$type))),
  all = list(avg_paths = all_ev$avg_paths, kpis = all_ev$kpis),
  scheduled = list(avg_paths = sched_ev$avg_paths, kpis = sched_ev$kpis),
  corr = list(QQQ = corr_table("QQQ"), SPY = corr_table("SPY"))
)
write_json(res, "output/results.json", auto_unbox = TRUE, digits = 4, pretty = TRUE)
fwrite(paths, "output/event_paths.csv")
message(sprintf("Analysed %d cuts and %d hikes through %s. Wrote output/results.json.",
                sum(ev$type == "Cuts"), sum(ev$type == "Hikes"), max(panel$date)))
