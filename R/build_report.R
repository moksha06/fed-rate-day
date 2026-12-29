# Injects the analysis results into report/template.html and writes output/rate_day.html,
# plus a static chart (output/event_study.png) for the README.
suppressPackageStartupMessages({ library(jsonlite); library(data.table); library(ggplot2) })

res_txt <- paste(readLines("output/results.json", warn = FALSE), collapse = "\n")
ev_txt  <- paste(readLines("output/events.json", warn = FALSE), collapse = "\n")
tpl <- paste(readLines("report/template.html", warn = FALSE), collapse = "\n")
html <- sub("__RESULTS__", res_txt, tpl, fixed = TRUE)
html <- sub("__EVENTS__", ev_txt, html, fixed = TRUE)
writeLines(html, "output/rate_day.html")

# Static chart: average path after scheduled-meeting cuts
r <- fromJSON("output/results.json")
p <- as.data.table(r$scheduled$avg_paths)[type == "Cuts" & asset %in% c("QQQ", "KBE", "GLD", "BTC")]
lab <- c(QQQ = "QQQ (tech)", KBE = "Bank stocks", GLD = "Gold", BTC = "Bitcoin")
p[, name := factor(lab[asset], levels = lab)]
g <- ggplot(p, aes(t, v, colour = name, linetype = name)) +
  geom_hline(yintercept = 0, colour = "#c2c2c2") +
  geom_vline(xintercept = 0, colour = "#c2c2c2", linetype = "dashed") +
  geom_line(linewidth = 0.9) +
  scale_colour_manual(values = c("#257de0", "#f47230", "#d29a00", "#6a4ce2")) +
  scale_linetype_manual(values = c("solid", "dotted", "longdash", "solid")) +
  scale_y_continuous(labels = function(x) paste0(x, "%")) +
  labs(title = sprintf("Average move around %d scheduled Fed cuts", r$counts$scheduled$Cuts),
       subtitle = "Cumulative %, indexed to 0 five trading days before; day 0 = decision day",
       x = "Trading days from decision", y = NULL, colour = NULL, linetype = NULL,
       caption = paste("Data through", r$data_through, "| Yahoo Finance")) +
  theme_minimal(base_size = 12) +
  theme(legend.position = "top", panel.grid.minor = element_blank(),
        plot.background = element_rect(fill = "white", colour = NA))
ggsave("output/event_study.png", g, width = 8, height = 4.6, dpi = 160)
message("Wrote output/rate_day.html and output/event_study.png")
