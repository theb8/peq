#' Write a table to the output folder of the year
#'
#' Writes `outputs/<year>/<name>` as CSV (folder created if needed); a NULL
#' table writes an empty file. Returns the path invisibly.
#'
#' @param x Data frame (or NULL).
#' @param cfg Configuration from [load_config()].
#' @param name File name, e.g. "corrections_applied.csv".
write_output <- function(x, cfg, name) {
  dir.create(cfg$out_dir, recursive = TRUE, showWarnings = FALSE)
  path <- file.path(cfg$out_dir, name)
  utils::write.csv(if (is.null(x)) data.frame() else x, path, row.names = FALSE, na = "")
  message("written: ", path)
  invisible(path)
}
