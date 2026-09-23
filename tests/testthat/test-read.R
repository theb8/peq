layout <- data.frame(
  field = c("id", "x", "y", "code"),
  start = c(1, 4, 9, 13),
  end = c(2, 7, 11, 13),
  type = c("integer", "double", "double", "character"),
  decimals = c(0, 2, 1, 0)
)

test_that("parse_fields applies implied decimals only without a decimal point", {
  out <- parse_fields(c("12 0753 5.2 M", " 3 7.53  52 C"), layout)

  expect_identical(out$id, c(12L, 3L))
  expect_equal(out$x, c(7.53, 7.53))
  expect_equal(out$y, c(5.2, 5.2))
  expect_identical(out$code, c("M", "C"))
})

test_that("parse_fields turns blank fields into NA", {
  out <- parse_fields(c("12           ", "1"), layout)

  expect_true(all(is.na(out$x)))
  expect_true(all(is.na(out$code)))
})

test_that("parse_fields stops on invalid numbers with line numbers", {
  expect_error(parse_fields("12 07A3 5.2 M", layout, line_no = 7),
               "Invalid double in field 'x' .* line\\(s\\) 7")
  expect_error(parse_fields("1. 0753 5.2 M", layout), "Invalid integer in field 'id'")
})

test_that("valid_in keeps rows valid in the year", {
  x <- data.frame(valid_from = c(NA, 2000, 2010, 2020), valid_to = c(1999, 2009, NA, NA))

  expect_equal(nrow(valid_in(x, 2005)), 1)
  expect_equal(nrow(valid_in(x, 2025)), 2)
  expect_equal(nrow(valid_in(x, 1990)), 1)
})

test_that("read_layout stops on a field defined twice for a year", {
  root <- withr::local_tempdir()
  dir.create(file.path(root, "layouts"))
  write.csv(data.frame(valid_from = c(2020, 2024), valid_to = NA, field = "a", start = 1, end = 2,
                       type = "integer", decimals = 0, sas_read = TRUE, note = ""),
            file.path(root, "layouts", "t_header.csv"), row.names = FALSE, na = "")

  expect_equal(nrow(read_layout("t", "header", 2022, root)), 1)
  expect_error(read_layout("t", "header", 2025, root), "defined more than once")
})

test_that("2025 raw files read with the expected record counts", {
  cfg <- load_config(2025, root = testthat::test_path("..", ".."))

  taille <- read_raw(cfg, "taille")
  expect_equal(nrow(taille$header), 35)
  expect_equal(nrow(taille$detail), 1318)
  expect_setequal(unique(taille$header$typ_deb), c("M", "C"))

  poids <- read_raw(cfg, "poids")
  expect_equal(nrow(poids$header), 11)
  expect_equal(nrow(poids$detail), 266)
})

test_that("2025 detail records match their header", {
  cfg <- load_config(2025, root = testthat::test_path("..", ".."))

  for (dataset in c("taille", "poids")) {
    x <- read_raw(cfg, dataset)
    h <- x$header[match(x$detail$header_id, x$header$header_id), ]
    expect_identical(x$detail$no_ech, h$no_ech)
    expect_identical(x$detail$esp, h$esp)
    expect_identical(x$detail$date, sprintf("%02d/%02d/%02d", h$jour, h$mois, h$an))
  }
})
