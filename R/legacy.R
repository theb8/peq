#' Read a table printed in a legacy SAS HTML listing
#'
#' Finds the first table after `title` (e.g. the title2 of a `proc print`)
#' and returns it as a data frame; columns that hold only numbers are numeric.
#' Used by the parity tests.
#'
#' @param path SAS listing (.htm, Latin-1).
#' @param title Text printed just before the table.
read_sas_listing <- function(path, title) {
  html <- iconv(paste(readLines(path, encoding = "latin1", warn = FALSE), collapse = "\n"),
                "latin1", "UTF-8")
  start <- regexpr(title, html, fixed = TRUE)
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
    if (all(!is.na(number) | v == "")) number else v
  })
  table
}
