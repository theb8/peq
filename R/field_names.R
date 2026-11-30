#' Read the translation table of field names
#'
#' Reads `params/field_names.csv`: one row per SAS field name (`field`) with
#' its descriptive name (`name`), a French `label` and its `unit`. Stops if a
#' field or a name appears twice.
#'
#' @param root Project root.
read_field_names <- function(root = ".") {
  file <- file.path(root, "params", "field_names.csv")
  x <- utils::read.csv(file, colClasses = "character", na.strings = "", encoding = "UTF-8")

  for (column in c("field", "name")) {
    dup <- unique(x[[column]][duplicated(x[[column]])])
    if (length(dup) > 0) {
      stop(file, ": ", column, " defined more than once: ", paste(dup, collapse = ", "),
           call. = FALSE)
    }
  }
  x
}

#' Rename the columns of a table from SAS names to descriptive names
#'
#' Columns that are not in the translation table keep their name.
#'
#' @param x Data frame with SAS column names.
#' @param field_names Table from [read_field_names()].
translate_names <- function(x, field_names) {
  i <- match(names(x), field_names$field)
  names(x)[!is.na(i)] <- field_names$name[i[!is.na(i)]]
  x
}
