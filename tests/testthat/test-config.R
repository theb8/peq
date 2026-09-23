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
