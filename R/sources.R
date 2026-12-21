#' Folder of the raw files, relative to the input root: every input of
#' sources.yml must be in it (the year folders of the archive hold copies)
raw_data_dir <- "Echantillonnage/data/raw"

#' Extensions of text files: their line endings (CRLF/LF) may change when copied
text_extensions <- c("dat", "out", "sub", "sas", "txt", "csv")

#' Find a source file, ignoring differences in letter case
#'
#' Tries `input_root/path` first; if it does not exist, looks for each folder
#' and file name ignoring case (e.g. `Petflq25.dat` for `petflq25.dat`), since
#' file names may change case when files move between Windows and Linux.
#' Returns the path found, or NA.
#'
#' @param input_root Folder of the raw data.
#' @param path Path relative to `input_root`, with `/` separators.
find_source_file <- function(input_root, path) {
  exact <- file.path(input_root, path)
  if (file.exists(exact)) {
    return(exact)
  }
  current <- input_root
  for (part in strsplit(path, "/", fixed = TRUE)[[1]]) {
    entries <- list.files(current, all.files = TRUE, no.. = TRUE)
    hit <- entries[tolower(entries) == tolower(part)]
    if (length(hit) != 1) {
      return(NA_character_)
    }
    current <- file.path(current, hit)
  }
  current
}

#' Fingerprint of a file: sha256 of its bytes, size, and for text files the
#' sha256 of its content with line endings removed (CR bytes dropped)
#'
#' @param path File.
file_fingerprint <- function(path) {
  out <- list(sha256 = unname(tools::sha256sum(path)), size = as.integer(file.size(path)))
  if (tolower(tools::file_ext(path)) %in% text_extensions) {
    bytes <- readBin(path, "raw", n = file.size(path))
    tmp <- tempfile()
    on.exit(unlink(tmp))
    writeBin(bytes[bytes != as.raw(13)], tmp)
    out$sha256_text <- unname(tools::sha256sum(tmp))
  }
  out
}

#' Check every file listed in sources.yml against its recorded fingerprint
#'
#' Each file gets a status:
#' - `ok`: same bytes as recorded;
#' - `ok, line endings differ`: same content, only line endings (CRLF/LF) differ;
#' - `changed`: content differs from what was recorded;
#' - `missing`: file not found (letter case in names is ignored).
#'
#' An input outside [raw_data_dir] stops the run. A changed or missing
#' **input** stops the run: results depend on it. A changed
#' or missing reference or legacy output only gives a warning. The message
#' gives, for each file, the recorded and found sha256, size and date, and how
#' to accept a reviewed change ([accept_source()]).
#'
#' Returns (invisibly) one row per file with its status and the path found.
#'
#' @param cfg Configuration from [load_config()].
check_sources <- function(cfg) {
  if (is.null(cfg$sources)) {
    stop("No sources.yml for year ", cfg$year, " in ", cfg$year_dir, call. = FALSE)
  }

  inputs <- vapply(cfg$sources$inputs, function(e) e$path, character(1))
  outside <- tolower(dirname(inputs)) != tolower(raw_data_dir)
  if (any(outside)) {
    stop("years/", cfg$year, "/sources.yml: input(s) not in ", raw_data_dir, ": ",
         paste0(names(inputs)[outside], " (", inputs[outside], ")", collapse = ", "),
         ". Raw data are read only from that folder.", call. = FALSE)
  }

  rows <- list()
  details <- character(0)
  for (group in names(cfg$sources)) {
    for (name in names(cfg$sources[[group]])) {
      entry <- cfg$sources[[group]][[name]]
      found <- find_source_file(cfg$input_root, entry$path)

      if (is.na(found)) {
        status <- "missing"
      } else {
        actual <- file_fingerprint(found)
        status <- if (identical(actual$sha256, entry$sha256)) {
          "ok"
        } else if (!is.null(entry$sha256_text) && identical(actual$sha256_text, entry$sha256_text)) {
          "ok, line endings differ"
        } else {
          "changed"
        }
      }

      if (status != "ok") {
        details <- c(details, describe_source(group, name, entry, found, status,
                                              if (is.na(found)) NULL else actual))
      }
      rows[[length(rows) + 1]] <- data.frame(group = group, name = name, path = entry$path,
                                             status = status, found = found)
    }
  }
  files <- do.call(rbind, rows)

  bad <- !startsWith(files$status, "ok")
  header <- paste0("Source check for ", cfg$year, " in ", cfg$input_root, ":\n")
  hint <- paste0("\nIf a change is expected (e.g. data corrected at the source), review it, then record it:\n",
                 "  accept_source(cfg, \"<name>\", reason = \"<why>\")\n",
                 "and commit years/", cfg$year, "/sources.yml.")
  if (any(bad & files$group == "inputs")) {
    stop(header, paste(details, collapse = "\n"), "\n", hint, call. = FALSE)
  }
  if (any(bad)) {
    warning(header, paste(details, collapse = "\n"),
            "\nThese files are not inputs: results are not affected.", hint, call. = FALSE)
  } else if (length(details) > 0) {
    message(header, paste(details, collapse = "\n"))
  }

  message("sources: ", sum(!bad), " of ", nrow(files), " files ok")
  invisible(files)
}

#' Describe one source file that is not exactly as recorded (for messages)
#'
#' @param group,name Entry in sources.yml.
#' @param entry Recorded entry.
#' @param found Path found (NA if missing).
#' @param status Status from [check_sources()].
#' @param actual Fingerprint of the file found (NULL if missing).
describe_source <- function(group, name, entry, found, status, actual) {
  short <- function(x) if (is.null(x)) "?" else substr(x, 1, 12)
  size <- function(x) if (is.null(x)) "?" else format(x, big.mark = " ")
  lines <- paste0("  ", name, " (", group, "): ", entry$path, " -> ", toupper(status))
  if (!is.na(found) && basename(found) != basename(entry$path)) {
    lines <- c(lines, paste0("    found as ", basename(found)))
  }
  lines <- c(lines, paste0("    recorded: sha256 ", short(entry$sha256), "..., ",
                           size(entry$size), " bytes"))
  if (!is.null(actual)) {
    lines <- c(lines, paste0("    found:    sha256 ", short(actual$sha256), "..., ",
                             size(actual$size), " bytes, modified ",
                             format(file.mtime(found), "%Y-%m-%d %H:%M")))
  }
  paste(lines, collapse = "\n")
}

#' Full path of one source file from sources.yml
#'
#' Letter case in folder and file names is ignored (see [find_source_file()]).
#'
#' @param cfg Configuration from [load_config()].
#' @param name Entry name (e.g. "taille").
#' @param group Group in sources.yml.
source_path <- function(cfg, name, group = "inputs") {
  entry <- cfg$sources[[group]][[name]]
  if (is.null(entry)) {
    stop("No '", name, "' in ", group, " of sources.yml for year ", cfg$year, call. = FALSE)
  }
  found <- find_source_file(cfg$input_root, entry$path)
  if (is.na(found)) file.path(cfg$input_root, entry$path) else found
}

#' Record a reviewed change of a source file in sources.yml
#'
#' Replaces the recorded fingerprint of `name` by the one of the file found
#' now, and appends the change (date, previous sha256, reason, author, data
#' folder) to the entry's `changes`, so the history stays in sources.yml and
#' in git. Use only after checking the change is expected.
#'
#' @param cfg Configuration from [load_config()].
#' @param name Entry name in any group of sources.yml (e.g. "taille").
#' @param reason Why the file changed (required).
#' @param author Who reviewed the change.
accept_source <- function(cfg, name, reason,
                          author = Sys.getenv("USERNAME", Sys.getenv("USER"))) {
  if (missing(reason) || !nzchar(trimws(reason))) {
    stop("Give the reason of the change, e.g. reason = \"file corrected at the source\"",
         call. = FALSE)
  }
  group <- names(cfg$sources)[vapply(cfg$sources, function(g) name %in% names(g), logical(1))]
  if (length(group) != 1) {
    stop("No '", name, "' in sources.yml for year ", cfg$year, call. = FALSE)
  }

  entry <- cfg$sources[[group]][[name]]
  found <- find_source_file(cfg$input_root, entry$path)
  if (is.na(found)) {
    stop("File not found: ", file.path(cfg$input_root, entry$path), call. = FALSE)
  }
  actual <- file_fingerprint(found)
  if (identical(actual$sha256, entry$sha256)) {
    message(name, ": file matches what is recorded, nothing to accept")
    return(invisible(cfg))
  }

  change <- list(date = format(Sys.Date()), previous_sha256 = entry$sha256, reason = reason,
                 author = author, input_root = cfg$input_root)
  cfg$sources[[group]][[name]] <- source_entry(entry$path, actual, entry$note,
                                               c(entry$changes, list(change)))
  write_sources(cfg$sources, file.path(cfg$year_dir, "sources.yml"))
  message(name, ": new fingerprint recorded in years/", cfg$year, "/sources.yml; commit it")
  invisible(cfg)
}

#' One entry of sources.yml, fields in a fixed order
#'
#' @param path Path relative to the input root.
#' @param fingerprint From [file_fingerprint()].
#' @param note Description.
#' @param changes List of accepted changes (or NULL).
source_entry <- function(path, fingerprint, note = NULL, changes = NULL) {
  entry <- c(list(path = path), fingerprint[c("sha256", "sha256_text", "size")])
  entry <- entry[!vapply(entry, is.null, logical(1))]
  entry$note <- note
  entry$changes <- changes
  entry
}

#' Write sources.yml with its explanatory header
#'
#' @param sources List of groups and entries.
#' @param file Path of sources.yml.
write_sources <- function(sources, file) {
  header <- c(
    "# Raw files used for this year. Paths are relative to the data folder (input_root in",
    "# config.yml, or PEQ_INPUT_ROOT); letter case in names is ignored.",
    "# Checked before every run (check_sources): sha256 of the bytes, size, and for text files",
    "# sha256_text (content without line endings, so a CRLF/LF change is not a data change).",
    "# A changed input stops the run; record a reviewed change with accept_source().",
    "# Written by write_sources(): edit with care, comments other than this header are lost.",
    ""
  )
  writeLines(c(header, yaml::as.yaml(sources, indent.mapping.sequence = TRUE)), file,
             useBytes = TRUE)
}
