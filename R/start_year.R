# Start a new year: years/<year>/ with sources.yml and the empty CSVs to fill,
# and a first check of the layouts on the raw files. Run once per year, by
# hand, from the console; the choices (corrections, pooling, validity of the
# layouts and rules) stay with a person.

# Raw file name prefix of each input (followed by the 2-digit year and .dat).
raw_file_prefixes <- c(taille = "petflq", poids = "petfpq")

# Note written in sources.yml for each input.
raw_file_notes <- c(
  taille = "At-sea sampling, individual shell length (taille); header + detail records",
  poids = "Port sampling, individual muscle weight (poids); header + detail records"
)

# Extensions of the legacy programs and outputs listed for the parity test.
legacy_extensions <- c("sas", "htm", "lst", "out", "dbf")

#' Start a new year
#'
#' Creates `years/<year>/` with:
#' - `sources.yml`: the raw files of the year in `Echantillonnage/data/raw`
#'   (`petflq<yy>.dat`, `petfpq<yy>.dat`, letter case ignored) with their
#'   checksums. Files with other names for the year (e.g. `Petflq01_IDM.DAT`,
#'   `PETFLQQ90.DAT`) are listed, not used: give `files` to choose one. A year
#'   without port file has only `taille`;
#' - `corrections.csv`, `exclusions.csv`, `pooling.csv`, `landings.csv` with
#'   their header line only, to fill.
#'
#' Then checks each raw file with [check_layout()], using the layouts valid in
#' the year or, if there are none yet, those of the closest year that has some.
#' The problems and the field summaries are written to
#' `outputs/<year>/check_layout_<dataset>_problems.csv` and `_summary.csv`.
#' Ends with the list of what is left to do by hand.
#'
#' Stops if `years/<year>/` already exists: nothing is overwritten.
#'
#' @param year Year to start.
#' @param files Optional file names in `Echantillonnage/data/raw` to use
#'   instead of the standard names, e.g. `c(taille = "Petflq01_IDM.DAT")`.
#' @param root Project root.
start_year <- function(year, files = NULL, root = ".") {
  cfg <- load_config(year, root)
  if (dir.exists(cfg$year_dir)) {
    stop(cfg$year_dir, " already exists: nothing written. To start the year again, delete ",
         "the folder first (its files are in git if they were committed).", call. = FALSE)
  }

  found <- find_raw_inputs(cfg, files)
  inputs <- list()
  for (dataset in names(found)) {
    path <- file.path(cfg$input_root, raw_data_dir, found[[dataset]])
    inputs[[dataset]] <- source_entry(paste0(raw_data_dir, "/", found[[dataset]]),
                                      file_fingerprint(path), raw_file_notes[[dataset]])
  }

  dir.create(cfg$year_dir, recursive = TRUE)
  write_sources(list(inputs = inputs), file.path(cfg$year_dir, "sources.yml"))
  write_header_only(correction_columns, file.path(cfg$year_dir, "corrections.csv"))
  write_header_only(exclusion_columns, file.path(cfg$year_dir, "exclusions.csv"))
  write_header_only(pooling_columns, file.path(cfg$year_dir, "pooling.csv"))
  write_header_only(landings_columns, file.path(cfg$year_dir, "landings.csv"))
  message("created: years/", year, "/ (sources.yml, corrections.csv, exclusions.csv, pooling.csv, ",
          "landings.csv)")

  checks <- list()
  layout_years <- integer(0)
  for (dataset in names(inputs)) {
    layout_year <- nearest_layout_year(dataset, year, cfg$root)
    if (layout_year != year) {
      message("No ", dataset, " layouts valid in ", year, " yet: checked with those of ",
              layout_year)
    }
    checks[[dataset]] <- check_layout(file.path(cfg$input_root, inputs[[dataset]]$path),
                                      dataset, year, cfg$root, cfg$input_encoding,
                                      layout_year = layout_year)
    write_output(checks[[dataset]]$problems, cfg, paste0("check_layout_", dataset,
                                                         "_problems.csv"))
    write_output(checks[[dataset]]$summary, cfg, paste0("check_layout_", dataset,
                                                        "_summary.csv"))
    layout_years[dataset] <- layout_year
  }

  message(start_year_todo(cfg, checks, layout_years))
  invisible(list(sources = inputs, layout_checks = checks))
}

#' Find the raw files of a year in the raw data folder
#'
#' Returns a named list (`taille`, `poids`) of file names in
#' `Echantillonnage/data/raw`. Stops if the at-sea file is not found; a missing
#' port file is only a message.
#'
#' @param cfg Configuration from [load_config()].
#' @param files Optional file names chosen by hand, by dataset.
find_raw_inputs <- function(cfg, files = NULL) {
  dir <- file.path(cfg$input_root, raw_data_dir)
  if (!dir.exists(dir)) {
    stop("Raw data folder not found: ", dir, call. = FALSE)
  }
  unknown <- setdiff(names(files), names(raw_file_prefixes))
  if (length(unknown) > 0 || (length(files) > 0 && is.null(names(files)))) {
    stop("files: give names ", paste(names(raw_file_prefixes), collapse = " or "),
         ", e.g. files = c(taille = \"Petflq01_IDM.DAT\")", call. = FALSE)
  }

  files <- as.list(files)
  all <- list.files(dir)
  yy <- sprintf("%02d", cfg$year %% 100)
  out <- list()
  for (dataset in names(raw_file_prefixes)) {
    prefix <- raw_file_prefixes[[dataset]]
    wanted <- if (is.null(files[[dataset]])) paste0(prefix, yy, ".dat") else files[[dataset]]
    hit <- all[tolower(all) == tolower(wanted)]
    if (length(hit) > 1) {
      stop("Several files named ", wanted, " (letter case aside) in ", dir, ": ",
           paste(hit, collapse = ", "), call. = FALSE)
    }

    others <- all[grepl(paste0("^", prefix, "[a-z_]*", yy, "([^0-9].*)?\\.dat$"), tolower(all))]
    others <- setdiff(others, hit)
    if (length(others) > 0 && is.null(files[[dataset]])) {
      message(dataset, ": other file(s) for ", cfg$year, " not used: ",
              paste(others, collapse = ", "), ". To use one instead, give files = c(",
              dataset, " = \"<name>\").")
    }

    if (length(hit) == 1) {
      out[[dataset]] <- hit
    } else if (!is.null(files[[dataset]]) || dataset == "taille") {
      stop(wanted, " not found in ", dir,
           if (length(others) > 0) paste0(" (found: ", paste(others, collapse = ", "), ")"),
           call. = FALSE)
    } else {
      message(dataset, ": no ", wanted, " in ", dir, ", the year has no port file")
    }
  }
  out
}

#' Closest year that has layouts of a dataset
#'
#' `year` itself if its header and detail layouts exist, else the closest year
#' that has both (the later one on a tie). Stops if there is none.
#'
#' @param dataset Layout name ("taille" or "poids").
#' @param year Year.
#' @param root Project root.
nearest_layout_year <- function(dataset, year, root = ".") {
  layouts <- lapply(c("header", "detail"), function(record) {
    utils::read.csv(file.path(root, "layouts", paste0(dataset, "_", record, ".csv")))
  })
  bounds <- unlist(lapply(layouts, function(x) c(x$valid_from, x$valid_to)))
  # Validity is a set of year ranges: the closest valid year is the year or a bound.
  candidates <- unique(c(year, bounds[!is.na(bounds)]))
  valid <- vapply(candidates, function(y) {
    all(vapply(layouts, function(x) nrow(valid_in(x, y)) > 0, logical(1)))
  }, logical(1))
  if (!any(valid)) {
    stop("No ", dataset, " layouts in ", file.path(root, "layouts"), call. = FALSE)
  }
  candidates <- candidates[valid]
  distance <- abs(candidates - year)
  candidates <- candidates[distance == min(distance)]
  as.integer(max(candidates))
}

#' Write a CSV file with its header line only
#'
#' @param columns Column names.
#' @param file Path.
write_header_only <- function(columns, file) {
  writeLines(paste(columns, collapse = ","), file)
}

#' What is left to do after start_year() (message text)
#'
#' @param cfg Configuration from [load_config()].
#' @param checks Results of [check_layout()] by dataset.
#' @param layout_years Year of the layouts used, by dataset.
start_year_todo <- function(cfg, checks, layout_years) {
  year <- cfg$year
  counts <- paste0("     - ", names(checks), ": ",
                   vapply(checks, function(x) nrow(x$problems), 0L),
                   " problem(s) with the layouts of ", layout_years, "\n", collapse = "")
  legacy_dir <- file.path("Echantillonnage", year)
  legacy <- list.files(file.path(cfg$input_root, legacy_dir))
  legacy <- legacy[tolower(tools::file_ext(legacy)) %in% legacy_extensions]
  legacy <- if (length(legacy) > 0) paste(legacy, collapse = ", ") else "none"

  paste0(
    "\nStill to do for ", year, ", by hand:\n",
    "  1. Layouts: review outputs/", year, "/check_layout_*.csv.\n", counts,
    "     If the layouts fit, extend their valid_from/valid_to in layouts/*.csv; if not,\n",
    "     add rows valid in ", year, " and run check_layout() again.\n",
    "  2. Rules and relations in params/ (zones, gisements, length_weight.csv, ...): extend\n",
    "     their validity or add rows, from the ", year, " SAS programs. The run stops on a\n",
    "     record no rule matches.\n",
    "  3. years/", year, "/corrections.csv and pooling.csv: from the ", year, " SAS programs;\n",
    "     exclusions.csv: detail lines to leave out (e.g. they belong to another tow).\n",
    "  4. years/", year, "/landings.csv: import_landings(cfg) when ZIFF has the year, else typed\n",
    "     by hand with their source.\n",
    "  5. Parity test: register the legacy outputs it uses in sources.yml (legacy_outputs).\n",
    paste(strwrap(paste0("SAS programs and outputs in ", legacy_dir, ": ", legacy, "."),
                  width = 90, indent = 5, exdent = 5), collapse = "\n"), "\n",
    "  6. Set year <- ", year, " in main.R and run it.\n",
    "Then commit years/", year, "/."
  )
}
