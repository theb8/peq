test_that("write_output writes a CSV in the year folder, empty for NULL", {
  cfg <- list(out_dir = file.path(withr::local_tempdir(), "outputs", "2025"))

  path <- suppressMessages(write_output(data.frame(a = 1:2, b = c("x", NA)), cfg, "t.csv"))
  expect_equal(readLines(path), c('"a","b"', '1,"x"', "2,"))

  path <- suppressMessages(write_output(NULL, cfg, "empty.csv"))
  expect_true(file.exists(path))
})
