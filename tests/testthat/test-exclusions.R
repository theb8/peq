raw <- list(
  taille = list(
    header = data.frame(header_id = 1:2, line = c(1L, 5L), nbpc = c(176708L, 176147L),
                        no_ech = c(38L, 39L), trait = c(17L, 18L), date = "26/03/24"),
    detail = data.frame(header_id = c(1L, 1L, 1L, 2L), line = c(2L, 3L, 4L, 6L), v1 = 2L,
                        no_ech = c(38L, 38L, 38L, 39L),
                        date = c("26/03/24", "16/04/24", "16/04/24", "26/03/24"),
                        taille = c(89L, 89L, 95L, 100L), nb_vif = 1:4)),
  poids = list(
    header = data.frame(header_id = 1L, line = 1L, nbpc = 176708L, no_ech = 3L, date = "26/03/24"),
    detail = data.frame(header_id = c(1L, 1L), line = 2:3, v1 = 2L, no_ech = 3L, poids = c(10L, 12L)))
)
cfg <- list(sources = list(inputs = list(taille = list(path = "raw/petflq24.dat"),
                                         poids = list(path = "raw/petfpq24.dat"))))

excl <- function(...) {
  x <- data.frame(dataset = "taille", record = "detail", nbpc = NA_character_, no_ech = NA_character_,
                  trait = NA_character_, field = NA_character_, value = NA_character_,
                  n_expected = 1L, reason = "test", author = "me")
  args <- list(...)
  for (name in names(args)) x[[name]] <- args[[name]]
  x
}
by_date <- excl(nbpc = "176708", no_ech = "38", field = "date", value = "16/04/24", n_expected = 2L)

test_that("the lines selected are left out and logged with their raw file and line", {
  expect_message(out <- exclude_records(raw, by_date, cfg), "1 rows, 0 tows .* 2 other detail lines left out")

  expect_equal(out$raw$taille$detail$line, c(2L, 6L))
  expect_identical(out$raw$taille$header, raw$taille$header)
  expect_equal(out$raw$poids$detail, raw$poids$detail)

  expect_equal(out$log$file, rep("petflq24.dat", 2))
  expect_equal(out$log$line, 3:4)
  expect_equal(out$log$exclusion, c(2, 2))
  expect_equal(out$log$trait, c(17L, 17L))
  expect_equal(out$log$date_header, rep("26/03/24", 2))
  expect_equal(out$log$date, rep("16/04/24", 2))
  expect_equal(out$log$taille, c(89L, 95L))
  expect_equal(out$log$reason, rep("test", 2))
})

test_that("without field every line of the sample is left out; both datasets share one log", {
  both <- rbind(excl(no_ech = "39"), excl(dataset = "poids", field = "poids", value = "12"))
  out <- suppressMessages(exclude_records(raw, both, cfg))

  expect_equal(out$raw$taille$detail$line, 2:4)
  expect_equal(out$raw$poids$detail$poids, 10L)
  expect_equal(out$log$file, c("petflq24.dat", "petfpq24.dat"))
  expect_equal(out$log$poids, c(NA, 12L))
  expect_equal(out$log$taille, c(100L, NA))
})

test_that("record = header leaves out the tow with all its lines", {
  tow <- excl(record = "header", nbpc = "176708", field = "date", value = "26/03/24")
  out <- NULL
  expect_message(out <- exclude_records(raw, tow, cfg),
                 "1 tows or samples left out with their lines, 0 other")

  expect_equal(out$raw$taille$header$no_ech, 39L)
  expect_equal(out$raw$taille$detail$line, 6L)
  expect_equal(out$raw$poids, raw$poids)
  expect_equal(out$log$record, "header")
  expect_equal(out$log$line, 1L)
  expect_equal(out$log$n_detail, 3L)

  # a tow and single lines of another one, in the same log
  both <- rbind(tow, excl(no_ech = "39"))
  log <- suppressMessages(exclude_records(raw, both, cfg))$log
  expect_equal(log$n_detail, c(3L, NA))
  expect_equal(log$taille, c(NA, 100L))
})

test_that("a tow and its own lines cannot be left out twice, in either order", {
  tow <- excl(record = "header", no_ech = "38")
  expect_error(exclude_records(raw, rbind(tow, by_date), cfg), "another exclusion: 3, 4")
  expect_error(exclude_records(raw, rbind(by_date, tow), cfg), "another exclusion: 3, 4")
  expect_error(exclude_records(raw, rbind(tow, tow), cfg), "another exclusion: 1, 2, 3, 4")
  expect_error(exclude_records(raw, excl(record = "header", field = "taille", value = "89"), cfg),
               "unknown header field 'taille'")
})

test_that("no exclusion changes nothing", {
  out <- suppressMessages(exclude_records(raw, excl()[0, ], cfg))
  expect_equal(out$raw, raw)
  expect_null(out$log)
})

test_that("a wrong exclusion stops the run, all problems together", {
  bad <- rbind(excl(no_ech = "38", n_expected = 2L), excl(field = "speed", value = "1"),
               excl(dataset = "poids", trait = "1"))
  err <- tryCatch(exclude_records(raw, bad, cfg), error = conditionMessage)
  expect_match(err, "exclusion line 2 \\(taille detail\\): selects 3 record\\(s\\), n_expected = 2")
  expect_match(err, "exclusion line 3 \\(taille detail\\): unknown detail field 'speed'")
  expect_match(err, "key 'trait' does not exist in poids")

  expect_error(exclude_records(raw, rbind(by_date, excl(field = "taille", value = "95")), cfg),
               "already left out by another exclusion: 4")
  expect_error(exclude_records(raw["taille"], excl(dataset = "poids", no_ech = "3"), cfg),
               "no poids file this year")
})

test_that("read_exclusions checks each row", {
  cfg <- list(year_dir = withr::local_tempdir())
  expect_equal(nrow(read_exclusions(cfg)), 0)
  write <- function(...) writeLines(c(paste(exclusion_columns, collapse = ","), ...),
                                    file.path(cfg$year_dir, "exclusions.csv"))
  write()
  expect_equal(nrow(read_exclusions(cfg)), 0)

  write("taille,detail,176708,38,,date,16/04/24,42,other tow,me")
  x <- read_exclusions(cfg)
  expect_identical(x$n_expected, 42L)
  expect_equal(x$value, "16/04/24")
  expect_true(is.na(x$trait))

  write("tail,detail,1,,,,,1,why,me", "taille,detail,1,,,date,,1,why,me",
        "taille,header,,,,,,1,why,me", "taille,detail,1,,,,,0,why,me",
        "taille,detail,1,,,,,1,,me", "taille,tow,1,,,,,1,why,me")
  err <- tryCatch(read_exclusions(cfg), error = conditionMessage)
  expect_match(err, "dataset must be taille or poids \\(line\\(s\\) 2\\)")
  expect_match(err, "both field and value, or neither \\(line\\(s\\) 3\\)")
  expect_match(err, "at least one of nbpc, no_ech, trait, field \\(line\\(s\\) 4\\)")
  expect_match(err, "n_expected must be a positive integer \\(line\\(s\\) 5\\)")
  expect_match(err, "reason needed \\(line\\(s\\) 6\\)")
  expect_match(err, "record must be detail or header \\(line\\(s\\) 7\\)")
})
