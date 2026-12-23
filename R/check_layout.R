#' Read the allowed codes of coded fields, valid in a year
#'
#' @param year Year.
#' @param root Project root.
read_code_lists <- function(year, root = ".") {
  file <- file.path(root, "params", "code_lists.csv")
  x <- utils::read.csv(file, colClasses = c(field = "character", code = "character",
                                            label = "character"),
                       na.strings = "", encoding = "UTF-8")
  valid_in(x, year)
}

#' Check that the layouts of a year fit a raw file
#'
#' Reads `path` with the layouts of `layout_year` (by default `year`) and lists
#' every problem instead of stopping at the first one:
#' - lines whose record type (column 1) is not 1 or 2, or a first line that is
#'   not a header;
#' - non-blank text in columns that no field covers;
#' - values that are not valid for the field type;
#' - codes missing from `params/code_lists.csv`;
#' - detail records whose `no_ech`, `esp` or `date` differ from their header.
#'
#' Prints a short report and returns (invisibly) a list with `problems` (one
#' row per problem) and `summary` (one row per field: missing values, range or
#' most frequent values) to judge plausibility. Their first column, `file`, is
#' the name of the raw file.
#'
#' @param path Raw file.
#' @param dataset Layout name ("taille" or "poids").
#' @param year Year of the data (codes of `params/code_lists.csv` valid that year).
#' @param root Project root.
#' @param encoding File encoding.
#' @param layout_year Year whose layouts are used: another year's layouts can
#'   be tried on a file before rows valid in `year` exist (see [start_year()]).
check_layout <- function(path, dataset, year, root = ".", encoding = "latin1",
                         layout_year = year) {
  x <- read_lines(path, encoding)
  type <- substr(x$lines, 1, 1)
  problems <- list()
  add <- function(check, record, field, line_no, values) {
    examples <- utils::head(paste0("line ", line_no, ": '", values, "'"), 3)
    problems[[length(problems) + 1]] <<- data.frame(
      file = basename(path), check = check, record = record, field = field, n = length(line_no),
      examples = paste(examples, collapse = "; "))
  }

  bad_type <- !type %in% c("1", "2")
  if (any(bad_type)) {
    add("record type not 1 or 2", NA, "v1", x$line_no[bad_type], x$lines[bad_type])
  }
  if (type[1] != "1") {
    add("first line is not a header", NA, "v1", x$line_no[1], x$lines[1])
  }

  codes <- read_code_lists(year, root)
  tables <- list()
  summary <- list()
  for (record in c("header", "detail")) {
    keep <- type == if (record == "header") "1" else "2"
    lines <- x$lines[keep]
    line_no <- x$line_no[keep]
    layout <- read_layout(dataset, record, layout_year, root)

    covered <- unlist(Map(seq, layout$start, layout$end))
    for (k in setdiff(seq_len(max(nchar(lines), 0)), covered)) {
      char <- substr(lines, k, k)
      used <- !char %in% c(" ", "")
      if (any(used)) add("text in uncovered column", record, paste("col", k), line_no[used],
                         char[used])
    }

    data <- data.frame(header_id = cumsum(type == "1")[keep], line = line_no)
    for (i in seq_len(nrow(layout))) {
      f <- layout[i, ]
      parsed <- tryCatch(parse_fields(lines, f, line_no)[[f$field]], error = function(e) e)
      if (inherits(parsed, "error")) {
        raw <- trimws(substring(lines, f$start, f$end))
        value <- suppressWarnings(as.numeric(raw))
        bad <- raw != "" & (is.na(value) | (f$type == "integer" & grepl(".", raw, fixed = TRUE)))
        add(paste("invalid", f$type), record, f$field, line_no[bad], raw[bad])
        next
      }
      data[[f$field]] <- parsed

      allowed <- codes$code[codes$field == f$field]
      unknown <- !is.na(parsed) & !as.character(parsed) %in% allowed
      if (length(allowed) > 0 && any(unknown)) {
        add("code not in code_lists.csv", record, f$field, line_no[unknown], parsed[unknown])
      }
      summary[[length(summary) + 1]] <- summarise_field(parsed, record, f)
    }
    tables[[record]] <- data
  }

  header <- tables$header[match(tables$detail$header_id, tables$header$header_id), ]
  for (field in intersect(c("no_ech", "esp", "date"),
                          intersect(names(tables$detail), names(header)))) {
    differs <- !is.na(tables$detail[[field]]) & !is.na(header[[field]]) &
      tables$detail[[field]] != header[[field]]
    if (any(differs)) {
      add("detail differs from its header", "detail", field, tables$detail$line[differs],
          paste0(tables$detail[[field]][differs], " vs ", header[[field]][differs]))
    }
  }

  result <- list(
    problems = if (length(problems) > 0) do.call(rbind, problems) else
      data.frame(file = character(0), check = character(0), record = character(0), field = character(0),
                 n = integer(0), examples = character(0)),
    summary = data.frame(file = basename(path), do.call(rbind, summary))
  )

  message(basename(path), " (", year, ") with the ", dataset, " layouts of ", layout_year, ": ",
          sum(type == "1"), " headers, ", sum(type == "2"), " details, ",
          nrow(result$problems), " problem(s)")
  if (nrow(result$problems) > 0) {
    message(paste(utils::capture.output(print(result$problems[-1], right = FALSE, row.names = FALSE)),
                  collapse = "\n"))
  }
  invisible(result)
}

#' One-row summary of a parsed field, to judge plausibility
#'
#' @param x Parsed values.
#' @param record "header" or "detail".
#' @param f Layout row of the field.
summarise_field <- function(x, record, f) {
  present <- x[!is.na(x)]
  values <- if (is.numeric(x) && length(present) > 0) {
    paste0(min(present), " to ", max(present))
  } else {
    counts <- sort(table(present), decreasing = TRUE)
    paste(utils::head(names(counts), 8), collapse = " | ")
  }
  data.frame(record = record, field = f$field, cols = paste0(f$start, "-", f$end),
             type = f$type, n = length(x), n_missing = sum(is.na(x)), values = values)
}
