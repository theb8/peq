# Run manifest: outputs/<year>/manifest.yml records what produced the outputs
# of a run (raw files, code version, configuration, parameter files), so an
# output file can be traced back months later or compared between machines.

# Project folders whose files define how a year is processed ("<year>" is
# replaced by the year of the run).
manifest_folders <- c("layouts", "params", "years/<year>")

# Packages whose version can change results.
manifest_packages <- c("sf", "lwgeom", "yaml", "lubridate", "foreign")

#' Write the manifest of a run
#'
#' Writes `outputs/<year>/manifest.yml` with:
#' - `run`: year, start (from [load_config()]) and end time, user, machine, R;
#' - `git`: commit and branch of the code, and the files changed since that
#'   commit (if any, the commit alone does not say which code ran);
#' - `config`: data folders, encoding and constants used;
#' - `sources`: each file of `sources.yml` with its status and the sha256 of
#'   the file read;
#' - `project_files`: sha256 of every file of `layouts/`, `params/` and
#'   `years/<year>/` (they define the run even when not committed);
#' - `packages`: `renv.lock` sha256, versions of the packages that matter and
#'   of the geodesic libraries (distances);
#' - `outputs`: every file of `outputs/<year>/` with its sha256, size and
#'   whether this run wrote it. Older files (a table no longer written, a
#'   section not run) give a warning: they did not come from this run.
#'
#' Returns the path invisibly.
#'
#' @param cfg Configuration from [load_config()].
#' @param sources Result of [check_sources()].
write_manifest <- function(cfg, sources) {
  dir.create(cfg$out_dir, recursive = TRUE, showWarnings = FALSE)
  path <- file.path(cfg$out_dir, "manifest.yml")
  started <- if (is.null(cfg$started)) Sys.time() else cfg$started
  outputs <- manifest_outputs(cfg$out_dir, started)

  manifest <- list(
    run = list(
      year = cfg$year,
      started = format_time(started),
      finished = format_time(Sys.time()),
      user = Sys.getenv("USERNAME", Sys.getenv("USER")),
      machine = unname(Sys.info()[["nodename"]]),
      r_version = R.version$version.string,
      platform = R.version$platform
    ),
    git = git_state(cfg$root),
    config = list(
      input_root = cfg$input_root,
      ziff_dir = na_to_null(ziff_dir(cfg)),
      survey_fits = na_to_null(survey_fits_dir(cfg)),
      input_encoding = cfg$input_encoding,
      constants = cfg$constants
    ),
    sources = manifest_sources(sources),
    project_files = manifest_project_files(cfg),
    packages = manifest_package_versions(cfg$root),
    outputs = outputs
  )

  header <- c(
    "# Record of the run that wrote the files of this folder (write_manifest(), main.R).",
    "# Do not edit. sha256 values identify the exact files read and written.",
    ""
  )
  writeLines(c(header, yaml::as.yaml(manifest, indent.mapping.sequence = TRUE)), path,
             useBytes = TRUE)

  stale <- names(outputs)[!vapply(outputs, function(x) x$written_by_this_run, logical(1))]
  if (length(stale) > 0) {
    warning(length(stale), " file(s) in ", cfg$out_dir, " were not written by this run ",
            "(older): ", paste(stale, collapse = ", "), ". Delete them if they are no longer ",
            "produced; they are marked in manifest.yml.", call. = FALSE)
  }
  if (!is.null(manifest$git$uncommitted)) {
    message("manifest: the code or parameters have uncommitted changes (listed in manifest.yml)")
  }
  message("written: ", path)
  invisible(path)
}

#' NULL for NA (left out of the manifest)
#'
#' @param x Value.
na_to_null <- function(x) if (is.na(x)) NULL else x

#' Time as text, with its time zone
#'
#' @param x POSIXct.
format_time <- function(x) format(x, "%Y-%m-%d %H:%M:%S %Z")

#' Git commit, branch and uncommitted changes of the project
#'
#' Uses the `git` program when it is installed; otherwise reads the commit from
#' the `.git` folder (changes then unknown). A copy without `.git` gives
#' `commit: unknown`.
#'
#' @param root Project root.
#' @param use_cli Use the `git` program if found.
git_state <- function(root, use_cli = TRUE) {
  git <- if (use_cli) Sys.which("git") else ""
  if (nzchar(git)) {
    run <- function(...) {
      out <- suppressWarnings(tryCatch(
        system2(git, c("-C", shQuote(root), ...), stdout = TRUE, stderr = FALSE),
        error = function(e) structure(character(0), status = 1L)))
      if (!is.null(attr(out, "status"))) NULL else out
    }
    commit <- run("rev-parse", "HEAD")
    if (length(commit) == 1) {
      status <- run("status", "--porcelain")
      return(list(commit = commit, branch = run("rev-parse", "--abbrev-ref", "HEAD"),
                  uncommitted = if (length(status) > 0) trimws(status) else NULL))
    }
  }

  head_file <- file.path(root, ".git", "HEAD")
  if (!file.exists(head_file)) {
    return(list(commit = "unknown", note = "not a git repository"))
  }
  head <- readLines(head_file, n = 1, warn = FALSE)
  note <- "git program not found: uncommitted changes unknown"
  if (!startsWith(head, "ref: ")) {
    return(list(commit = head, branch = "(detached)", note = note))
  }
  ref <- sub("^ref: ", "", head)
  ref_file <- file.path(root, ".git", ref)
  commit <- if (file.exists(ref_file)) {
    readLines(ref_file, n = 1, warn = FALSE)
  } else {
    packed <- file.path(root, ".git", "packed-refs")
    lines <- if (file.exists(packed)) readLines(packed, warn = FALSE) else character(0)
    hit <- lines[endsWith(lines, paste0(" ", ref))]
    if (length(hit) == 1) sub(" .*", "", hit) else "unknown"
  }
  list(commit = commit, branch = sub("^refs/heads/", "", ref), note = note)
}

#' Sources of the run, with the sha256 of the files read
#'
#' @param sources Result of [check_sources()].
manifest_sources <- function(sources) {
  out <- list()
  for (i in seq_len(nrow(sources))) {
    s <- sources[i, ]
    entry <- list(group = s$group, path = s$path, status = s$status)
    if (!is.na(s$found)) {
      entry$sha256 <- unname(tools::sha256sum(s$found))
      if (basename(s$found) != basename(s$path)) entry$found_as <- basename(s$found)
    }
    out[[s$name]] <- entry
  }
  out
}

#' sha256 of the project files that define the run (layouts, params, year)
#'
#' @param cfg Configuration from [load_config()].
manifest_project_files <- function(cfg) {
  folders <- sub("<year>", cfg$year, manifest_folders, fixed = TRUE)
  files <- unlist(lapply(folders, function(folder) {
    found <- list.files(file.path(cfg$root, folder), recursive = TRUE)
    if (length(found) > 0) paste0(folder, "/", found) else character(0)
  }))
  as.list(stats::setNames(unname(tools::sha256sum(file.path(cfg$root, files))), files))
}

#' Versions of renv.lock, packages and geodesic libraries
#'
#' @param root Project root.
manifest_package_versions <- function(root) {
  lock <- file.path(root, "renv.lock")
  versions <- lapply(manifest_packages, function(p) {
    if (requireNamespace(p, quietly = TRUE)) as.character(utils::packageVersion(p)) else "not installed"
  })
  out <- list(renv_lock_sha256 = if (file.exists(lock)) unname(tools::sha256sum(lock)),
              versions = stats::setNames(versions, manifest_packages))
  if (requireNamespace("sf", quietly = TRUE)) {
    libs <- sf::sf_extSoftVersion()
    out$geo_libraries <- as.list(libs[intersect(c("GEOS", "GDAL", "proj.4"), names(libs))])
  }
  out
}

#' Output files of the year, with sha256, size and whether this run wrote them
#'
#' @param out_dir Output folder of the year.
#' @param started Start of the run.
manifest_outputs <- function(out_dir, started) {
  files <- setdiff(list.files(out_dir), "manifest.yml")
  out <- list()
  for (f in files) {
    path <- file.path(out_dir, f)
    out[[f]] <- list(
      sha256 = unname(tools::sha256sum(path)),
      size = as.integer(file.size(path)),
      written_by_this_run = as.numeric(file.mtime(path)) >= floor(as.numeric(started))
    )
  }
  out
}
