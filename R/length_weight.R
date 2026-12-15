# Length-weight relations: muscle weight (g) = exp(slope x log(length in mm) + intercept).
#
# params/length_weight.csv keeps every relation ever used, one row each:
# - origin = legacy_sas: copied from the SAS programs (values not explained);
# - origin = survey_fit: a fit exported by the research survey scripts
#   (lw_fits_<annee>.csv, see survey_export/write_lw_fits.R), named by fit_id.
# Only status = in_use rows are used; archived rows are kept as a record.
# step = 2 or 3 (SAS step that uses the relation), blank = both.

# Columns of params/length_weight.csv.
lw_columns <- c("valid_from", "valid_to", "zone", "esp", "step", "s_zone", "slope", "intercept",
                "status", "origin", "fit_id", "source", "updated")
# Columns needed in the survey export files.
lw_fit_columns <- c("fit_id", "esp", "slope", "intercept")
# A survey_fit row matches its export if slope and intercept differ by at most this
# (allows values rounded to 5 decimals, as in SAS).
lw_tolerance <- 1e-5

#' Read the whole length-weight file and check its rows
#'
#' Every row (any status, any year) must have zone, esp (1 or 2), slope and
#' intercept; `step` is 2, 3 or blank; `status` is in_use or archived; `origin`
#' is legacy_sas or survey_fit, and a survey_fit row names its `fit_id`.
#' Problems stop the run with the line numbers of the file.
#'
#' @param root Project root.
read_length_weight_file <- function(root = ".") {
  file <- file.path(root, "params", "length_weight.csv")
  lw <- utils::read.csv(file, colClasses = "character", na.strings = "", encoding = "UTF-8",
                        strip.white = TRUE)
  missing <- setdiff(lw_columns, names(lw))
  if (length(missing) > 0) {
    stop(file, ": missing column(s) ", paste(missing, collapse = ", "), call. = FALSE)
  }
  lw <- lw[lw_columns]
  line <- seq_len(nrow(lw)) + 1L
  for (column in c("valid_from", "valid_to", "slope", "intercept")) {
    lw[[column]] <- suppressWarnings(as.numeric(lw[[column]]))
  }
  lw$esp <- suppressWarnings(as.integer(lw$esp))

  problems <- character(0)
  check <- function(bad, what) {
    if (any(bad)) problems <<- c(problems, paste0(what, " (line(s) ",
                                                   paste(line[bad], collapse = ", "), ")"))
  }
  check(is.na(lw$zone) | is.na(lw$slope) | is.na(lw$intercept),
        "zone, slope and intercept needed on every row")
  check(is.na(lw$esp) | !lw$esp %in% 1:2, "esp must be 1 or 2")
  check(!is.na(lw$step) & !lw$step %in% c("2", "3"), "step must be 2, 3 or blank")
  check(is.na(lw$status) | !lw$status %in% c("in_use", "archived"),
        "status must be in_use or archived")
  check(is.na(lw$origin) | !lw$origin %in% c("legacy_sas", "survey_fit"),
        "origin must be legacy_sas or survey_fit")
  check(lw$origin %in% "survey_fit" & is.na(lw$fit_id), "a survey_fit row needs its fit_id")
  check(lw$origin %in% "legacy_sas" & !is.na(lw$fit_id), "a legacy_sas row has no fit_id")
  if (length(problems) > 0) {
    stop(file, ":\n  ", paste(problems, collapse = "\n  "), call. = FALSE)
  }
  lw$line <- line
  lw
}

#' Read the length-weight relations used in a year by one step
#'
#' Keeps the rows of `params/length_weight.csv` with status in_use, valid in the
#' year, and for this step (or blank step). Each zone and species must then have
#' exactly one relation. The survey_fit rows are checked against the survey
#' export ([check_length_weight()]).
#'
#' @param cfg Configuration from [load_config()] (uses `year`, `root`,
#'   `survey_fits`).
#' @param step SAS step, 2 or 3.
read_length_weight <- function(cfg, step) {
  step <- as.character(step)
  if (!step %in% c("2", "3")) stop("step must be 2 or 3", call. = FALSE)
  file <- file.path(cfg$root, "params", "length_weight.csv")
  lw <- read_length_weight_file(cfg$root)
  lw <- valid_in(lw, cfg$year)
  lw <- lw[lw$status == "in_use" & (is.na(lw$step) | lw$step == step), ]
  if (nrow(lw) == 0) {
    stop("No length-weight relation in use in ", cfg$year, " for step ", step, " in ", file,
         call. = FALSE)
  }
  key <- paste(lw$zone, lw$esp)
  twice <- key %in% key[duplicated(key)]
  if (any(twice)) {
    stop(file, " (", cfg$year, ", step ", step, "): more than one relation in use for ",
         paste(unique(key[twice]), collapse = ", "), " (line(s) ",
         paste(lw$line[twice], collapse = ", "), "); set the others to archived", call. = FALSE)
  }
  check_length_weight(cfg, lw)
  rownames(lw) <- NULL
  lw
}

#' Folder of the survey fit exports
#'
#' `PEQ_SURVEY_FITS` (e.g. in `.Renviron`) overrides `survey_fits` in
#' `config.yml`. NA when neither is set.
#'
#' @param cfg Configuration from [load_config()].
survey_fits_dir <- function(cfg) {
  env <- Sys.getenv("PEQ_SURVEY_FITS")
  path <- if (nzchar(env)) env else cfg$survey_fits
  if (is.null(path) || is.na(path) || !nzchar(path)) return(NA_character_)
  path.expand(path)
}

#' Read the survey fit exports
#'
#' All `lw_fits_*.csv` files of the folder and its subfolders (e.g. one per
#' survey year and zone under `Output_R/<region>/<zone>/<year>/`, written by
#' `write_lw_fits()` in `survey_export/write_lw_fits.R`). A `fit_id` given twice
#' (e.g. a stale copy in another subfolder) stops the run.
#'
#' @param dir Folder (from [survey_fits_dir()]).
read_survey_fits <- function(dir) {
  if (is.na(dir) || !dir.exists(dir)) {
    stop("Survey fit folder not found: ", dir, ".\n",
         "Set PEQ_SURVEY_FITS in .Renviron (or survey_fits in config.yml) to the folder ",
         "that holds the lw_fits_*.csv files (subfolders are searched).", call. = FALSE)
  }
  rel <- list.files(dir, pattern = "^lw_fits_.*\\.csv$", ignore.case = TRUE, recursive = TRUE)
  if (length(rel) == 0) stop("No lw_fits_*.csv file in ", dir, " or its subfolders", call. = FALSE)
  fits <- do.call(rbind, lapply(rel, function(r) {
    f <- file.path(dir, r)
    x <- utils::read.csv(f, colClasses = "character", na.strings = "", encoding = "UTF-8",
                         strip.white = TRUE)
    missing <- setdiff(lw_fit_columns, names(x))
    if (length(missing) > 0) {
      stop(f, ": missing column(s) ", paste(missing, collapse = ", "), call. = FALSE)
    }
    data.frame(x[lw_fit_columns], fit_file = r)
  }))
  fits$esp <- suppressWarnings(as.integer(fits$esp))
  fits$slope <- suppressWarnings(as.numeric(fits$slope))
  fits$intercept <- suppressWarnings(as.numeric(fits$intercept))
  twice <- fits$fit_id %in% fits$fit_id[duplicated(fits$fit_id)]
  if (any(twice)) {
    stop("fit_id given more than once in ", dir, ": ",
         paste(unique(paste0(fits$fit_id[twice], " (", fits$fit_file[twice], ")")),
               collapse = ", "), call. = FALSE)
  }
  fits
}

#' Check the survey_fit rows against the survey export
#'
#' Each survey_fit row must name a `fit_id` of the export, of the same species,
#' with the same slope and intercept (within `lw_tolerance`). Otherwise the run
#' stops: a refit changed the values (review, then [update_length_weight()]) or
#' the `fit_id` is wrong. Legacy rows are not checked.
#'
#' @param cfg Configuration from [load_config()].
#' @param lw Rows to check (default: every row of the file).
check_length_weight <- function(cfg, lw = read_length_weight_file(cfg$root)) {
  lw <- lw[lw$origin == "survey_fit", ]
  if (nrow(lw) == 0) return(invisible(TRUE))
  fits <- read_survey_fits(survey_fits_dir(cfg))
  i <- match(lw$fit_id, fits$fit_id)
  where <- paste0("line ", lw$line, " (", lw$fit_id, ")")
  problems <- character(0)
  if (anyNA(i)) {
    problems <- c(problems, paste("fit_id not in the survey export:",
                                  paste(where[is.na(i)], collapse = ", ")))
  }
  ok <- !is.na(i)
  bad_esp <- ok & fits$esp[i] %in% 1:2 & fits$esp[i] != lw$esp
  if (any(bad_esp)) {
    problems <- c(problems, paste("fit of the other species:", paste(where[bad_esp], collapse = ", ")))
  }
  same <- abs(fits$slope[i] - lw$slope) <= lw_tolerance &
    abs(fits$intercept[i] - lw$intercept) <= lw_tolerance
  same[is.na(same)] <- FALSE
  differ <- ok & !bad_esp & !same
  if (any(differ)) {
    ids <- unique(lw$fit_id[differ])
    problems <- c(problems, paste0(
      "values differ from the survey export: ",
      paste0(where[differ], ": ", lw$slope[differ], " / ", lw$intercept[differ], " vs ",
             fits$slope[i[differ]], " / ", fits$intercept[i[differ]], collapse = "; "),
      ".\n  If the refit is right: update_length_weight(cfg, c(",
      paste0('"', ids, '"', collapse = ", "), "), reason = \"...\")"))
  }
  if (length(problems) > 0) {
    stop("params/length_weight.csv:\n  ", paste(problems, collapse = "\n  "), call. = FALSE)
  }
  invisible(TRUE)
}

#' Copy refitted survey values into params/length_weight.csv
#'
#' For each `fit_id`, replaces slope and intercept of every row that refers to it
#' (any status, any year) with the values of the survey export, and records the
#' date, reason and author in `updated`. Legacy rows are never changed. The old
#' values stay in git history: review the change and commit it.
#'
#' @param cfg Configuration from [load_config()].
#' @param fit_ids Fit identifiers to update.
#' @param reason Why the fit changed (e.g. "2022 biometry corrected").
#' @param author Who accepts the change.
update_length_weight <- function(cfg, fit_ids, reason,
                                 author = Sys.getenv("USERNAME", Sys.getenv("USER"))) {
  if (missing(reason) || !nzchar(trimws(reason))) {
    stop("Give the reason of the change, e.g. reason = \"2022 survey refitted\"", call. = FALSE)
  }
  file <- file.path(cfg$root, "params", "length_weight.csv")
  lw <- read_length_weight_file(cfg$root)
  fits <- read_survey_fits(survey_fits_dir(cfg))
  unknown <- setdiff(fit_ids, lw$fit_id[lw$origin == "survey_fit"])
  if (length(unknown) > 0) {
    stop("No survey_fit row with fit_id ", paste(unknown, collapse = ", "), " in ", file,
         call. = FALSE)
  }
  absent <- setdiff(fit_ids, fits$fit_id)
  if (length(absent) > 0) {
    stop("fit_id not in the survey export: ", paste(absent, collapse = ", "), call. = FALSE)
  }

  raw <- utils::read.csv(file, colClasses = "character", na.strings = "", encoding = "UTF-8",
                         strip.white = TRUE)
  rows <- which(lw$origin == "survey_fit" & lw$fit_id %in% fit_ids)
  i <- match(lw$fit_id[rows], fits$fit_id)
  for (k in seq_along(rows)) {
    r <- rows[k]
    new_slope <- format_coefficient(fits$slope[i[k]])
    new_intercept <- format_coefficient(fits$intercept[i[k]])
    message("line ", lw$line[r], " (", lw$fit_id[r], "): ", raw$slope[r], " / ", raw$intercept[r],
            " -> ", new_slope, " / ", new_intercept)
    raw$slope[r] <- new_slope
    raw$intercept[r] <- new_intercept
    raw$updated[r] <- paste0(format(Sys.Date()), ": ", reason, " (", author, ")")
  }
  write_csv_plain(raw, file)
  message(length(rows), " row(s) updated in params/length_weight.csv; review and commit it")
  invisible(raw)
}

#' Coefficient as text, 8 significant digits
#'
#' @param x Number.
format_coefficient <- function(x) formatC(x, digits = 8, format = "g")

#' Write a CSV quoting only the fields that need it (UTF-8, LF)
#'
#' Keeps the hand-edited files readable and their git diffs small.
#'
#' @param x Data frame of character columns (NA written as blank).
#' @param file Path.
write_csv_plain <- function(x, file) {
  quote <- function(v) {
    v[is.na(v)] <- ""
    need <- grepl("[\",\n]", v)
    v[need] <- paste0("\"", gsub("\"", "\"\"", v[need]), "\"")
    v
  }
  body <- do.call(paste, c(lapply(x, quote), sep = ","))
  lines <- enc2utf8(c(paste(names(x), collapse = ","), body))
  con <- file(file, open = "wb")
  on.exit(close(con))
  writeLines(lines, con, useBytes = TRUE)
}
