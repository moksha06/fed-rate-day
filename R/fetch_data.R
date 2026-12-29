# Downloads every series the analysis needs and caches it as CSV in data/.
# Sources: Yahoo Finance (prices), FRED (yields and the Fed's target rate), DefiLlama (stablecoin supply).

suppressPackageStartupMessages({
  library(jsonlite)
  library(data.table)
})

START <- as.Date("2015-01-01")
DATA_DIR <- "data"
dir.create(DATA_DIR, showWarnings = FALSE)

# Assets: ticker on Yahoo -> short name used everywhere else
ASSETS <- c(
  QQQ       = "QQQ",   # Nasdaq-100: the tech benchmark
  SPY       = "SPY",   # S&P 500
  KBE       = "KBE",   # SPDR S&P Bank ETF: bank stocks
  GLD       = "GLD",   # gold
  `BTC-USD` = "BTC",   # bitcoin
  `^TNX`    = "TNX",   # 10-year Treasury yield (fallback if FRED is unreachable)
  `^IRX`    = "IRX"    # 13-week T-bill yield (fallback if FRED is unreachable)
)

# Yields and the Fed's target-range upper bound from FRED
FRED_SERIES <- c(
  DGS10    = "UST10Y",  # 10-year Treasury yield, %
  DGS2     = "UST2Y",   # 2-year Treasury yield, %
  DFEDTARU = "FED_UPPER" # Fed funds target range, upper limit, %
)

# Retry a download a few times: these sites sometimes time out.
# Uses the curl command-line tool (built into macOS) over HTTP/1.1, which FRED handles more reliably.
fetch_text <- function(url, tries = 4) {
  for (i in seq_len(tries)) {
    tmp <- tempfile()
    ok <- tryCatch({
      suppressWarnings(utils::download.file(
        url, tmp, method = "curl", quiet = TRUE,
        extra = "--http1.1 --max-time 90 -L -A 'Mozilla/5.0'"
      )) == 0
    }, error = function(e) FALSE)
    if (ok && file.exists(tmp) && file.size(tmp) > 0) {
      out <- paste(readLines(tmp, warn = FALSE), collapse = "\n")
      unlink(tmp)
      return(out)
    }
    unlink(tmp)
    Sys.sleep(3 * i)
  }
  stop("Could not download: ", url)
}

yahoo_daily <- function(ticker) {
  p1 <- as.integer(as.POSIXct(START, tz = "UTC"))
  p2 <- as.integer(Sys.time())
  url <- sprintf(
    "https://query1.finance.yahoo.com/v8/finance/chart/%s?period1=%d&period2=%d&interval=1d&events=div%%2Csplit",
    utils::URLencode(ticker, reserved = TRUE), p1, p2
  )
  j <- fromJSON(fetch_text(url))
  res <- j$chart$result
  # Adjusted close accounts for dividends and splits, so returns are total returns
  adj <- tryCatch(res$indicators$adjclose[[1]]$adjclose[[1]], error = function(e) NULL)
  if (is.null(adj)) adj <- res$indicators$quote[[1]]$close[[1]]  # indices such as ^TNX have no adjusted close
  data.table(
    date  = as.Date(as.POSIXct(res$timestamp[[1]], origin = "1970-01-01", tz = "America/New_York")),
    close = adj
  )[!is.na(close)]
}

fred_daily <- function(id) {
  url <- sprintf("https://fred.stlouisfed.org/graph/fredgraph.csv?id=%s&cosd=%s", id, START)
  d <- fread(text = fetch_text(url), na.strings = c(".", ""))
  setnames(d, c("date", "value"))
  d[, date := as.Date(date)][!is.na(value)]
}

stablecoin_supply <- function() {
  # Total USD-pegged stablecoins in circulation, all chains (DefiLlama)
  j <- fromJSON(fetch_text("https://stablecoins.llama.fi/stablecoincharts/all"))
  data.table(
    date  = as.Date(as.POSIXct(as.numeric(j$date), origin = "1970-01-01", tz = "UTC")),
    value = j$totalCirculatingUSD$peggedUSD
  )[!is.na(value) & date >= START]
}

message("Downloading prices...")
prices <- rbindlist(lapply(names(ASSETS), function(tk) {
  d <- yahoo_daily(tk); d[, asset := ASSETS[[tk]]]; d
}))
fwrite(prices, file.path(DATA_DIR, "prices.csv"))

message("Downloading stablecoin supply...")
fwrite(stablecoin_supply(), file.path(DATA_DIR, "stablecoins.csv"))

# FRED is the best source for yields and the Fed's target rate, but it sometimes refuses
# connections. If it does, the analysis falls back to Yahoo yields and data/fed_rate_changes.csv.
message("Downloading FRED series...")
fred <- tryCatch(rbindlist(lapply(names(FRED_SERIES), function(id) {
  d <- fred_daily(id); d[, series := FRED_SERIES[[id]]]; d
})), error = function(e) { message("FRED unavailable (", conditionMessage(e), "); using fallbacks."); NULL })
if (!is.null(fred)) fwrite(fred, file.path(DATA_DIR, "fred.csv"))

writeLines(format(Sys.time(), "%Y-%m-%d %H:%M %Z"), file.path(DATA_DIR, "downloaded_at.txt"))
message("Done. Files are in data/.")
