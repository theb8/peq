#' Record layout of one dataset and record type, valid for a year
#'
#' Reads `layouts/<dataset>_<record>.csv` and keeps the rows valid in `year`
#' (`valid_from <= year <= valid_to`, blank = open).
#'
#' @param dataset Input name in sources.yml ("taille" or "poids").
#' @param record "header" or "detail".
#' @param year Year of the run.
#' @param root Project root.
read_layout <- function(dataset, record, year, root = ".") {
  file <- file.path(root, "layouts", paste0(dataset, "_", record, ".csv"))
  layout <- utils::read.csv(file, colClasses = c(field = "character", type = "character",
                                                 note = "character"))
  layout <- valid_in(layout, year)

  if (nrow(layout) == 0) {
    stop("No layout rows valid in ", year, " in ", file, call. = FALSE)
  }
  dup <- unique(layout$field[duplicated(layout$field)])
  if (length(dup) > 0) {
    stop("Fields defined more than once for ", year, " in ", file, ": ",
         paste(dup, collapse = ", "), call. = FALSE)
  }
  bad_type <- setdiff(layout$type, c("integer", "double", "character"))
  if (length(bad_type) > 0) {
    stop("Unknown type(s) in ", file, ": ", paste(bad_type, collapse = ", "), call. = FALSE)
  }

  layout[order(layout$start), ]
}

#' Keep the rows of a versioned table that are valid in a year
#'
#' @param x Data frame with `valid_from` and `valid_to` (NA = open).
#' @param year Year.
valid_in <- function(x, year) {
  keep <- (is.na(x$valid_from) | x$valid_from <= year) &
    (is.na(x$valid_to) | x$valid_to >= year)
  x[keep, , drop = FALSE]
}

#' Parse fixed-width lines with a layout
#'
#' Fields are trimmed; blank fields are NA. Numeric fields follow the SAS `w.d`
#' informat: implied decimals (`decimals`) apply only when the field has no
#' decimal point. A value that is not a valid number stops with the line numbers.
#'
#' @param lines Character vector of records.
#' @param layout Layout from [read_layout()].
#' @param line_no Line numbers of `lines` in the file (for error messages).
parse_fields <- function(lines, layout, line_no = seq_along(lines)) {
  out <- data.frame(line = line_no)
  for (i in seq_len(nrow(layout))) {
    f <- layout[i, ]
    raw <- trimws(substring(lines, f$start, f$end))
    raw[raw == ""] <- NA

    if (f$type == "character") {
      out[[f$field]] <- raw
      next
    }

    value <- suppressWarnings(as.numeric(raw))
    bad <- !is.na(raw) & (is.na(value) | (f$type == "integer" & grepl(".", raw, fixed = TRUE)))
    if (any(bad)) {
      stop("Invalid ", f$type, " in field '", f$field, "' (cols ", f$start, "-", f$end,
           ") at line(s) ", paste(utils::head(line_no[bad], 10), collapse = ", "),
           ": ", paste(utils::head(sQuote(raw[bad], FALSE), 10), collapse = ", "),
           call. = FALSE)
    }

    implied <- !is.na(raw) & !grepl(".", raw, fixed = TRUE)
    value[implied] <- value[implied] / 10^f$decimals
    out[[f$field]] <- if (f$type == "integer") as.integer(value) else value
  }
  out
}

#' Read one raw sampling file (header + detail records)
#'
#' Records with `1` in column 1 are headers, all others are details belonging
#' to the preceding header (as SAS `retain` does). Returns a list with `header`
#' and `detail` data frames, both carrying `line` (line number in the file) and
#' `header_id` (sequence number of the header).
#'
#' @param cfg Configuration from [load_config()].
#' @param dataset Input name in sources.yml ("taille" or "poids").
read_raw <- function(cfg, dataset) {
  read_raw_file(source_path(cfg, dataset), dataset, cfg$year, cfg$root, cfg$input_encoding)
}

#' Read the non-blank lines of a raw file
#'
#' Returns a list with `lines` and `line_no` (line numbers in the file).
#'
#' @param path Raw file.
#' @param encoding File encoding.
read_lines <- function(path, encoding = "latin1") {
  con <- file(path, encoding = encoding)
  lines <- readLines(con, warn = FALSE)
  close(con)

  keep <- lines != ""
  list(lines = lines[keep], line_no = seq_along(lines)[keep])
}

#' Read any raw sampling file with the layouts valid in a year
#'
#' Same as [read_raw()] for a file given by its path, e.g. to try the layouts
#' of one year on the file of another year.
#'
#' @param path Raw file.
#' @param dataset Layout name ("taille" or "poids").
#' @param year Year whose layouts are used.
#' @param root Project root.
#' @param encoding File encoding.
read_raw_file <- function(path, dataset, year, root = ".", encoding = "latin1") {
  x <- read_lines(path, encoding)
  lines <- x$lines
  line_no <- x$line_no

  is_header <- substr(lines, 1, 1) == "1"
  if (!is_header[1]) {
    stop(basename(path), ": first record (line ", line_no[1], ") is not a header",
         call. = FALSE)
  }
  header_id <- cumsum(is_header)

  header <- parse_fields(lines[is_header], read_layout(dataset, "header", year, root),
                         line_no[is_header])
  header <- cbind(header_id = header_id[is_header], header)

  detail <- parse_fields(lines[!is_header], read_layout(dataset, "detail", year, root),
                         line_no[!is_header])
  detail <- cbind(header_id = header_id[!is_header], detail)

  list(header = header, detail = detail)
}

#' Read both raw sampling files of a year
#'
#' Returns a list with `taille` (at-sea sampling) and `poids` (port sampling),
#' each as returned by [read_raw()], and prints the record counts.
#'
#' @param cfg Configuration from [load_config()].
read_all_raw <- function(cfg) {
  raw <- list(taille = read_raw(cfg, "taille"), poids = read_raw(cfg, "poids"))
  for (dataset in names(raw)) {
    message(dataset, ": ", nrow(raw[[dataset]]$header), " headers, ",
            nrow(raw[[dataset]]$detail), " details")
  }
  raw
}
