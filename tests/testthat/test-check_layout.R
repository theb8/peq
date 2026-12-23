# A throwaway project with a tiny "t" layout: header = type, boat, species code;
# detail = type, species code, count.
make_root <- function(env = parent.frame()) {
  root <- withr::local_tempdir(.local_envir = env)
  dir.create(file.path(root, "layouts"))
  dir.create(file.path(root, "params"))
  layout <- function(...) {
    rows <- list(...)
    data.frame(valid_from = 2025, valid_to = NA,
               field = vapply(rows, `[[`, "", 1), start = vapply(rows, `[[`, 0, 2),
               end = vapply(rows, `[[`, 0, 3), type = vapply(rows, `[[`, "", 4),
               decimals = 0, sas_read = TRUE, note = "")
  }
  utils::write.csv(layout(list("v1", 1, 1, "integer"), list("nbpc", 2, 4, "integer"),
                          list("esp", 6, 6, "integer")),
                   file.path(root, "layouts", "t_header.csv"), row.names = FALSE, na = "")
  utils::write.csv(layout(list("v1", 1, 1, "integer"), list("esp", 3, 3, "integer"),
                          list("nb", 5, 6, "integer")),
                   file.path(root, "layouts", "t_detail.csv"), row.names = FALSE, na = "")
  writeLines(c("valid_from,valid_to,field,code,label", ",,esp,1,a", ",,esp,2,b"),
             file.path(root, "params", "code_lists.csv"))
  root
}

check <- function(lines, root) {
  path <- file.path(root, "raw.dat")
  writeLines(lines, path)
  suppressMessages(check_layout(path, "t", 2025, root))
}

test_that("a file that fits its layouts has no problems", {
  root <- make_root()
  out <- check(c("1123 1", "2 1 12", "2 1  3", "1456 2", "2 2  4"), root)

  expect_equal(nrow(out$problems), 0)
  expect_equal(names(out$problems)[1], "file")
  expect_true(all(out$summary$file == "raw.dat"))
  expect_equal(out$summary$values[out$summary$field == "nbpc"], "123 to 456")
})

test_that("each kind of problem is reported, all at once", {
  root <- make_root()
  out <- check(c("note", "1123 1 X", "2 1 1A", "2 3  3", "1456 2", "2 1  4"), root)
  found <- paste(out$problems$check, out$problems$field)

  expect_true(all(out$problems$file == "raw.dat"))
  expect_setequal(found, c("record type not 1 or 2 v1", "first line is not a header v1",
                           "text in uncovered column col 8", "invalid integer nb",
                           "code not in code_lists.csv esp",
                           "detail differs from its header esp"))
  expect_match(out$problems$examples[out$problems$field == "nb"], "line 3: '1A'")
})

test_that("another year's layouts can be tried on a file", {
  root <- make_root()
  path <- file.path(root, "raw.dat")
  writeLines(c("1123 1", "2 1 12"), path)

  expect_error(suppressMessages(check_layout(path, "t", 2010, root)), "No layout rows valid in 2010")
  expect_message(out <- check_layout(path, "t", 2010, root, layout_year = 2025),
                 "raw.dat \\(2010\\) with the t layouts of 2025: 1 headers, 1 details, 0 problem")
  expect_equal(nrow(out$problems), 0)
})

test_that("the 2025 raw files fit the 2025 layouts", {
  root <- testthat::test_path("..", "..")
  cfg <- load_config(2025, root = root)

  for (dataset in c("taille", "poids")) {
    out <- suppressMessages(check_layout(source_path(cfg, dataset), dataset, 2025, root))
    expect_equal(nrow(out$problems), 0)
  }
})
