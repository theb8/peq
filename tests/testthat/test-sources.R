# Builds a throwaway project with one input, one reference file and a sources.yml
# recording their current fingerprints.
make_project <- function(env = parent.frame()) {
  # the local .Renviron must not send the tests to the real data folder
  withr::local_envvar(PEQ_INPUT_ROOT = "", .local_envir = env)
  root <- withr::local_tempdir(.local_envir = env)
  raw <- file.path(root, "raw", "Echantillonnage", "data", "raw")
  dir.create(raw, recursive = TRUE)
  writeBin(charToRaw("1 header\r\n2 detail\r\n"), file.path(raw, "data.dat"))
  writeBin(charToRaw("reference"), file.path(raw, "ref.xlsx"))

  yaml::write_yaml(list(input_root = file.path(root, "raw"), output_dir = "outputs"),
                   file.path(root, "config.yml"))
  dir.create(file.path(root, "years", "2025"), recursive = TRUE)
  sources <- list(
    inputs = list(taille = source_entry("Echantillonnage/data/raw/data.dat",
                                        file_fingerprint(file.path(raw, "data.dat")), "input")),
    reference = list(landings = source_entry("Echantillonnage/data/raw/ref.xlsx",
                                             file_fingerprint(file.path(raw, "ref.xlsx"))))
  )
  write_sources(sources, file.path(root, "years", "2025", "sources.yml"))
  root
}

raw_file <- function(cfg, name) file.path(cfg$input_root, raw_data_dir, name)

test_that("check_sources passes when every file matches", {
  cfg <- load_config(2025, root = make_project())
  files <- suppressMessages(check_sources(cfg))

  expect_equal(files$status, c("ok", "ok"))
  expect_true(file.exists(source_path(cfg, "taille")))
})

test_that("a changed input stops the run with details and how to accept it", {
  cfg <- load_config(2025, root = make_project())
  writeBin(charToRaw("1 header\r\n2 DETAIL\r\n"), raw_file(cfg, "data.dat"))

  expect_error(check_sources(cfg), "taille \\(inputs\\): Echantillonnage/data/raw/data.dat -> CHANGED")
  expect_error(check_sources(cfg), "recorded: sha256 .*, 20 bytes\\n    found:    sha256")
  expect_error(check_sources(cfg), "accept_source\\(cfg")
})

test_that("a missing input stops the run", {
  cfg <- load_config(2025, root = make_project())
  file.remove(raw_file(cfg, "data.dat"))

  expect_error(check_sources(cfg), "-> MISSING")
})

test_that("a changed reference file only warns", {
  cfg <- load_config(2025, root = make_project())
  writeBin(charToRaw("re-saved in Excel"), raw_file(cfg, "ref.xlsx"))

  expect_warning(files <- suppressMessages(check_sources(cfg)),
                 "landings \\(reference\\).*CHANGED.*not inputs")
  expect_equal(files$status, c("ok", "changed"))
})

test_that("a text file whose line endings changed is accepted", {
  cfg <- load_config(2025, root = make_project())
  writeBin(charToRaw("1 header\n2 detail\n"), raw_file(cfg, "data.dat"))

  messages <- testthat::capture_messages(files <- check_sources(cfg))
  expect_match(paste(messages, collapse = ""), "OK, LINE ENDINGS DIFFER")
  expect_equal(files$status[1], "ok, line endings differ")
})

test_that("files are found whatever the letter case of their name", {
  cfg <- load_config(2025, root = make_project())
  file.rename(raw_file(cfg, "data.dat"), raw_file(cfg, "DATA.DAT"))

  expect_message(files <- check_sources(cfg), "sources: 2 of 2 files ok")
  expect_equal(basename(source_path(cfg, "taille")), "DATA.DAT")
})

test_that("accept_source records a reviewed change and its history", {
  root <- make_project()
  cfg <- load_config(2025, root = root)
  writeBin(charToRaw("1 header\r\n2 DETAIL\r\n"), raw_file(cfg, "data.dat"))
  previous <- cfg$sources$inputs$taille$sha256

  expect_error(accept_source(cfg, "taille"), "Give the reason")
  expect_error(accept_source(cfg, "nope", reason = "x"), "No 'nope'")
  suppressMessages(accept_source(cfg, "taille", reason = "corrected at the source", author = "me"))

  cfg <- load_config(2025, root = root)
  expect_equal(suppressMessages(check_sources(cfg))$status, c("ok", "ok"))
  change <- cfg$sources$inputs$taille$changes[[1]]
  expect_equal(change$previous_sha256, previous)
  expect_equal(change$reason, "corrected at the source")
  expect_equal(cfg$sources$inputs$taille$note, "input")
})

test_that("an input outside the raw data folder stops the run", {
  cfg <- load_config(2025, root = make_project())
  cfg$sources$inputs$taille$path <- "Echantillonnage/2025/data.dat"

  expect_error(check_sources(cfg), "taille \\(Echantillonnage/2025/data.dat\\)")
})

test_that("source_path fails on an unknown name", {
  cfg <- load_config(2025, root = make_project())
  expect_error(source_path(cfg, "nope"), "No 'nope'")
})

test_that("2025 sources match the archive", {
  cfg <- load_config(2025, root = testthat::test_path("..", ".."))
  expect_no_error(suppressMessages(check_sources(cfg)))
})
