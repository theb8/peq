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

#' Write a list of tables to the output folder of the year
#'
#' Writes `<prefix>_<name>.csv` for each table of the list, with the
#' descriptive column names of `params/field_names.csv`.
#'
#' @param tables Named list of data frames.
#' @param cfg Configuration from [load_config()].
#' @param prefix File name prefix, e.g. "cpue".
write_tables <- function(tables, cfg, prefix) {
  fields <- read_field_names(cfg$root)
  for (name in names(tables)) {
    write_output(translate_names(tables[[name]], fields), cfg, paste0(prefix, "_", name, ".csv"))
  }
}
