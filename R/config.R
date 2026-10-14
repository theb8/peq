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

#' Check every file listed in sources.yml against its recorded sha256
#'
#' Stops with the list of problems if any file is missing or has changed.
#' Returns (invisibly) one row per file: group, name, path, sha256.
#'
#' @param cfg Configuration from [load_config()].
check_sources <- function(cfg) {
  if (is.null(cfg$sources)) {
    stop("No sources.yml for year ", cfg$year, " in ", cfg$year_dir, call. = FALSE)
  }

  rows <- list()
  for (group in names(cfg$sources)) {
    for (name in names(cfg$sources[[group]])) {
      entry <- cfg$sources[[group]][[name]]
      rows[[length(rows) + 1]] <- data.frame(
        group = group, name = name, path = entry$path, sha256 = entry$sha256
      )
    }
  }
  files <- do.call(rbind, rows)

  full <- file.path(cfg$input_root, files$path)
  found <- file.exists(full)
  actual <- rep(NA_character_, nrow(files))
  actual[found] <- unname(tools::sha256sum(full[found]))

  problems <- c(
    sprintf("missing: %s", files$path[!found]),
    sprintf("sha256 mismatch: %s", files$path[found & actual != files$sha256])
  )
  if (length(problems) > 0) {
    stop("Source check failed for year ", cfg$year, ":\n  ",
         paste(problems, collapse = "\n  "), call. = FALSE)
  }

  invisible(files)
}

#' Full path of one source file from sources.yml
#'
#' @param cfg Configuration from [load_config()].
#' @param name Entry name (e.g. "taille").
#' @param group Group in sources.yml.
source_path <- function(cfg, name, group = "inputs") {
  entry <- cfg$sources[[group]][[name]]
  if (is.null(entry)) {
    stop("No '", name, "' in ", group, " of sources.yml for year ", cfg$year, call. = FALSE)
  }
  file.path(cfg$input_root, entry$path)
}
