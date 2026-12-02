#' Text of a SAS HTML listing (Latin-1), in UTF-8 with runs of white space as one space
#'
#' @param path SAS listing (.htm).
read_listing_html <- function(path) {
  # Read as bytes (no encoding mark), then convert once: marking the lines as
  # latin1 and converting again would encode accented letters twice.
  html <- iconv(paste(readLines(path, warn = FALSE), collapse = "\n"), "latin1", "UTF-8")
  gsub("\\s+", " ", html)
}

#' Read a table printed in a legacy SAS HTML listing
#'
#' Finds the first table after `title` (e.g. the title2 of a `proc print`)
#' and returns it as a data frame; columns that hold only numbers are numeric
#' (SAS missing values `.` become NA).
#' Runs of white space (including line breaks inside long titles) count as one
#' space, in the listing and in `title`.
#' Used by the parity tests.
#'
#' @param path SAS listing (.htm, Latin-1).
#' @param title Text printed just before the table.
read_sas_listing <- function(path, title) {
  html <- read_listing_html(path)
  start <- regexpr(gsub("\\s+", " ", title), html, fixed = TRUE)
  if (start < 0) {
    stop("'", title, "' not found in ", basename(path), call. = FALSE)
  }
  html <- substring(html, start)
  html <- substring(html, regexpr("<table", html, ignore.case = TRUE))
  html <- substring(html, 1, regexpr("</table>", html, ignore.case = TRUE))

  rows <- regmatches(html, gregexpr("(?is)<tr[^>]*>.*?</tr>", html, perl = TRUE))[[1]]
  cells <- lapply(rows, function(row) {
    x <- regmatches(row, gregexpr("(?is)<t[hd][^>]*>.*?</t[hd]>", row, perl = TRUE))[[1]]
    trimws(gsub("&nbsp;", " ", gsub("<[^>]+>", "", x)))
  })
  table <- as.data.frame(do.call(rbind, cells[-1]))
  names(table) <- cells[[1]]
  table[] <- lapply(table, function(v) {
    number <- suppressWarnings(as.numeric(v))
    if (all(!is.na(number) | v %in% c("", "."))) number else v
  })
  table
}

#' Read the tables of a `proc means` with `class` printed in a SAS HTML listing
#'
#' Takes every page whose title (title1 to title10) is exactly `title`, so a
#' table split over pages or by `by` groups is read whole. Returns one row per
#' class combination: the `by` variables (from the by lines, e.g.
#' `gisement=Est`), the class variables, `N Obs`, then one column per analysis
#' variable. Only listings with one statistic (e.g. Sum) are read. Blank class
#' cells repeat the value of the row above, as printed by SAS.
#' Used by the parity tests.
#'
#' @param path SAS listing (.htm, Latin-1).
#' @param title Title of the pages, e.g. "Zone 20A".
read_sas_means <- function(path, title) {
  html <- gsub("&nbsp;", " ", read_listing_html(path))
  pages <- strsplit(html, 'class="c systemtitle">', fixed = TRUE)[[1]][-1]
  title <- gsub("\\s+", " ", title)
  title <- enc2utf8(trimws(title))
  titled <- vapply(pages, function(p) {
    grepl(paste0(">", title, "<"), gsub(" *([<>]) *", "\\1", paste0(">", p)), fixed = TRUE)
  }, logical(1))
  pages <- pages[titled]
  if (length(pages) == 0) {
    stop("no page titled '", title, "' in ", basename(path), call. = FALSE)
  }

  # Leaf cells (text only) in order: by lines, column headers, class cells, stacked values
  pattern <- '<(TH|TD|DIV) class="?([^">]*)"?[^>]*>([^<]*)</(TH|TD|DIV)>'
  rows <- list()
  for (page in pages) {
    cells <- regmatches(page, gregexpr(pattern, page, ignore.case = TRUE, perl = TRUE))[[1]]
    tag <- toupper(sub(pattern, "\\1", cells, ignore.case = TRUE, perl = TRUE))
    class <- sub(pattern, "\\2", cells, ignore.case = TRUE, perl = TRUE)
    text <- trimws(sub(pattern, "\\3", cells, ignore.case = TRUE, perl = TRUE))

    by <- list()
    header <- character(0)
    in_header <- FALSE
    current <- NULL
    key <- character(0)
    vars <- character(0)
    values <- character(0)
    flush <- function() {
      if (length(values) == 0) return(NULL)
      n_class <- length(header) - 3
      row <- c(by, as.list(stats::setNames(key[seq_len(n_class)], header[seq_len(n_class)])),
               list(`N Obs` = key[n_class + 1]), as.list(stats::setNames(values, vars)))
      as.data.frame(row, check.names = FALSE, stringsAsFactors = FALSE)
    }
    for (k in seq_along(cells)) {
      if (grepl("byline", class[k])) {
        rows <- c(rows, list(flush())); vars <- values <- key <- character(0)
        parts <- regmatches(text[k], regexec("^([^=]+)=(.*)$", text[k]))[[1]]
        by <- stats::setNames(list(trimws(parts[3])), trimws(parts[2]))
      } else if (grepl("header", class[k]) && tag[k] == "TH") {
        if (!in_header) {
          rows <- c(rows, list(flush())); vars <- values <- key <- character(0)
          header <- character(0)
        }
        header <- c(header, text[k])
        in_header <- TRUE
      } else if (grepl("\\bt data\\b", class[k])) {
        in_header <- FALSE
        if (length(values) > 0) {
          rows <- c(rows, list(flush())); vars <- values <- character(0)
          current <- character(0)
        }
        if (is.null(current)) current <- character(0)
        current <- c(current, text[k])
        if (length(current) == length(header) - 2) {
          # blank class cells repeat the row above
          blank <- current == ""
          if (length(key) == length(current)) current[blank] <- key[blank]
          key <- current
          current <- character(0)
        }
      } else if (grepl("stacked_value", class[k])) {
        in_header <- FALSE
        if (tag[k] == "TH") vars <- c(vars, text[k]) else values <- c(values, text[k])
      }
    }
    rows <- c(rows, list(flush()))
  }
  rows <- rows[!vapply(rows, is.null, logical(1))]
  if (length(header) > 0 && length(header) - which(header == "Variable") != 1) {
    stop("read_sas_means: only one statistic per variable is supported", call. = FALSE)
  }
  table <- do.call(rbind, rows)
  table[] <- lapply(table, function(v) {
    number <- suppressWarnings(as.numeric(v))
    if (all(!is.na(number) | v %in% c("", "."))) number else v
  })
  rownames(table) <- NULL
  table
}
