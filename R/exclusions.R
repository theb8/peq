# Records left out of the processing, listed in years/<year>/exclusions.csv:
# detail lines (lengths, muscle weights), or whole tows / port samples (a header
# with all its detail lines). The raw file is not changed; what is left out is
# written to outputs/<year>/exclusions_applied.csv.

#' Columns of years/<year>/exclusions.csv
exclusion_columns <- c("dataset", "record", "nbpc", "no_ech", "trait", "field", "value", "n_expected",
                       "reason", "author")

#' What an exclusion leaves out: detail lines, or headers with their detail lines
exclusion_records <- c("detail", "header")

#' Read the exclusions of a year
#'
#' Reads `years/<year>/exclusions.csv`; all columns are text except
#' `n_expected`. Blank cells are NA. No file means no exclusions. Stops, with
#' the line numbers, on a row with an unknown dataset or record, no `reason`, a `field`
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
  check(!x$record %in% exclusion_records,
        paste("record must be", paste(exclusion_records, collapse = " or ")))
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

#' Leave detail lines, or whole tows and samples, out of the raw data
#'
#' Each exclusion selects records by the `nbpc`, `no_ech`, `trait` of the
#' header (blank = any), after the corrections, and by the `value` of one
#' `field` (blank = no other condition):
#' - `record = detail`: detail lines, `field` being a field of the detail line.
#'   The header stays, so the tow is still used for the CPUE;
#' - `record = header`: tows (or port samples) with all their detail lines,
#'   `field` being a field of the header. They are used nowhere.
#'
#' The run stops, listing every problem, if an exclusion selects a number of
#' records (detail lines or headers) different from `n_expected`, or a record
#' that another exclusion also leaves out.
#'
#' Returns a list with `raw` without these records and `log` (NULL if none), one
#' row per detail line or header left out: the line of `exclusions.csv`, the raw
#' file and line, the boat, sample, tow and date of the header, then `n_detail`
#' (detail lines left out with a header) or the fields of the detail line.
#' Prints how many records were left out.
#'
#' @param raw Raw data ([read_all_raw()], after [correct_all()]).
#' @param exclusions Exclusions from [read_exclusions()].
#' @param cfg Configuration from [load_config()] (names of the raw files).
exclude_records <- function(raw, exclusions, cfg) {
  problems <- character(0)
  log <- list()
  excluded <- lapply(raw, function(x) list(header = rep(FALSE, nrow(x$header)),
                                           detail = rep(FALSE, nrow(x$detail))))

  for (i in seq_len(nrow(exclusions))) {
    excl <- exclusions[i, ]
    where <- paste0("exclusion line ", i + 1, " (", excl$dataset, " ", excl$record, ")")

    match <- tryCatch({
      if (!excl$dataset %in% names(raw)) {
        stop(where, ": no ", excl$dataset, " file this year", call. = FALSE)
      }
      detail <- raw[[excl$dataset]]$detail
      header <- raw[[excl$dataset]]$header
      by_header <- excl$record == "header"
      if (!by_header) header <- header[match(detail$header_id, header$header_id), ]
      records <- if (by_header) header else detail

      match <- rep(TRUE, nrow(records))
      for (key in correction_keys) {
        if (is.na(excl[[key]])) next
        if (!key %in% names(header)) {
          stop(where, ": key '", key, "' does not exist in ", excl$dataset, call. = FALSE)
        }
        value <- as_column_type(excl[[key]], header[[key]], paste0(where, ", ", key))
        match <- match & header[[key]] %in% value
      }
      if (!is.na(excl$field)) {
        if (!excl$field %in% names(records)) {
          stop(where, ": unknown ", excl$record, " field '", excl$field, "'", call. = FALSE)
        }
        value <- as_column_type(excl$value, records[[excl$field]], paste0(where, ", value"))
        match <- match & records[[excl$field]] %in% value
      }

      if (sum(match) != excl$n_expected) {
        stop(where, ": selects ", sum(match), " record(s), n_expected = ", excl$n_expected,
             call. = FALSE)
      }
      out <- if (by_header) {
        list(header = match, detail = detail$header_id %in% header$header_id[match])
      } else {
        list(header = rep(FALSE, nrow(raw[[excl$dataset]]$header)), detail = match)
      }
      twice <- c(raw[[excl$dataset]]$header$line[out$header & excluded[[excl$dataset]]$header],
                 detail$line[out$detail & excluded[[excl$dataset]]$detail])
      if (length(twice) > 0) {
        stop(where, ": raw line(s) already left out by another exclusion: ",
             paste(utils::head(sort(twice), 10), collapse = ", "), call. = FALSE)
      }
      match
    }, error = function(e) conditionMessage(e))

    if (is.character(match)) {
      problems <- c(problems, match)
      next
    }

    for (record in exclusion_records) {
      excluded[[excl$dataset]][[record]] <- excluded[[excl$dataset]][[record]] | out[[record]]
    }
    from_header <- function(field) if (field %in% names(header)) header[[field]][match] else NA
    content <- if (by_header) {
      data.frame(n_detail = vapply(header$header_id[match],
                                   function(id) sum(detail$header_id == id), 0L))
    } else {
      detail[match, setdiff(names(detail), c("header_id", "line", "v1", correction_keys)),
             drop = FALSE]
    }
    log[[length(log) + 1]] <- data.frame(
      exclusion = i + 1, dataset = excl$dataset, record = excl$record,
      file = basename(cfg$sources$inputs[[excl$dataset]]$path), line = records$line[match],
      nbpc = from_header("nbpc"), no_ech = from_header("no_ech"), trait = from_header("trait"),
      date_header = from_header("date"), content,
      reason = excl$reason, author = excl$author, row.names = NULL)
  }

  if (length(problems) > 0) {
    stop("Exclusions failed:\n  ", paste(problems, collapse = "\n  "), call. = FALSE)
  }

  for (dataset in names(raw)) {
    for (record in exclusion_records) {
      keep <- !excluded[[dataset]][[record]]
      raw[[dataset]][[record]] <- raw[[dataset]][[record]][keep, , drop = FALSE]
      rownames(raw[[dataset]][[record]]) <- NULL
    }
  }
  if (length(log) > 0) {
    # datasets and record types have different fields: blank where a field does not exist
    columns <- unique(unlist(lapply(log, names)))
    columns <- c(setdiff(columns, c("reason", "author")), "reason", "author")
    log <- do.call(rbind, lapply(log, function(x) {
      x[setdiff(columns, names(x))] <- NA
      x[columns]
    }))
  } else {
    log <- NULL
  }
  message("exclusions: ", nrow(exclusions), " rows, ", sum(log$record == "header"),
          " tows or samples left out with their lines, ", sum(log$record == "detail"),
          " other detail lines left out")
  list(raw = raw, log = log)
}
