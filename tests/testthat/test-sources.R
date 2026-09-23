# Builds a throwaway project with one raw file and a sources.yml.
make_project <- function(sha256) {
  root <- withr::local_tempdir(.local_envir = parent.frame())
  raw <- file.path(root, "raw")
  dir.create(file.path(raw, "Echantillonnage"), recursive = TRUE)
  writeLines("1 header", file.path(raw, "Echantillonnage", "data.dat"))
  if (is.null(sha256)) {
    sha256 <- unname(tools::sha256sum(file.path(raw, "Echantillonnage", "data.dat")))
  }

  yaml::write_yaml(list(input_root = raw, output_dir = "outputs"),
                   file.path(root, "config.yml"))
  dir.create(file.path(root, "years", "2025"), recursive = TRUE)
  yaml::write_yaml(
    list(inputs = list(taille = list(path = "Echantillonnage/data.dat", sha256 = sha256))),
    file.path(root, "years", "2025", "sources.yml")
  )
  root
}

test_that("check_sources passes when checksums match", {
  cfg <- load_config(2025, root = make_project(sha256 = NULL))
  files <- check_sources(cfg)

  expect_equal(nrow(files), 1)
  expect_true(file.exists(source_path(cfg, "taille")))
})

test_that("check_sources fails on a changed file", {
  cfg <- load_config(2025, root = make_project(sha256 = "0000"))
  expect_error(check_sources(cfg), "sha256 mismatch: Echantillonnage/data.dat")
})

test_that("check_sources fails on a missing file", {
  root <- make_project(sha256 = NULL)
  cfg <- load_config(2025, root = root)
  file.remove(file.path(cfg$input_root, "Echantillonnage", "data.dat"))
  expect_error(check_sources(cfg), "missing: Echantillonnage/data.dat")
})

test_that("source_path fails on an unknown name", {
  cfg <- load_config(2025, root = make_project(sha256 = NULL))
  expect_error(source_path(cfg, "nope"), "No 'nope'")
})

test_that("2025 sources match the archive", {
  cfg <- load_config(2025, root = testthat::test_path("..", ".."))
  expect_no_error(check_sources(cfg))
})
