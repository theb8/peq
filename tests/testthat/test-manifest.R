# A throwaway project with one raw input, a params file and two outputs.
make_manifest_project <- function(env = parent.frame()) {
  root <- withr::local_tempdir(.local_envir = env)
  withr::local_envvar(PEQ_INPUT_ROOT = "", PEQ_ZIFF = "", PEQ_SURVEY_FITS = "",
                      .local_envir = env)
  raw <- file.path(root, "archive", raw_data_dir)
  dir.create(raw, recursive = TRUE)
  writeBin(charToRaw("1 header\r\n"), file.path(raw, "petflq24.dat"))
  yaml::write_yaml(list(input_root = file.path(root, "archive"), output_dir = "outputs",
                        input_encoding = "latin1", constants = list(ci_multiplier = 1.96)),
                   file.path(root, "config.yml"))
  dir.create(file.path(root, "params"))
  writeLines("valid_from,valid_to", file.path(root, "params", "zone_rules.csv"))
  dir.create(file.path(root, "years", "2024"), recursive = TRUE)
  write_sources(list(inputs = list(taille = source_entry(
    paste0(raw_data_dir, "/petflq24.dat"), file_fingerprint(file.path(raw, "petflq24.dat"))))),
    file.path(root, "years", "2024", "sources.yml"))
  root
}

test_that("the manifest records the run, its sources, project files and outputs", {
  root <- make_manifest_project()
  cfg <- load_config(2024, root)
  sources <- suppressMessages(check_sources(cfg))
  write_output(data.frame(a = 1), cfg, "new.csv") |> suppressMessages()
  stale <- file.path(cfg$out_dir, "old.csv")
  writeLines("a", stale)
  Sys.setFileTime(stale, cfg$started - 3600)

  expect_warning(path <- suppressMessages(write_manifest(cfg, sources)),
                 "1 file\\(s\\) .* not written by this run \\(older\\): old.csv")
  m <- yaml::read_yaml(path)

  expect_equal(m$run$year, 2024)
  expect_equal(m$config$constants$ci_multiplier, 1.96)
  expect_null(m$config$ziff_dir)
  expect_equal(m$sources$taille$status, "ok")
  expect_equal(m$sources$taille$sha256, cfg$sources$inputs$taille$sha256)
  expect_setequal(names(m$project_files), c("params/zone_rules.csv", "years/2024/sources.yml"))
  expect_true(m$outputs$new.csv$written_by_this_run)
  expect_false(m$outputs$old.csv$written_by_this_run)
  expect_equal(m$outputs$new.csv$sha256, unname(tools::sha256sum(file.path(cfg$out_dir, "new.csv"))))
  expect_null(m$outputs$manifest.yml)
  expect_equal(m$git$commit, "unknown")
})

test_that("without the git program, the commit is read from .git", {
  root <- withr::local_tempdir()
  dir.create(file.path(root, ".git", "refs", "heads"), recursive = TRUE)
  writeLines("ref: refs/heads/main", file.path(root, ".git", "HEAD"))
  writeLines("abc123", file.path(root, ".git", "refs", "heads", "main"))

  state <- git_state(root, use_cli = FALSE)
  expect_equal(state$commit, "abc123")
  expect_equal(state$branch, "main")
  expect_match(state$note, "uncommitted changes unknown")

  file.remove(file.path(root, ".git", "refs", "heads", "main"))
  writeLines(c("# pack-refs", "def456 refs/heads/main"), file.path(root, ".git", "packed-refs"))
  expect_equal(git_state(root, use_cli = FALSE)$commit, "def456")
})

test_that("the git state of this project has its commit", {
  skip_if_not(nzchar(Sys.which("git")))
  state <- git_state(testthat::test_path("..", ".."))
  expect_match(state$commit, "^[0-9a-f]{40}$")
})
