header <- data.frame(
  line = c(1L, 10L, 20L, 30L),
  nbpc = c(137520L, 137520L, 176089L, 176089L),
  no_ech = c(1L, 2L, 3L, 3L),
  trait = c(1L, 2L, 1L, 2L),
  vitesse = c(2.3, NA, 2.5, 2.5),
  larg_m = c(3.1, 3.1, 4.9, 4.9),
  quad = c(NA, NA, "GX04", "GX04")
)

corr <- function(...) {
  x <- data.frame(dataset = "taille", nbpc = NA_character_, no_ech = NA_character_,
                  trait = NA_character_, field = NA_character_, old_value = NA_character_,
                  new_value = NA_character_, n_expected = 1L, reason = "test", author = "me")
  args <- list(...)
  for (name in names(args)) x[[name]] <- args[[name]]
  x
}

test_that("a correction sets the field on the matching record and is logged", {
  out <- apply_corrections(header, corr(nbpc = "137520", trait = "2", field = "vitesse",
                                        new_value = "2.3"), "taille")

  expect_equal(out$data$vitesse, c(2.3, 2.3, 2.5, 2.5))
  expect_equal(nrow(out$log), 1)
  expect_equal(out$log$line, 10L)
  expect_equal(out$log$correction, 2)
  expect_true(is.na(out$log$old_value))
})

test_that("blank key columns are wildcards", {
  out <- apply_corrections(header, corr(nbpc = "176089", field = "larg_m", old_value = "4.9",
                                        new_value = "4.8", n_expected = 2L), "taille")

  expect_equal(out$data$larg_m, c(3.1, 3.1, 4.8, 4.8))
  expect_equal(nrow(out$log), 2)
})

test_that("a key matching a different number of records than n_expected stops", {
  expect_error(apply_corrections(header, corr(nbpc = "999999", field = "vitesse",
                                              new_value = "3"), "taille"),
               "matches 0 record\\(s\\), n_expected = 1")
  expect_error(apply_corrections(header, corr(nbpc = "176089", field = "larg_m",
                                              old_value = "4.9", new_value = "4.8"), "taille"),
               "matches 2 record\\(s\\), n_expected = 1")
})

test_that("a current value different from old_value stops (blank = must be missing)", {
  # Legacy 'if nbpc=137520 then vitesse=3' would overwrite a recorded speed
  expect_error(apply_corrections(header, corr(nbpc = "137520", field = "vitesse",
                                              new_value = "3", n_expected = 2L), "taille"),
               "differs from old_value '' at line\\(s\\) 1 \\(current: 2.3\\)")
  expect_error(apply_corrections(header, corr(nbpc = "176089", trait = "1", field = "larg_m",
                                              old_value = "3.3", new_value = "3.5"), "taille"),
               "differs from old_value '3.3'")
})

test_that("character fields are corrected too", {
  out <- apply_corrections(header, corr(nbpc = "137520", no_ech = "1", field = "quad",
                                        new_value = "HD50"), "taille")
  expect_equal(out$data$quad, c("HD50", NA, "GX04", "GX04"))
})

test_that("invalid fields, keys and values stop", {
  expect_error(apply_corrections(header, corr(nbpc = "137520", trait = "1", field = "speed",
                                              new_value = "3"), "taille"),
               "unknown field 'speed'")
  expect_error(apply_corrections(header[, -4], corr(nbpc = "137520", trait = "1",
                                                    field = "vitesse", new_value = "3"), "taille"),
               "key 'trait' does not exist")
  expect_error(apply_corrections(header, corr(nbpc = "137520", trait = "2", field = "vitesse",
                                              new_value = "fast"), "taille"),
               "'fast' is not a valid numeric")
  expect_error(apply_corrections(header, corr(nbpc = "1375.20", field = "vitesse",
                                              new_value = "3"), "taille"),
               "'1375.20' is not a valid integer")
})

test_that("all problems are reported together", {
  two <- rbind(corr(nbpc = "999999", field = "vitesse", new_value = "3"),
               corr(nbpc = "137520", trait = "1", field = "speed", new_value = "3"))
  expect_error(apply_corrections(header, two, "taille"),
               "row 2 .*\\n.*row 3 .*unknown field")
})

test_that("corrections of another dataset are ignored", {
  out <- apply_corrections(header, corr(dataset = "poids", nbpc = "999999", field = "x"), "taille")
  expect_identical(out$data, header)
  expect_null(out$log)
})

test_that("read_corrections reads blanks as NA and checks n_expected", {
  cfg <- list(year_dir = withr::local_tempdir())
  expect_equal(nrow(read_corrections(cfg)), 0)

  writeLines(c(paste(correction_columns, collapse = ","),
               "taille,137520,,29,vitesse,,2.3,1,boat speed,me"),
             file.path(cfg$year_dir, "corrections.csv"))
  x <- read_corrections(cfg)
  expect_true(is.na(x$no_ech))
  expect_true(is.na(x$old_value))
  expect_identical(x$n_expected, 1L)

  writeLines(c(paste(correction_columns, collapse = ","),
               "taille,137520,,29,vitesse,,2.3,,boat speed,me"),
             file.path(cfg$year_dir, "corrections.csv"))
  expect_error(read_corrections(cfg), "n_expected must be a positive integer \\(row\\(s\\) 2\\)")
})

test_that("correct_all corrects the headers of each dataset and combines the logs", {
  raw <- list(taille = list(header = header, detail = data.frame()),
              poids = list(header = header[, c("line", "nbpc", "no_ech", "quad")],
                           detail = data.frame()))
  corrections <- rbind(corr(nbpc = "137520", trait = "2", field = "vitesse", new_value = "2.3"),
                       corr(dataset = "poids", nbpc = "137520", field = "quad",
                            new_value = "HD50", n_expected = 2L))

  out <- suppressMessages(correct_all(raw, corrections))
  expect_equal(out$raw$taille$header$vitesse[2], 2.3)
  expect_equal(out$raw$poids$header$quad[1:2], c("HD50", "HD50"))
  expect_equal(nrow(out$log), 3)
  expect_true(all(is.na(out$log$trait[out$log$dataset == "poids"])))
})
