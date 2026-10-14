test_that("load_config resolves paths for a year", {
  root <- testthat::test_path("..", "..")
  cfg <- load_config(2025, root = root)

  expect_identical(cfg$year, 2025L)
  expect_true(dir.exists(cfg$input_root))
  expect_match(cfg$out_dir, "outputs/2025$")
  expect_equal(cfg$constants$shell_to_muscle, 8.3)
})

test_that("load_config rejects invalid years", {
  root <- testthat::test_path("..", "..")
  expect_error(load_config("abc", root = root), "Invalid year")
  expect_error(load_config(1900, root = root), "Invalid year")
})

with_input_root <- function(value, code) {
  old <- Sys.getenv("PEQ_INPUT_ROOT", unset = NA)
  on.exit(if (is.na(old)) Sys.unsetenv("PEQ_INPUT_ROOT") else Sys.setenv(PEQ_INPUT_ROOT = old))
  if (is.na(value)) Sys.unsetenv("PEQ_INPUT_ROOT") else Sys.setenv(PEQ_INPUT_ROOT = value)
  code
}

test_that("PEQ_INPUT_ROOT overrides input_root from config.yml", {
  dir <- tempfile("input_root")
  dir.create(dir)
  on.exit(unlink(dir, recursive = TRUE))

  expect_identical(with_input_root(dir, resolve_input_root("~/nowhere")), normalizePath(dir))
  expect_identical(with_input_root("", resolve_input_root(dir)), normalizePath(dir))
  expect_identical(with_input_root(NA, resolve_input_root(dir)), normalizePath(dir))
})

test_that("a missing input root names where it came from", {
  missing <- file.path(tempdir(), "no-such-input-root")
  expect_error(with_input_root(missing, resolve_input_root(".")), "from PEQ_INPUT_ROOT")
  expect_error(with_input_root(NA, resolve_input_root(missing)), "from input_root in config.yml")
})
