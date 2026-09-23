#' Load the run configuration for one year
#'
#' Reads `config.yml` and `years/<year>/sources.yml` (when present) and returns
#' a single list with resolved paths.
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
  cfg$root <- normalizePath(root)
  cfg$input_root <- normalizePath(path.expand(cfg$input_root), mustWork = TRUE)
  cfg$year_dir <- file.path(cfg$root, "years", year)
  cfg$out_dir <- file.path(cfg$root, cfg$output_dir, year)

  sources_file <- file.path(cfg$year_dir, "sources.yml")
  cfg$sources <- if (file.exists(sources_file)) yaml::read_yaml(sources_file) else NULL

  cfg
}
