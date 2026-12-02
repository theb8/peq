#' Columns of a rules file that are not conditions
rule_meta_columns <- c("valid_from", "valid_to", "order", "result", "result_field", "note")

#' Operators given by the suffix of a condition column
rule_operators <- c(not = "not in", gt = ">", ge = ">=", lt = "<", le = "<=")

#' Read a rule set, keeping the rules valid in a year
#'
#' Reads `params/<name>_rules.csv`: one rule per row, checked in `order`, first
#' match wins. Every column other than `valid_from`, `valid_to`, `order`,
#' `result`, `result_field` and `note` is a condition on a field:
#' - `<field>`: value is one of the space-separated values of the cell;
#' - `<field>_not`: value is none of them;
#' - `<field>_gt`, `_ge`, `_lt`, `_le`: value is >, >=, <, <= the number in the cell.
#'
#' A blank cell is no condition; `(blank)` matches a missing value. All the
#' conditions of a row must hold (an "or" is written as two rows). A rule gives
#' either a fixed `result` or the value of the field named in `result_field`.
#'
#' @param name Rule set name, e.g. "gisement".
#' @param year Year.
#' @param root Project root.
read_rules <- function(name, year, root = ".") {
  file <- file.path(root, "params", paste0(name, "_rules.csv"))
  rules <- utils::read.csv(file, colClasses = "character", na.strings = "",
                           encoding = "UTF-8", strip.white = TRUE, check.names = FALSE)
  for (column in c("valid_from", "valid_to", "order")) {
    rules[[column]] <- if (column %in% names(rules)) suppressWarnings(as.numeric(rules[[column]]))
                       else NA_real_
  }
  if (!"result_field" %in% names(rules)) rules$result_field <- NA_character_
  if (!"result" %in% names(rules)) rules$result <- NA_character_

  rules <- valid_in(rules, year)
  if (nrow(rules) == 0) {
    stop("No rules valid in ", year, " in ", file, call. = FALSE)
  }
  problems <- character(0)
  if (anyNA(rules$order)) problems <- c(problems, "order must be a number on every row")
  dup <- unique(rules$order[duplicated(rules$order)])
  if (length(dup) > 0) {
    problems <- c(problems, paste0("order used more than once: ", paste(dup, collapse = ", ")))
  }
  both <- is.na(rules$result) == is.na(rules$result_field)
  if (any(both)) {
    problems <- c(problems, paste0("give either result or result_field (order ",
                                   paste(rules$order[both], collapse = ", "), ")"))
  }
  for (column in rule_conditions(rules)$column) {
    op <- rule_condition(column)$op
    values <- rules[[column]][!is.na(rules[[column]])]
    if (op %in% c(">", ">=", "<", "<=") && anyNA(suppressWarnings(as.numeric(values)))) {
      problems <- c(problems, paste0(column, ": needs numbers"))
    }
  }
  if (length(problems) > 0) {
    stop(file, " (", year, "):\n  ", paste(problems, collapse = "\n  "), call. = FALSE)
  }

  rules[order(rules$order), , drop = FALSE]
}

#' Field and operator of a condition column (e.g. "longd_lt" -> longd, "<")
#'
#' @param column Column name.
rule_condition <- function(column) {
  suffix <- sub(".*_", "", column)
  if (grepl("_", column) && suffix %in% names(rule_operators)) {
    list(field = sub("_[^_]*$", "", column), op = unname(rule_operators[suffix]))
  } else {
    list(field = column, op = "in")
  }
}

#' Condition columns of a rule set, with their field and operator
#'
#' @param rules Rules from [read_rules()].
rule_conditions <- function(rules) {
  columns <- setdiff(names(rules), rule_meta_columns)
  data.frame(column = columns,
             field = vapply(columns, function(c) rule_condition(c)$field, ""),
             op = vapply(columns, function(c) rule_condition(c)$op, ""),
             row.names = NULL)
}

#' Test one condition on every record
#'
#' Missing values never satisfy a numeric comparison (unlike SAS, where a
#' missing number is smaller than any number).
#'
#' @param x Field values.
#' @param op Operator.
#' @param cell Cell of the rule.
rule_test <- function(x, op, cell) {
  if (op %in% c(">", ">=", "<", "<=")) {
    result <- switch(op, ">" = x > as.numeric(cell), ">=" = x >= as.numeric(cell),
                     "<" = x < as.numeric(cell), "<=" = x <= as.numeric(cell))
    return(!is.na(result) & result)
  }
  values <- strsplit(cell, "\\s+")[[1]]
  blank <- "(blank)" %in% values
  values <- setdiff(values, "(blank)")
  hit <- if (is.numeric(x)) x %in% as.numeric(values) else as.character(x) %in% values
  hit <- (!is.na(x) & hit) | (blank & is.na(x))
  if (op == "in") hit else !hit
}

#' Apply a rule set to every record
#'
#' Rules are checked in `order`; the first rule whose conditions all hold
#' gives the result. Stops if a condition uses a field missing from `data`, or
#' if a record matches no rule (add a last rule with no condition as fallback).
#'
#' Returns a list with `value` (one per record) and `rule` (the `order` of the
#' rule that matched, for traceability).
#'
#' @param data Records.
#' @param rules Rules from [read_rules()].
#' @param name Rule set name, for messages.
apply_rules <- function(data, rules, name = "rules") {
  conditions <- rule_conditions(rules)
  needed <- unique(c(conditions$field, stats::na.omit(rules$result_field)))
  missing <- setdiff(needed, names(data))
  if (length(missing) > 0) {
    stop(name, ": field(s) not in the data: ", paste(missing, collapse = ", "), call. = FALSE)
  }

  n <- nrow(data)
  value <- rep(NA_character_, n)
  rule <- rep(NA_real_, n)
  open <- rep(TRUE, n)
  for (i in seq_len(nrow(rules))) {
    match <- open
    for (k in seq_len(nrow(conditions))) {
      cell <- rules[[conditions$column[k]]][i]
      if (is.na(cell)) next
      match <- match & rule_test(data[[conditions$field[k]]], conditions$op[k], cell)
    }
    result <- if (is.na(rules$result_field[i])) rules$result[i] else
      as.character(data[[rules$result_field[i]]][match])
    value[match] <- result
    rule[match] <- rules$order[i]
    open <- open & !match
  }

  if (any(open)) {
    where <- if ("line" %in% names(data)) paste("line(s)", paste(utils::head(data$line[open], 10),
                                                                 collapse = ", "))
             else paste("row(s)", paste(utils::head(which(open), 10), collapse = ", "))
    stop(name, ": ", sum(open), " record(s) match no rule (", where,
         "); add a fallback rule with no condition", call. = FALSE)
  }
  list(value = value, rule = rule)
}

#' Add the result of a rule set as a column
#'
#' Applies `params/<name>_rules.csv` (rules valid in the year of `cfg`) and
#' stores the result in `column` (replacing it if it exists) and the `order` of
#' the rule that matched in `<column>_rule`. Prints how many records each rule
#' matched. If `column` exists and is numeric (e.g. `esp`), it stays numeric.
#'
#' @param data Records.
#' @param cfg Configuration from [load_config()].
#' @param name Rule set name, e.g. "gisement".
#' @param column Column receiving the result (default: the rule set name).
add_rule_column <- function(data, cfg, name, column = name) {
  out <- apply_rules(data, read_rules(name, cfg$year, cfg$root), name)
  value <- out$value
  if (is.numeric(data[[column]])) {
    number <- suppressWarnings(as.numeric(value))
    if (any(is.na(number) & !is.na(value))) {
      stop(name, ": ", column, " is numeric but a rule gives a non-number: ",
           paste(unique(value[is.na(number) & !is.na(value)]), collapse = ", "), call. = FALSE)
    }
    value <- if (is.integer(data[[column]]) && all(number == round(number), na.rm = TRUE))
      as.integer(number) else number
  }
  data[[column]] <- value
  data[[paste0(column, "_rule")]] <- out$rule
  counts <- table(paste0(out$value, " (rule ", out$rule, ")"))
  message(name, ": ", paste0(names(counts), ": ", counts, collapse = ", "))
  data
}
