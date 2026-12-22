# Length-weight relations: muscle weight (g) = exp(slope x log(length in mm) + intercept).
#
# params/length_weight.csv keeps every relation ever used, one row each:
# - origin = legacy_sas: copied from the SAS programs (values not explained);
# - origin = survey_fit: a fit exported by the research survey scripts
#   (lw_fits_*.csv, written by the survey routine), named by fit_id.
# Only status = in_use rows are used; archived rows are kept as a record.
# step = 2 or 3 (SAS step that uses the relation), blank = both.
#
# Which relation a year uses (decision 2026-12-21), for each zone and species:
# 1. the survey fit of the zone (s_zone "global") of the same year;
# 2. else the fit of the closest year within max_gap years (config.yml), the
#    mean of the two fits when two years are equally close;
# 3. else the SAS value (legacy_sas row valid in the year).
# select_length_weight() applies this and writes the chosen fits as survey_fit
# rows valid in that year only (one relation for both steps, fit_id "a + b" for
# a mean); they take precedence over the legacy rows. A commercial zone may
# take the fits of another survey zone (params/lw_zone_rules.csv, e.g. 20F ->
# 20A). Fits must be plausible (config.yml, check_fit_plausibility()).

# Columns of params/length_weight.csv.
lw_columns <- c("valid_from", "valid_to", "zone", "esp", "step", "s_zone", "slope", "intercept",
                "status", "origin", "fit_id", "source", "updated")
# Columns needed in the survey export files.
lw_fit_columns <- c("fit_id", "annee", "zone", "s_zone", "esp", "slope", "intercept", "n", "r2")
# Separator of the fit_ids of a mean of two fits.
lw_fit_separator <- " + "
# Sub-zone of the fits used: the whole zone.
lw_fit_s_zone <- "global"
# Settings expected in config.yml, constants: length_weight:.
lw_settings_names <- c("max_gap", "min_r2", "min_n", "slope_min", "slope_max")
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
  check(lw$origin %in% "survey_fit" & !is.na(lw$step),
        "a survey_fit row serves both steps: step must be blank")
  if (length(problems) > 0) {
    stop(file, ":\n  ", paste(problems, collapse = "\n  "), call. = FALSE)
  }
  lw$line <- line
  lw
}

#' Read the length-weight relations used in a year by one step
#'
#' Keeps the rows of `params/length_weight.csv` with status in_use and valid in
#' the year. A survey_fit row (written by [select_length_weight()], both steps)
#' takes precedence over the legacy_sas rows of its zone and species; the
#' legacy rows are those of this step (or blank step). Each zone and species
#' must have at most one survey_fit row and one legacy row. The survey_fit rows
#' are checked against the survey export ([check_length_weight()]).
#'
#' `cfg$use_survey_fits = FALSE` ignores the survey_fit rows (SAS relations
#' only), for the parity tests with SAS.
#'
#' @param cfg Configuration from [load_config()] (uses `year`, `root`,
#'   `survey_fits`, `constants$length_weight`).
#' @param step SAS step, 2 or 3.
read_length_weight <- function(cfg, step) {
  step <- as.character(step)
  if (!step %in% c("2", "3")) stop("step must be 2 or 3", call. = FALSE)
  file <- file.path(cfg$root, "params", "length_weight.csv")
  lw <- read_length_weight_file(cfg$root)
  lw <- valid_in(lw, cfg$year)
  lw <- lw[lw$status == "in_use", ]
  survey <- lw[lw$origin == "survey_fit", ]
  if (isFALSE(cfg$use_survey_fits)) survey <- survey[0, ]
  legacy <- lw[lw$origin == "legacy_sas" & (is.na(lw$step) | lw$step == step), ]
  for (rows in list(survey, legacy)) {
    key <- paste(rows$zone, rows$esp)
    twice <- key %in% key[duplicated(key)]
    if (any(twice)) {
      stop(file, " (", cfg$year, ", step ", step, "): more than one ", rows$origin[1],
           " relation in use for ", paste(unique(key[twice]), collapse = ", "), " (line(s) ",
           paste(rows$line[twice], collapse = ", "), "); set the others to archived",
           call. = FALSE)
    }
  }
  legacy <- legacy[!paste(legacy$zone, legacy$esp) %in% paste(survey$zone, survey$esp), ]
  lw <- rbind(survey, legacy)
  if (nrow(lw) == 0) {
    stop("No length-weight relation in use in ", cfg$year, " for step ", step, " in ", file,
         call. = FALSE)
  }
  check_length_weight(cfg, survey)
  lw <- lw[order(lw$line), ]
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
#' the survey routine). A `fit_id` given twice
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
  for (column in c("slope", "intercept", "n", "r2", "annee")) {
    fits[[column]] <- suppressWarnings(as.numeric(fits[[column]]))
  }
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
#' Each fit named in a survey_fit row (one `fit_id`, or two joined by " + " for
#' a mean) must be in the export, of the same species and plausible
#' ([check_fit_plausibility()]); the row's slope and intercept must be those of
#' the fit (the mean of the two) within `lw_tolerance`. Otherwise the run stops:
#' a refit changed the values (review, then [update_length_weight()] or
#' [select_length_weight()]) or the `fit_id` is wrong. Legacy rows are not
#' checked.
#'
#' @param cfg Configuration from [load_config()].
#' @param lw Rows to check (default: every row of the file).
check_length_weight <- function(cfg, lw = read_length_weight_file(cfg$root)) {
  lw <- lw[lw$origin == "survey_fit", ]
  if (nrow(lw) == 0) return(invisible(TRUE))
  fits <- read_survey_fits(survey_fits_dir(cfg))
  problems <- character(0)
  differ <- character(0)
  differ_ids <- character(0)
  for (k in seq_len(nrow(lw))) {
    row <- lw[k, ]
    where <- paste0("line ", row$line, " (", row$fit_id, ")")
    ids <- split_fit_ids(row$fit_id)
    f <- fits[match(ids, fits$fit_id), ]
    if (anyNA(f$fit_id)) {
      problems <- c(problems, paste0("fit_id not in the survey export: ", where))
      next
    }
    if (any(f$esp != row$esp)) {
      problems <- c(problems, paste0("fit of the other species: ", where))
      next
    }
    problems <- c(problems, check_fit_plausibility(f, cfg))
    slope <- mean(f$slope)
    intercept <- mean(f$intercept)
    if (!isTRUE(abs(slope - row$slope) <= lw_tolerance &&
                abs(intercept - row$intercept) <= lw_tolerance)) {
      differ <- c(differ, paste0(where, ": ", row$slope, " / ", row$intercept, " vs ",
                                 format_coefficient(slope), " / ", format_coefficient(intercept)))
      differ_ids <- c(differ_ids, ids)
    }
  }
  if (length(differ) > 0) {
    problems <- c(problems, paste0(
      "values differ from the survey export: ", paste(differ, collapse = "; "),
      ".\n  If the refit is right: update_length_weight(cfg, c(",
      paste0('"', unique(differ_ids), '"', collapse = ", "), "), reason = \"...\")"))
  }
  if (length(problems) > 0) {
    stop("params/length_weight.csv:\n  ", paste(unique(problems), collapse = "\n  "),
         call. = FALSE)
  }
  invisible(TRUE)
}

#' Fit identifiers of a survey_fit row (two for a mean)
#'
#' @param fit_id `fit_id` cell.
split_fit_ids <- function(fit_id) trimws(strsplit(fit_id, "+", fixed = TRUE)[[1]])

#' Settings of the length-weight fits (config.yml)
#'
#' `constants: length_weight:` in `config.yml`: `max_gap` (years), `min_r2`,
#' `min_n`, `slope_min`, `slope_max`. Stops if one is missing.
#'
#' @param cfg Configuration from [load_config()].
lw_settings <- function(cfg) {
  s <- cfg$constants$length_weight
  missing <- setdiff(lw_settings_names, names(s))
  if (length(missing) > 0) {
    stop("config.yml: constants: length_weight: missing ", paste(missing, collapse = ", "),
         call. = FALSE)
  }
  s
}

#' Problems of implausible survey fits
#'
#' A fit is plausible if its r2 is at least `min_r2`, its number of
#' individuals at least `min_n` and its slope within `slope_min`-`slope_max`
#' (`config.yml`, [lw_settings()]). Returns one message per implausible fit
#' (empty if all are plausible), with the file it comes from.
#'
#' @param fits Rows of the survey export ([read_survey_fits()]).
#' @param cfg Configuration from [load_config()].
check_fit_plausibility <- function(fits, cfg) {
  s <- lw_settings(cfg)
  out <- character(0)
  for (k in seq_len(nrow(fits))) {
    f <- fits[k, ]
    why <- c(
      if (is.na(f$r2) || f$r2 < s$min_r2) paste0("r2 ", signif(f$r2, 3), " < ", s$min_r2),
      if (is.na(f$n) || f$n < s$min_n) paste0("n ", f$n, " < ", s$min_n),
      if (is.na(f$slope) || f$slope < s$slope_min || f$slope > s$slope_max) {
        paste0("slope ", signif(f$slope, 4), " outside ", s$slope_min, "-", s$slope_max)
      }
    )
    if (length(why) > 0) {
      out <- c(out, paste0("implausible survey fit ", f$fit_id, " (", f$fit_file, "): ",
                           paste(why, collapse = ", "),
                           "; fix it in the survey program (thresholds: config.yml)"))
    }
  }
  out
}

#' Choose the survey fit of each zone and species of a year
#'
#' For each zone and species that may need a relation in the year (those with
#' a relation in use, the zones named in `params/lw_zone_rules.csv`, and the
#' zones with a fit within `max_gap` years), takes the fits of its survey zone
#' (`params/lw_zone_rules.csv`), sub-zone "global", same species: the same
#' year, else the closest year within `max_gap`, the mean of the two years when
#' two are equally close. Returns one row per zone and species with a fit:
#' `zone`, `esp`, `survey_zone`, `fit_id`, `slope`, `intercept`, `gap`,
#' `years`; and the fits used (attribute `fits`).
#'
#' @param cfg Configuration from [load_config()].
#' @param lw Whole length-weight file ([read_length_weight_file()]).
#' @param fits Survey export ([read_survey_fits()]).
choose_fits <- function(cfg, lw, fits) {
  s <- lw_settings(cfg)
  rules <- read_rules("lw_zone", cfg$year, cfg$root)
  fits$annee <- suppressWarnings(as.integer(fits$annee))
  global <- fits[fits$s_zone %in% lw_fit_s_zone & !is.na(fits$annee), ]

  in_use <- valid_in(lw[lw$status == "in_use", ], cfg$year)
  rule_zones <- unlist(strsplit(rules$zone[!is.na(rules$zone)], " ", fixed = TRUE))
  near <- global[abs(global$annee - cfg$year) <= s$max_gap, ]
  keys <- unique(rbind(in_use[c("zone", "esp")],
                       data.frame(zone = rep(rule_zones, each = 2), esp = rep(1:2, length(rule_zones))),
                       near[c("zone", "esp")]))
  keys <- keys[order(keys$zone, keys$esp), ]
  keys$survey_zone <- apply_rules(keys, rules, "lw_zone")$value

  out <- list()
  used <- global[0, ]
  for (k in seq_len(nrow(keys))) {
    cand <- global[global$zone == keys$survey_zone[k] & global$esp == keys$esp[k], ]
    cand$gap <- abs(cand$annee - cfg$year)
    cand <- cand[cand$gap <= s$max_gap, ]
    if (nrow(cand) == 0) next
    cand <- cand[cand$gap == min(cand$gap), ]
    cand <- cand[order(cand$annee), ]
    used <- rbind(used, cand[names(used)])
    out[[length(out) + 1]] <- data.frame(
      zone = keys$zone[k], esp = keys$esp[k], survey_zone = keys$survey_zone[k],
      fit_id = paste(cand$fit_id, collapse = lw_fit_separator),
      slope = mean(cand$slope), intercept = mean(cand$intercept), gap = cand$gap[1],
      years = paste(cand$annee, collapse = ", "))
  }
  chosen <- if (length(out) > 0) do.call(rbind, out) else
    data.frame(zone = character(0), esp = integer(0), survey_zone = character(0),
               fit_id = character(0), slope = numeric(0), intercept = numeric(0),
               gap = numeric(0), years = character(0))
  attr(chosen, "keys") <- keys
  attr(chosen, "fits") <- unique(used)
  chosen
}

#' Choose the survey fits of the year and write them in params/length_weight.csv
#'
#' Applies the selection rule ([choose_fits()]): for each zone and species, the
#' survey fit of the same year, else of the closest year within `max_gap`
#' (mean of two equally close years), else nothing (the SAS value of the year
#' stays in use). Stops if a chosen fit is implausible
#' ([check_fit_plausibility()]).
#'
#' The chosen fits replace the survey_fit rows of that year (rows valid in that
#' year only); other rows are not changed. Prints what each zone and species
#' uses; review the change and commit the file. Nothing is written if the
#' choice did not change.
#'
#' @param cfg Configuration from [load_config()].
#' @param author Who runs the selection.
select_length_weight <- function(cfg, author = Sys.getenv("USERNAME", Sys.getenv("USER"))) {
  file <- file.path(cfg$root, "params", "length_weight.csv")
  year <- cfg$year
  lw <- read_length_weight_file(cfg$root)
  chosen <- choose_fits(cfg, lw, read_survey_fits(survey_fits_dir(cfg)))
  problems <- check_fit_plausibility(attr(chosen, "fits"), cfg)
  if (length(problems) > 0) {
    stop("Nothing written:\n  ", paste(problems, collapse = "\n  "), call. = FALSE)
  }

  survey <- lw$origin == "survey_fit" & lw$status == "in_use"
  own <- survey & lw$valid_from %in% year & lw$valid_to %in% year
  other <- survey & !own & (is.na(lw$valid_from) | lw$valid_from <= year) &
    (is.na(lw$valid_to) | lw$valid_to >= year)
  if (any(other)) {
    stop(file, ": survey_fit row(s) in use in ", year, " over several years (line(s) ",
         paste(lw$line[other], collapse = ", "), "): select_length_weight() writes one row ",
         "per year; set them to archived or limit them to other years.", call. = FALSE)
  }

  message(describe_lw_choice(cfg, lw, chosen))
  old <- lw[own, ]
  same <- nrow(old) == nrow(chosen) &&
    setequal(paste(old$zone, old$esp, old$fit_id), paste(chosen$zone, chosen$esp, chosen$fit_id)) &&
    all(abs(old$slope[match(paste(chosen$zone, chosen$esp), paste(old$zone, old$esp))] -
              chosen$slope) <= lw_tolerance)
  if (same) {
    message("params/length_weight.csv: the survey fits of ", year, " did not change")
    return(invisible(chosen))
  }

  raw <- utils::read.csv(file, colClasses = "character", na.strings = "", encoding = "UTF-8",
                         strip.white = TRUE)
  raw <- raw[!own, ]
  kind <- ifelse(chosen$gap == 0, "same year",
                 ifelse(grepl(",", chosen$years, fixed = TRUE),
                        paste0("mean of ", chosen$years, ", ", chosen$gap, " year(s) away"),
                        paste0("closest year, ", chosen$gap, " year(s) away")))
  new <- data.frame(
    valid_from = as.character(year), valid_to = as.character(year), zone = chosen$zone,
    esp = as.character(chosen$esp), step = NA_character_, s_zone = lw_fit_s_zone,
    slope = format_coefficient(chosen$slope), intercept = format_coefficient(chosen$intercept),
    status = "in_use", origin = "survey_fit", fit_id = chosen$fit_id,
    source = paste0("select_length_weight(): survey fit of ", chosen$survey_zone, " ",
                    chosen$years, " (", kind, ")"),
    updated = paste0(format(Sys.Date()), " (", author, ")"))
  write_csv_plain(rbind(raw, new[names(raw)]), file)
  message("params/length_weight.csv: ", nrow(old), " survey row(s) of ", year, " replaced by ",
          nrow(new), "; review and commit it")
  invisible(chosen)
}

#' What each zone and species uses in a year (message text)
#'
#' @param cfg Configuration from [load_config()].
#' @param lw Whole length-weight file.
#' @param chosen Result of [choose_fits()].
describe_lw_choice <- function(cfg, lw, chosen) {
  keys <- attr(chosen, "keys")
  legacy <- valid_in(lw[lw$status == "in_use" & lw$origin == "legacy_sas", ], cfg$year)
  lines <- vapply(seq_len(nrow(keys)), function(k) {
    z <- keys$zone[k]
    e <- keys$esp[k]
    i <- which(chosen$zone == z & chosen$esp == e)
    what <- if (length(i) == 1) {
      paste0("survey fit ", chosen$fit_id[i],
             if (chosen$gap[i] > 0) paste0(" (", chosen$gap[i], " year(s) away)") else "")
    } else {
      l <- legacy$line[legacy$zone == z & legacy$esp == e]
      if (length(l) > 0) paste0("SAS value (line(s) ", paste(l, collapse = ", "), ")") else
        "no relation"
    }
    paste0("  ", z, " esp ", e, ": ", what)
  }, character(1))
  paste0("Length-weight relations of ", cfg$year, " (fits within ",
         lw_settings(cfg)$max_gap, " years):\n", paste(lines, collapse = "\n"))
}

#' Warn if the survey fits of the year are not those the rule would choose now
#'
#' Compares the survey_fit rows in use in the year with [choose_fits()] on the
#' current export (e.g. a fit of the same year was exported after the
#' selection). A difference is a warning: run [select_length_weight()] to
#' accept it. Without a survey fit folder, nothing is checked (message).
#'
#' @param cfg Configuration from [load_config()].
check_lw_selection <- function(cfg) {
  dir <- survey_fits_dir(cfg)
  if (is.na(dir)) {
    message("length-weight: no survey fit folder (PEQ_SURVEY_FITS), selection not checked")
    return(invisible(NULL))
  }
  lw <- read_length_weight_file(cfg$root)
  chosen <- choose_fits(cfg, lw, read_survey_fits(dir))
  written <- valid_in(lw[lw$status == "in_use" & lw$origin == "survey_fit", ], cfg$year)
  # recycle0: no name when there is no row (no fit within max_gap, or none selected yet)
  now <- stats::setNames(chosen$fit_id, paste(chosen$zone, "esp", chosen$esp, recycle0 = TRUE))
  was <- stats::setNames(written$fit_id, paste(written$zone, "esp", written$esp, recycle0 = TRUE))
  keys <- union(names(now), names(was))
  show <- function(x) ifelse(is.na(x), "SAS value", x)
  changed <- keys[show(now[keys]) != show(was[keys])]
  if (length(changed) > 0) {
    warning("Length-weight relations of ", cfg$year, ": the survey fits now give another ",
            "choice for ", paste0(changed, " (", show(was[changed]), " -> ", show(now[changed]), ")",
                                  collapse = ", "),
            ". Review, then select_length_weight(cfg) and commit params/length_weight.csv.",
            call. = FALSE)
  } else {
    message("length-weight: survey fits of ", cfg$year, " up to date")
  }
  invisible(chosen)
}

#' Copy refitted survey values into params/length_weight.csv
#'
#' For each `fit_id`, replaces slope and intercept of every row that uses it
#' (any status, any year; a row with the mean of two fits gets the new mean)
#' with the values of the survey export, and records the date, reason and
#' author in `updated`. Legacy rows are never changed. The old values stay in
#' git history: review the change and commit it.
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
  survey <- which(lw$origin == "survey_fit")
  row_ids <- lapply(lw$fit_id[survey], split_fit_ids)
  unknown <- setdiff(fit_ids, unlist(row_ids))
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
  rows <- survey[vapply(row_ids, function(ids) any(ids %in% fit_ids), logical(1))]
  for (r in rows) {
    f <- fits[match(split_fit_ids(lw$fit_id[r]), fits$fit_id), ]
    if (anyNA(f$fit_id)) {
      stop("line ", lw$line[r], " (", lw$fit_id[r], "): fit not in the survey export",
           call. = FALSE)
    }
    new_slope <- format_coefficient(mean(f$slope))
    new_intercept <- format_coefficient(mean(f$intercept))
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
format_coefficient <- function(x) trimws(formatC(x, digits = 8, format = "g"))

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
