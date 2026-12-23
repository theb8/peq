# A throwaway project: tiny taille/poids layouts (header = type, boat; detail =
# type, count), valid from 2025, and a raw data folder.
make_start_project <- function(env = parent.frame(), raw_files = c("petflq24.dat", "petfpq24.dat")) {
  root <- withr::local_tempdir(.local_envir = env)
  withr::local_envvar(PEQ_INPUT_ROOT = "", .local_envir = env)
  raw <- file.path(root, "archive", raw_data_dir)
  dir.create(raw, recursive = TRUE)
  dir.create(file.path(root, "layouts"))
  dir.create(file.path(root, "params"))
  yaml::write_yaml(list(input_root = file.path(root, "archive"), output_dir = "outputs",
                        input_encoding = "latin1"), file.path(root, "config.yml"))
  writeLines("valid_from,valid_to,field,code,label", file.path(root, "params", "code_lists.csv"))

  rows <- function(field, start, end) {
    data.frame(valid_from = 2025, valid_to = NA, field = field, start = start, end = end,
               type = "integer", decimals = 0, sas_read = TRUE, note = "")
  }
  for (dataset in c("taille", "poids")) {
    utils::write.csv(rows(c("v1", "nbpc"), c(1, 2), c(1, 4)),
                     file.path(root, "layouts", paste0(dataset, "_header.csv")),
                     row.names = FALSE, na = "")
    utils::write.csv(rows(c("v1", "nb"), c(1, 3), c(1, 4)),
                     file.path(root, "layouts", paste0(dataset, "_detail.csv")),
                     row.names = FALSE, na = "")
  }
  for (name in raw_files) {
    writeBin(charToRaw("1123\r\n2 12\r\n"), file.path(raw, name))
  }
  root
}

start <- function(root, ...) suppressMessages(start_year(2024, root = root, ...))

test_that("start_year writes sources.yml, the empty CSVs and the layout check", {
  root <- make_start_project(raw_files = c("PETFLQ24.DAT", "petfpq24.dat"))
  out <- start(root)

  cfg <- load_config(2024, root)
  expect_equal(cfg$sources$inputs$taille$path, "Echantillonnage/data/raw/PETFLQ24.DAT")
  expect_equal(cfg$sources$inputs$poids$path, "Echantillonnage/data/raw/petfpq24.dat")
  expect_equal(suppressMessages(check_sources(cfg))$status, c("ok", "ok"))

  expect_equal(readLines(file.path(cfg$year_dir, "pooling.csv")),
               paste(pooling_columns, collapse = ","))
  expect_equal(readLines(file.path(cfg$year_dir, "landings.csv")),
               paste(landings_columns, collapse = ","))
  expect_equal(nrow(read_corrections(cfg)), 0)
  expect_equal(readLines(file.path(cfg$year_dir, "exclusions.csv")),
               paste(exclusion_columns, collapse = ","))

  expect_equal(nrow(out$layout_checks$taille$problems), 0)
  expect_true(file.exists(file.path(cfg$out_dir, "check_layout_taille_summary.csv")))
  expect_true(file.exists(file.path(cfg$out_dir, "check_layout_poids_problems.csv")))
})

test_that("start_year says which layouts were used and what is left to do", {
  root <- make_start_project()
  messages <- paste(testthat::capture_messages(start_year(2024, root = root)), collapse = "")

  expect_match(messages, "No taille layouts valid in 2024 yet: checked with those of 2025")
  expect_match(messages, "Still to do for 2024")
  expect_match(messages, "taille: 0 problem\\(s\\) with the layouts of 2025")
})

test_that("start_year never overwrites a year", {
  root <- make_start_project()
  start(root)
  expect_error(start(root), "already exists")
})

test_that("a year without port file has only the at-sea input", {
  root <- make_start_project(raw_files = "petflq24.dat")
  expect_message(start_year(2024, root = root), "no petfpq24.dat")

  expect_equal(names(load_config(2024, root)$sources$inputs), "taille")
})

test_that("a missing at-sea file stops before anything is written", {
  root <- make_start_project(raw_files = "petfpq24.dat")

  expect_error(start(root), "petflq24.dat not found")
  expect_false(dir.exists(file.path(root, "years", "2024")))
})

test_that("other files of the year are listed, not used, unless chosen", {
  raw_files <- c("petflq24.dat", "Petflq24_IDM.DAT", "PETFLQQ24.DAT", "petflq240.dat")
  root <- make_start_project(raw_files = raw_files)
  messages <- paste(testthat::capture_messages(start_year(2024, root = root)), collapse = "")
  expect_match(messages, "taille: other file\\(s\\) for 2024 not used: [^\n]*Petflq24_IDM.DAT")
  expect_match(messages, "not used: [^\n]*PETFLQQ24.DAT")
  expect_no_match(messages, "petflq240")
  expect_equal(load_config(2024, root)$sources$inputs$taille$path,
               "Echantillonnage/data/raw/petflq24.dat")

  root <- make_start_project(raw_files = raw_files)
  start(root, files = c(taille = "petflq24_idm.dat"))
  expect_equal(load_config(2024, root)$sources$inputs$taille$path,
               "Echantillonnage/data/raw/Petflq24_IDM.DAT")

  root <- make_start_project(raw_files = raw_files)
  expect_error(start(root, files = c(port = "x.dat")), "files: give names")
})

test_that("nearest_layout_year picks the year, else the closest year with layouts", {
  root <- make_start_project()
  expect_equal(nearest_layout_year("taille", 2010, root), 2025L)

  for (record in c("header", "detail")) {
    file <- file.path(root, "layouts", paste0("taille_", record, ".csv"))
    x <- utils::read.csv(file)
    old <- x
    old$valid_from <- 2000
    old$valid_to <- 2009
    utils::write.csv(rbind(x, old), file, row.names = FALSE, na = "")
  }
  expect_equal(nearest_layout_year("taille", 2005, root), 2005L)
  expect_equal(nearest_layout_year("taille", 2015, root), 2009L)
  expect_equal(nearest_layout_year("taille", 2020, root), 2025L)
})
