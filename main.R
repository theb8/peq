#!/usr/bin/env Rscript
# Usage: Rscript main.R --year 2025

parse_args <- function(args) {
  i <- match("--year", args)
  if (is.na(i) || i == length(args)) {
    stop("Usage: Rscript main.R --year <year>", call. = FALSE)
  }
  list(year = as.integer(args[i + 1]))
}

args <- parse_args(commandArgs(trailingOnly = TRUE))

suppressMessages(pkgload::load_all(".", quiet = TRUE))

cfg <- load_config(args$year)
message("peq run for year ", cfg$year)
message("  input root: ", cfg$input_root)
message("  output dir: ", cfg$out_dir)

files <- check_sources(cfg)
message("  sources: ", nrow(files), " files checked (sha256 ok)")

raw <- list(taille = read_raw(cfg, "taille"), poids = read_raw(cfg, "poids"))
for (dataset in names(raw)) {
  message("  ", dataset, ": ", nrow(raw[[dataset]]$header), " headers, ",
          nrow(raw[[dataset]]$detail), " details")
}

corrections <- read_corrections(cfg)
dir.create(cfg$out_dir, recursive = TRUE, showWarnings = FALSE)
logs <- list()
for (dataset in names(raw)) {
  corrected <- apply_corrections(raw[[dataset]]$header, corrections, dataset)
  raw[[dataset]]$header <- corrected$data
  logs[[dataset]] <- corrected$log
}
log <- do.call(rbind, logs)
utils::write.csv(if (is.null(log)) data.frame() else log,
                 file.path(cfg$out_dir, "corrections_applied.csv"), row.names = FALSE, na = "")
message("  corrections: ", nrow(corrections), " rows, ", NROW(log), " records corrected")
