# Monthly landings for the step 3 weighting, from the ZIFF (logbook) data.
#
# The ZIFF file is the corrected cumulative file written by the ZIFF scripts
# (<ziff_dir>/<year>_R/ziff_petoncle.csv). It is rewritten every year
# (preliminary records become final), so peq does not read it at each run:
# import_landings() sums it once into years/<year>/landings.csv, which is
# committed and reviewed. Each run reads that file (read_landings()) and, when
# the ZIFF file can be reached, reports any difference (check_landings()).
#
# Zone and gisement of each ZIFF record come from the peq rules
# (params/zone_rules.csv, params/gisement_rules.csv) applied to its quad and
# start position, so landings and samples use the same definitions.

# Columns of years/<year>/landings.csv.
landings_columns <- c("zone", "gisement", "mois", "cod_esp", "kg_muscle", "n_records", "source")
# Key of a landings row.
landings_key <- c("zone", "gisement", "mois", "cod_esp")
# ZIFF columns used.
ziff_columns <- c("annee", "nbpc", "date_cap", "zone_ges", "quadril", "lat_deb", "lon_deb",
                  "cod_esp", "pds_muscle")
# Landings are written to the gram; differences below this (kg) are ignored.
landings_tolerance <- 0.001

#' Folder of the ZIFF data
#'
#' `PEQ_ZIFF` (e.g. in `.Renviron`) overrides `ziff_dir` in `config.yml`. NA
#' when neither is set.
#'
#' @param cfg Configuration from [load_config()].
ziff_dir <- function(cfg) {
  env <- Sys.getenv("PEQ_ZIFF")
  path <- if (nzchar(env)) env else cfg$ziff_dir
  if (is.null(path) || is.na(path) || !nzchar(path)) return(NA_character_)
  path.expand(path)
}

#' Path of the ZIFF file of the year
#'
#' `<ziff_dir>/<year>_R/ziff_petoncle.csv`; NA when the ZIFF folder is not set.
#'
#' @param cfg Configuration from [load_config()].
ziff_file <- function(cfg) {
  dir <- ziff_dir(cfg)
  if (is.na(dir)) return(NA_character_)
  file.path(dir, paste0(cfg$year, "_R"), "ziff_petoncle.csv")
}

#' Read the ZIFF records of the year
#'
#' Reads the ZIFF file (`;`-separated, Latin-1) and keeps the records of
#' `cfg$year`, with `line` (line in the file), `mois` (month of the capture
#' date `date_cap`), `zone` (ZIFF `zone_ges`) and `quad` (ZIFF `quadril`
#' without its leading digit, e.g. `1HD50` -> `HD50`). A record of the year
#' without a capture date or a muscle weight stops the run.
#'
#' @param cfg Configuration from [load_config()].
#' @param file ZIFF file (default: [ziff_file()]).
read_ziff <- function(cfg, file = ziff_file(cfg)) {
  if (is.na(file) || !file.exists(file)) {
    stop("ZIFF file not found: ", file, ".\n",
         "Set PEQ_ZIFF in .Renviron (or ziff_dir in config.yml) to the ZIFF Data folder, ",
         "the one that holds <year>_R/ziff_petoncle.csv.", call. = FALSE)
  }
  z <- utils::read.table(file, sep = ";", header = TRUE, fileEncoding = "latin1", quote = "\"",
                         na.strings = c("NA", ""), colClasses = "character", comment.char = "")
  missing <- setdiff(ziff_columns, names(z))
  if (length(missing) > 0) {
    stop(file, ": missing column(s) ", paste(missing, collapse = ", "), call. = FALSE)
  }
  z$line <- seq_len(nrow(z)) + 1L
  z <- z[z$annee %in% as.character(cfg$year), c("line", ziff_columns)]
  if (nrow(z) == 0) stop(file, ": no record for ", cfg$year, call. = FALSE)

  for (column in c("lat_deb", "lon_deb", "pds_muscle")) {
    z[[column]] <- suppressWarnings(as.numeric(z[[column]]))
  }
  z$cod_esp <- suppressWarnings(as.integer(z$cod_esp))
  z$mois <- suppressWarnings(as.integer(substr(z$date_cap, 6, 7)))
  z$zone <- z$zone_ges
  z$quad <- sub("^[0-9]", "", z$quadril)

  bad <- is.na(z$mois) | !z$mois %in% 1:12 | is.na(z$pds_muscle) | is.na(z$cod_esp)
  if (any(bad)) {
    stop(file, ": ", sum(bad), " record(s) of ", cfg$year,
         " without a capture month, muscle weight or species code (line(s) ",
         paste(utils::head(z$line[bad], 20), collapse = ", "), ")", call. = FALSE)
  }
  rownames(z) <- NULL
  z
}

#' Monthly landings of the year from the ZIFF file
#'
#' Applies the peq zone and gisement rules to the ZIFF records of the year,
#' then sums the muscle weight by zone, gisement, month of capture and ZIFF
#' species code (612 = all scallops, 617 = Iceland scallop).
#'
#' @param cfg Configuration from [load_config()].
#' @param file ZIFF file (default: [ziff_file()]).
ziff_landings <- function(cfg, file = ziff_file(cfg)) {
  z <- read_ziff(cfg, file)
  z$zone <- apply_rules(z, read_rules("zone", cfg$year, cfg$root), "zone")$value
  z$gisement <- apply_rules(z, read_rules("gisement", cfg$year, cfg$root), "gisement")$value
  for (column in c("zone", "gisement")) z[[column]][is.na(z[[column]])] <- ""

  groups <- interaction(z[landings_key], drop = TRUE, lex.order = TRUE)
  rows <- split(seq_len(nrow(z)), groups)
  out <- do.call(rbind, lapply(rows, function(i) {
    data.frame(z[i[1], landings_key], kg_muscle = round(sum(z$pds_muscle[i]), 3),
               n_records = length(i))
  }))
  out$source <- paste0("ZIFF ", file.path(paste0(cfg$year, "_R"), basename(file)), " (",
                       format(file.mtime(file), "%Y-%m-%d"), ")")
  out <- out[order(out$zone, out$gisement, out$mois, out$cod_esp), landings_columns]
  rownames(out) <- NULL
  out
}

#' Import the landings of the year from the ZIFF file
#'
#' Writes `years/<year>/landings.csv` from [ziff_landings()]. Run it by hand
#' once the ZIFF data of the year are corrected (or again after a ZIFF
#' correction), then review the file (git diff) and commit it. The changes from
#' the previous file are listed.
#'
#' @param cfg Configuration from [load_config()].
#' @param file ZIFF file (default: [ziff_file()]).
import_landings <- function(cfg, file = ziff_file(cfg)) {
  new <- ziff_landings(cfg, file)
  path <- file.path(cfg$year_dir, "landings.csv")
  if (file.exists(path)) {
    changes <- compare_landings(read_landings(cfg, allow_empty = TRUE), new)
    if (nrow(changes) == 0) {
      message(path, ": no change")
    } else {
      message(nrow(changes), " row(s) changed in ", path, ":")
      print(changes, row.names = FALSE)
    }
  }
  dir.create(cfg$year_dir, recursive = TRUE, showWarnings = FALSE)
  x <- new
  x[] <- lapply(x, as.character)
  write_csv_plain(x, path)
  message("written: ", path, " (", nrow(new), " rows, ", format(sum(new$kg_muscle), nsmall = 1),
          " kg of muscle); review and commit it")
  invisible(new)
}

#' Read the landings of the year
#'
#' Reads `years/<year>/landings.csv` (written by [import_landings()], or typed
#' by hand for years without ZIFF, with their `source`). Stops if the file is
#' missing, has only its header line (as created by [start_year()]) or a row is
#' invalid (line numbers given).
#'
#' @param cfg Configuration from [load_config()].
#' @param allow_empty TRUE accepts a file with only its header line (used by
#'   [import_landings()], which fills it).
read_landings <- function(cfg, allow_empty = FALSE) {
  path <- file.path(cfg$year_dir, "landings.csv")
  if (!file.exists(path)) {
    stop(path, " not found. Create it from the ZIFF file with import_landings(cfg).",
         call. = FALSE)
  }
  x <- utils::read.csv(path, colClasses = "character", na.strings = character(0),
                       encoding = "UTF-8", strip.white = TRUE)
  missing <- setdiff(landings_columns, names(x))
  if (length(missing) > 0) {
    stop(path, ": missing column(s) ", paste(missing, collapse = ", "), call. = FALSE)
  }
  if (nrow(x) == 0 && !allow_empty) {
    stop(path, " is empty (header line only). Fill it from the ZIFF file with ",
         "import_landings(cfg), or type its rows by hand, with their source, for a year ",
         "without ZIFF file.", call. = FALSE)
  }
  x <- x[landings_columns]
  line <- seq_len(nrow(x)) + 1L
  x$mois <- suppressWarnings(as.integer(x$mois))
  x$cod_esp <- suppressWarnings(as.integer(x$cod_esp))
  x$kg_muscle <- suppressWarnings(as.numeric(x$kg_muscle))
  x$n_records <- suppressWarnings(as.integer(x$n_records))

  problems <- character(0)
  check <- function(bad, what) {
    if (any(bad)) problems <<- c(problems, paste0(what, " (line(s) ",
                                                   paste(line[bad], collapse = ", "), ")"))
  }
  check(!nzchar(x$zone), "zone needed on every row")
  check(is.na(x$mois) | !x$mois %in% 1:12, "mois must be 1 to 12")
  check(is.na(x$cod_esp), "cod_esp needed on every row")
  check(is.na(x$kg_muscle) | x$kg_muscle < 0, "kg_muscle must be a number >= 0")
  check(!nzchar(x$source), "source needed on every row")
  key <- do.call(paste, c(x[landings_key], sep = "|"))
  check(key %in% key[duplicated(key)], "same zone, gisement, mois and cod_esp on two rows")
  if (length(problems) > 0) {
    stop(path, ":\n  ", paste(problems, collapse = "\n  "), call. = FALSE)
  }
  x
}

#' Differences between two landings tables
#'
#' One row per key whose weight differs (by more than `landings_tolerance`) or
#' that is in one table only (missing weight = absent).
#'
#' @param old,new Landings tables ([read_landings()], [ziff_landings()]).
compare_landings <- function(old, new) {
  m <- merge(old[c(landings_key, "kg_muscle")], new[c(landings_key, "kg_muscle")],
             by = landings_key, all = TRUE, suffixes = c("_file", "_ziff"))
  a <- ifelse(is.na(m$kg_muscle_file), 0, m$kg_muscle_file)
  b <- ifelse(is.na(m$kg_muscle_ziff), 0, m$kg_muscle_ziff)
  differ <- is.na(m$kg_muscle_file) | is.na(m$kg_muscle_ziff) | abs(a - b) > landings_tolerance
  out <- m[differ, ]
  out$difference <- round(b[differ] - a[differ], 3)
  rownames(out) <- NULL
  out
}

#' Compare the landings file with the ZIFF file
#'
#' When the ZIFF file of the year can be reached, recomputes the landings and
#' warns if they differ from `years/<year>/landings.csv` (e.g. a ZIFF
#' correction since the import): rerun [import_landings()] if the change is
#' wanted. Otherwise says the check was skipped. Returns the differences.
#'
#' @param cfg Configuration from [load_config()].
#' @param landings Landings from [read_landings()].
check_landings <- function(cfg, landings = read_landings(cfg)) {
  file <- ziff_file(cfg)
  if (is.na(file) || !file.exists(file)) {
    message("landings: ZIFF file not reachable, years/", cfg$year,
            "/landings.csv not compared with it")
    return(invisible(NULL))
  }
  changes <- compare_landings(landings, ziff_landings(cfg, file))
  if (nrow(changes) > 0) {
    warning("years/", cfg$year, "/landings.csv differs from the ZIFF file on ", nrow(changes),
            " row(s) (total ", format(sum(changes$difference), nsmall = 1), " kg). ",
            "If the ZIFF change is wanted, rerun import_landings(cfg). ",
            "Details: compare_landings(read_landings(cfg), ziff_landings(cfg))", call. = FALSE)
  } else {
    message("landings: years/", cfg$year, "/landings.csv agrees with the ZIFF file")
  }
  invisible(changes)
}
