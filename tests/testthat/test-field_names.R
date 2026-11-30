root <- testthat::test_path("..", "..")

test_that("every field of every layout has a translation", {
  field_names <- read_field_names(root)
  layout_fields <- unlist(lapply(list.files(file.path(root, "layouts"), full.names = TRUE),
                                 function(f) utils::read.csv(f)$field))
  added_by_read <- c("header_id", "line")

  expect_setequal(setdiff(c(layout_fields, added_by_read), field_names$field), character(0))
})

test_that("translate_names renames known columns and keeps the others", {
  field_names <- read_field_names(root)
  x <- data.frame(quad = "GX04", esp = 1L, other = 2)

  expect_named(translate_names(x, field_names), c("fond", "code_esp", "other"))
})

test_that("read_field_names stops on duplicated fields or names", {
  dir <- withr::local_tempdir()
  dir.create(file.path(dir, "params"))
  writeLines(c("field,name,label,unit", "quad,fond,,", "zone,fond,,"),
             file.path(dir, "params", "field_names.csv"))

  expect_error(read_field_names(dir), "name defined more than once: fond")
})

test_that("2025 raw tables translate without duplicate names", {
  field_names <- read_field_names(root)
  raw <- suppressMessages(read_all_raw(load_config(2025, root = root)))

  for (dataset in names(raw)) {
    for (record in c("header", "detail")) {
      translated <- names(translate_names(raw[[dataset]][[record]], field_names))
      expect_false(any(duplicated(translated)))
    }
  }
})
