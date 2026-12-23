# Detail lines (lengths, muscle weights) left out of the processing, listed in
# years/<year>/exclusions.csv. The raw file is not changed; every line left out
# is written to outputs/<year>/exclusions_applied.csv.

#' Columns of years/<year>/exclusions.csv
exclusion_columns <- c("dataset", "nbpc", "no_ech", "trait", "field", "value", "n_expected",
                       "reason", "author")

#' Read the exclusions of a year
#'
#' Reads `years/<year>/exclusions.csv`; all columns are text except
#' `n_expected`. Blank cells are NA. No file means no exclusions. Stops, with
#' the line numbers, on a row with an unknown dataset, no `reason`, a `field`
#' without `value` (or the reverse), nothing to select the lines, or an
#' invalid `n_expected`.
#'
#' @param cfg Configuration from [load_config()].
read_exclusions <- function(cfg) {
  file <- file.path(cfg$year_dir, "exclusions.csv")
  if (!file.exists(file)) {
    empty <- as.data.frame(stats::setNames(
      rep(list(character(0)), length(exclusion_columns)), exclusion_columns))
    empty$n_expected <- integer(0)
    return(empty)
  }

  x <- utils::read.csv(file, colClasses = "character", na.strings = "",
                       encoding = "UTF-8", strip.white = TRUE)
  missing <- setdiff(exclusion_columns, names(x))
  if (length(missing) > 0) {
    stop(file, ": missing column(s) ", paste(missing, collapse = ", "), call. = FALSE)
  }
  x$n_expected <- suppressWarnings(as.integer(x$n_expected))

  problems <- character(0)
  check <- function(bad, what) {
    if (any(bad)) problems <<- c(problems, paste0(what, " (line(s) ",
                                                  paste(which(bad) + 1, collapse = ", "), ")"))
  }
  check(!x$dataset %in% names(raw_file_prefixes),
        paste("dataset must be", paste(names(raw_file_prefixes), collapse = " or ")))
  check(is.na(x$n_expected) | x$n_expected < 1, "n_expected must be a positive integer")
  check(is.na(x$field) != is.na(x$value), "give both field and value, or neither")
  check(rowSums(!is.na(x[c(correction_keys, "field")])) == 0,
        "give at least one of nbpc, no_ech, trait, field")
  check(is.na(x$reason), "reason needed")
  if (length(problems) > 0) {
    stop(file, ":\n  ", paste(problems, collapse = "\n  "), call. = FALSE)
  }
  x
}

#' Leave detail lines out of the raw data
#'
#' Each exclusion selects detail lines by the `nbpc`, `no_ech`, `trait` of
#' their header (blank = any), after the corrections, and by the `value` of one
#' `field` of the detail line itself (blank = every line of the sample). The
#' headers stay, so the tow is still used for the CPUE. The run stops, listing
#' every problem, if an exclusion selects a number of lines different from
#' `n_expected`, or a line that another exclusion also selects.
#'
#' Returns a list with `raw` without these lines and `log`, one row per line
#' left out (NULL if none): the line of `exclusions.csv`, the raw file and line,
#' the boat, sample, tow and date of the header, and the fields of the detail
#' line. Prints how many lines were left out.
#'
#' @param raw Raw data ([read_all_raw()], after [correct_all()]).
#' @param exclusions Exclusions from [read_exclusions()].
#' @param cfg Configuration from [load_config()] (names of the raw files).
exclude_details <- function(raw, exclusions, cfg) {
  problems <- character(0)
  log <- list()
  excluded <- lapply(raw, function(x) rep(FALSE, nrow(x$detail)))

  for (i in seq_len(nrow(exclusions))) {
    excl <- exclusions[i, ]
    where <- paste0("exclusion line ", i + 1, " (", excl$dataset, ")")

    match <- tryCatch({
      if (!excl$dataset %in% names(raw)) {
        stop(where, ": no ", excl$dataset, " file this year", call. = FALSE)
      }
      detail <- raw[[excl$dataset]]$detail
      header <- raw[[excl$dataset]]$header
      header <- header[match(detail$header_id, header$header_id), ]

      match <- rep(TRUE, nrow(detail))
      for (key in correction_keys) {
        if (is.na(excl[[key]])) next
        if (!key %in% names(header)) {
          stop(where, ": key '", key, "' does not exist in ", excl$dataset, call. = FALSE)
        }
        value <- as_column_type(excl[[key]], header[[key]], paste0(where, ", ", key))
        match <- match & header[[key]] %in% value
      }
      if (!is.na(excl$field)) {
        if (!excl$field %in% names(detail)) {
          stop(where, ": unknown detail field '", excl$field, "'", call. = FALSE)
        }
        value <- as_column_type(excl$value, detail[[excl$field]], paste0(where, ", value"))
        match <- match & detail[[excl$field]] %in% value
      }

      if (sum(match) != excl$n_expected) {
        stop(where, ": selects ", sum(match), " line(s), n_expected = ", excl$n_expected,
             call. = FALSE)
      }
      twice <- match & excluded[[excl$dataset]]
      if (any(twice)) {
        stop(where, ": line(s) already left out by another exclusion: ",
             paste(utils::head(detail$line[twice], 10), collapse = ", "), call. = FALSE)
      }
      match
    }, error = function(e) conditionMessage(e))

    if (is.character(match)) {
      problems <- c(problems, match)
      next
    }

    excluded[[excl$dataset]] <- excluded[[excl$dataset]] | match
    from_header <- function(field) if (field %in% names(header)) header[[field]][match] else NA
    fields <- setdiff(names(detail), c("header_id", "line", "v1", correction_keys))
    log[[length(log) + 1]] <- data.frame(
      exclusion = i + 1, dataset = excl$dataset,
      file = basename(cfg$sources$inputs[[excl$dataset]]$path), line = detail$line[match],
      nbpc = from_header("nbpc"), no_ech = from_header("no_ech"), trait = from_header("trait"),
      date_header = from_header("date"), detail[match, fields, drop = FALSE],
      reason = excl$reason, author = excl$author, row.names = NULL)
  }

  if (length(problems) > 0) {
    stop("Exclusions failed:\n  ", paste(problems, collapse = "\n  "), call. = FALSE)
  }

  for (dataset in names(raw)) {
    raw[[dataset]]$detail <- raw[[dataset]]$detail[!excluded[[dataset]], , drop = FALSE]
    rownames(raw[[dataset]]$detail) <- NULL
  }
  if (length(log) > 0) {
    # the two datasets have different detail fields: blank where a field does not exist
    columns <- unique(unlist(lapply(log, names)))
    columns <- c(setdiff(columns, c("reason", "author")), "reason", "author")
    log <- do.call(rbind, lapply(log, function(x) {
      x[setdiff(columns, names(x))] <- NA
      x[columns]
    }))
  } else {
    log <- NULL
  }
  message("exclusions: ", nrow(exclusions), " rows, ", NROW(log), " detail lines left out")
  list(raw = raw, log = log)
}
