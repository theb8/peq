#' Load the run configuration for one year
#'
#' Reads `config.yml` and `years/<year>/sources.yml` (when present) and returns
#' a single list with resolved paths. `started` (the time of the call) is the
#' start of the run for [write_manifest()].
#'
#' @param year Integer year of the run.
#' @param root Project root (directory containing `config.yml`).
load_config <- function(year, root = ".") {
  year <- suppressWarnings(as.integer(year))
  if (is.na(year) || year < 1985 || year > 2100) {
    stop("Invalid year: ", year, call. = FALSE)
  }

  cfg <- yaml::read_yaml(file.path(root, "config.yml"))
  cfg$year <- year
  cfg$started <- Sys.time()
  cfg$root <- normalizePath(root)
  cfg$input_root <- resolve_input_root(cfg$input_root)
  cfg$year_dir <- file.path(cfg$root, "years", year)
  cfg$out_dir <- file.path(cfg$root, cfg$output_dir, year)

  sources_file <- file.path(cfg$year_dir, "sources.yml")
  cfg$sources <- if (file.exists(sources_file)) yaml::read_yaml(sources_file) else NULL

  cfg
}

#' Resolve the legacy archive folder
#'
#' The `PEQ_INPUT_ROOT` environment variable (e.g. set in `.Renviron`) overrides
#' `input_root` from `config.yml`, so each machine can point at its own copy.
#'
#' @param default `input_root` from `config.yml`.
resolve_input_root <- function(default) {
  env <- Sys.getenv("PEQ_INPUT_ROOT")
  path <- path.expand(if (nzchar(env)) env else default)
  if (!dir.exists(path)) {
    source <- if (nzchar(env)) "PEQ_INPUT_ROOT" else "input_root in config.yml"
    stop("Input root not found: ", path, " (from ", source, ").\n",
         "Set PEQ_INPUT_ROOT in .Renviron to the folder that contains Echantillonnage/.",
         call. = FALSE)
  }
  normalizePath(path)
}
