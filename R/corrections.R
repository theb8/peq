#' Columns of years/<year>/corrections.csv
correction_columns <- c("dataset", "nbpc", "no_ech", "trait", "field", "old_value",
                        "new_value", "n_expected", "reason", "author")

#' Key columns of a correction (blank = wildcard)
correction_keys <- c("nbpc", "no_ech", "trait")

#' Read the corrections of a year
#'
#' Reads `years/<year>/corrections.csv`; all columns are text except
#' `n_expected`. Blank cells are NA. No file means no corrections.
#'
#' @param cfg Configuration from [load_config()].
read_corrections <- function(cfg) {
  file <- file.path(cfg$year_dir, "corrections.csv")
  if (!file.exists(file)) {
    empty <- as.data.frame(stats::setNames(
      rep(list(character(0)), length(correction_columns)), correction_columns))
    empty$n_expected <- integer(0)
    return(empty)
  }

  x <- utils::read.csv(file, colClasses = "character", na.strings = "",
                       encoding = "UTF-8", strip.white = TRUE)
  missing <- setdiff(correction_columns, names(x))
  if (length(missing) > 0) {
    stop(file, ": missing column(s) ", paste(missing, collapse = ", "), call. = FALSE)
  }

  n <- suppressWarnings(as.integer(x$n_expected))
  bad <- is.na(n) | n < 1
  if (any(bad)) {
    stop(file, ": n_expected must be a positive integer (row(s) ",
         paste(which(bad) + 1, collapse = ", "), ")", call. = FALSE)
  }
  x$n_expected <- n
  x
}

#' Convert a correction value (text) to the type of a data column
#'
#' Returns NA for a blank value; stops with `what` in the message if the text
#' is not a valid value of that type.
#'
#' @param value Single character value (NA = blank).
#' @param column Data column whose type is used.
#' @param what Description used in error messages.
as_column_type <- function(value, column, what) {
  if (is.character(column)) {
    return(value)
  }
  if (is.na(value)) {
    return(if (is.integer(column)) NA_integer_ else NA_real_)
  }
  converted <- suppressWarnings(if (is.integer(column)) as.integer(value) else as.numeric(value))
  if (is.na(converted) || (is.integer(column) && grepl(".", value, fixed = TRUE))) {
    stop(what, ": '", value, "' is not a valid ", class(column)[1], call. = FALSE)
  }
  converted
}

#' Apply the corrections of one dataset to its header records
#'
#' Each correction selects records by `nbpc`, `no_ech`, `trait` (blank =
#' wildcard) and sets `field` to `new_value`. The run stops, listing every
#' problem, if a correction
#' 1. matches a number of records different from `n_expected`, or
#' 2. finds a current value different from `old_value` (blank = must be missing).
#'
#' Corrections are applied in file order. Returns a list with the corrected
#' `data` and `log`, one row per corrected record.
#'
#' @param data Header records (from [read_raw()]).
#' @param corrections Corrections (from [read_corrections()]).
#' @param dataset Dataset name ("taille" or "poids"); other rows are ignored.
apply_corrections <- function(data, corrections, dataset) {
  rows <- which(corrections$dataset == dataset)
  problems <- character(0)
  log <- list()

  for (i in rows) {
    corr <- corrections[i, ]
    where <- paste0("correction row ", i + 1, " (", corr$field, ")")

    result <- tryCatch({
      if (!corr$field %in% names(data)) {
        stop(where, ": unknown field '", corr$field, "' in ", dataset, call. = FALSE)
      }

      match <- rep(TRUE, nrow(data))
      for (key in correction_keys) {
        if (is.na(corr[[key]])) next
        if (!key %in% names(data)) {
          stop(where, ": key '", key, "' does not exist in ", dataset, call. = FALSE)
        }
        value <- as_column_type(corr[[key]], data[[key]], paste0(where, ", ", key))
        match <- match & data[[key]] %in% value
      }

      if (sum(match) != corr$n_expected) {
        stop(where, ": key matches ", sum(match), " record(s), n_expected = ",
             corr$n_expected, call. = FALSE)
      }

      column <- data[[corr$field]]
      old <- as_column_type(corr$old_value, column, paste0(where, ", old_value"))
      new <- as_column_type(corr$new_value, column, paste0(where, ", new_value"))
      current <- column[match]
      ok <- if (is.na(old)) is.na(current) else !is.na(current) & current == old
      if (!all(ok)) {
        stop(where, ": current value differs from old_value '",
             ifelse(is.na(corr$old_value), "", corr$old_value), "' at line(s) ",
             paste(data$line[match][!ok], collapse = ", "), " (current: ",
             paste(ifelse(is.na(current[!ok]), "<blank>", current[!ok]), collapse = ", "), ")",
             call. = FALSE)
      }

      list(match = match, current = current, new = new)
    }, error = function(e) conditionMessage(e))

    if (is.character(result)) {
      problems <- c(problems, result)
      next
    }

    data[[corr$field]][result$match] <- result$new
    log[[length(log) + 1]] <- data.frame(
      correction = i + 1, dataset = dataset, line = data$line[result$match],
      nbpc = data$nbpc[result$match],
      no_ech = if ("no_ech" %in% names(data)) data$no_ech[result$match] else NA,
      trait = if ("trait" %in% names(data)) data$trait[result$match] else NA,
      field = corr$field, old_value = as.character(result$current),
      new_value = as.character(result$new), reason = corr$reason, author = corr$author
    )
  }

  if (length(problems) > 0) {
    stop("Corrections failed for ", dataset, ":\n  ", paste(problems, collapse = "\n  "),
         call. = FALSE)
  }

  list(data = data, log = if (length(log) > 0) do.call(rbind, log) else NULL)
}

#' Apply the corrections to the header records of every dataset
#'
#' Returns a list with the corrected `raw` data and `log`, the corrections
#' applied (one row per corrected record), and prints how many were applied.
#'
#' @param raw Raw data from [read_all_raw()].
#' @param corrections Corrections from [read_corrections()].
correct_all <- function(raw, corrections) {
  logs <- list()
  for (dataset in names(raw)) {
    corrected <- apply_corrections(raw[[dataset]]$header, corrections, dataset)
    raw[[dataset]]$header <- corrected$data
    logs[[dataset]] <- corrected$log
  }
  log <- do.call(rbind, logs)
  message("corrections: ", nrow(corrections), " rows, ", NROW(log), " records corrected")
  list(raw = raw, log = log)
}
