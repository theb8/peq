header <- "valid_from,valid_to,zone,esp,step,s_zone,slope,intercept,status,origin,fit_id,source,updated"

# Throwaway project: params/length_weight.csv from `lines`, survey fit files from `fits`
# (list of data frames named by path relative to the fit folder, subfolders allowed).
lw_project <- function(lines, fits = NULL, env = parent.frame()) {
  root <- withr::local_tempdir(.local_envir = env)
  dir.create(file.path(root, "params"))
  writeLines(c(header, lines), file.path(root, "params", "length_weight.csv"), useBytes = TRUE)
  fit_dir <- file.path(root, "fits")
  dir.create(fit_dir)
  for (name in names(fits)) {
    dir.create(dirname(file.path(fit_dir, name)), recursive = TRUE, showWarnings = FALSE)
    utils::write.csv(fits[[name]], file.path(fit_dir, name), row.names = FALSE)
  }
  writeLines(c("valid_from,valid_to,order,zone,result,result_field,note",
               "2025,,10,20F,20A,,borrow", "2025,,99,,,zone,own"),
             file.path(root, "params", "lw_zone_rules.csv"))
  withr::local_envvar(PEQ_SURVEY_FITS = "", .local_envir = env)
  list(year = 2025, root = root, survey_fits = fit_dir,
       constants = list(length_weight = list(max_gap = 2, min_r2 = 0.9, min_n = 10,
                                             slope_min = 2.5, slope_max = 3.5)))
}

fit_2022 <- data.frame(fit_id = c("2022_20A_global_G", "2022_20A_Centre_G"), annee = 2022,
                       zone = "20A", s_zone = c("global", "Centre"), espece = "G", esp = 1L,
                       intercept = c(-11.7, -11.86752), slope = c(3.15, 3.180521),
                       n = 200L, r2 = 0.98)

test_that("in-use relations of the year and step; blank step serves both steps", {
  cfg <- lw_project(c("2025,,20A,1,2,,3.1,-11.5,in_use,legacy_sas,,step 2,",
                      "2025,,20A,1,3,,3.2,-11.6,in_use,legacy_sas,,step 3,",
                      "2025,,20A,1,,,3.0,-11.0,archived,legacy_sas,,old,",
                      "2025,,19A,2,,,2.9,-10.4,in_use,legacy_sas,,both,",
                      "2020,2024,19A,1,2,,3.0,-11.2,in_use,legacy_sas,,before 2025,"))
  s2 <- read_length_weight(cfg, 2)
  s3 <- read_length_weight(cfg, 3)
  expect_equal(paste(s2$zone, s2$esp, s2$slope), c("20A 1 3.1", "19A 2 2.9"))
  expect_equal(paste(s3$zone, s3$esp, s3$slope), c("20A 1 3.2", "19A 2 2.9"))
  expect_error(read_length_weight(modifyList(cfg, list(year = 2019)), 2), "No length-weight")
})

test_that("two relations in use for the same zone, species and step stop the run", {
  cfg <- lw_project(c("2025,,20A,1,2,,3.1,-11.5,in_use,legacy_sas,,a,",
                      "2025,,20A,1,,,3.2,-11.6,in_use,legacy_sas,,b,"))
  expect_error(read_length_weight(cfg, 2), "more than one legacy_sas relation in use for 20A 1 \\(line\\(s\\) 2, 3\\)")
})

test_that("invalid rows stop the run with their line numbers", {
  cfg <- lw_project(c("2025,,20A,1,2,,3.1,-11.5,used,legacy_sas,,a,",
                      "2025,,20A,3,4,,3.1,,in_use,legacy_sas,,a,",
                      "2025,,20F,1,2,,3.1,-11.5,in_use,survey_fit,,a,",
                      "2025,,20F,2,2,,3.1,-11.5,in_use,legacy_sas,2022_20A_global_I,a,"))
  expect_error(read_length_weight(cfg, 2), "status must be in_use or archived \\(line\\(s\\) 2\\)")
  expect_error(read_length_weight(cfg, 2), "esp must be 1 or 2 \\(line\\(s\\) 3\\)")
  expect_error(read_length_weight(cfg, 2), "step must be 2, 3 or blank \\(line\\(s\\) 3\\)")
  expect_error(read_length_weight(cfg, 2), "slope and intercept needed.*line\\(s\\) 3\\)")
  expect_error(read_length_weight(cfg, 2), "survey_fit row needs its fit_id \\(line\\(s\\) 4\\)")
  expect_error(read_length_weight(cfg, 2), "legacy_sas row has no fit_id \\(line\\(s\\) 5\\)")
  expect_error(read_length_weight(cfg, 2), "step must be blank \\(line\\(s\\) 4\\)")
})

test_that("survey_fit rows are checked against the survey export", {
  ok <- "2025,,20A,1,,Centre,3.180521,-11.86752,in_use,survey_fit,2022_20A_Centre_G,export,"
  cfg <- lw_project(ok, list(lw_fits_2022.csv = fit_2022))
  expect_equal(read_length_weight(cfg, 2)$fit_id, "2022_20A_Centre_G")

  cfg <- lw_project(sub("-11.86752", "-11.8", ok), list(lw_fits_2022.csv = fit_2022))
  expect_error(read_length_weight(cfg, 2), "values differ.*update_length_weight\\(cfg, c\\(\"2022_20A_Centre_G\"\\)")

  cfg <- lw_project(sub("Centre_G", "Ouest_G", ok), list(lw_fits_2022.csv = fit_2022))
  expect_error(read_length_weight(cfg, 2), "not in the survey export: line 2 \\(2022_20A_Ouest_G\\)")

  cfg <- lw_project(sub("20A,1,", "20A,2,", ok), list(lw_fits_2022.csv = fit_2022))
  expect_error(read_length_weight(cfg, 2), "other species")

  cfg <- lw_project(ok, list(lw_fits_2022.csv = fit_2022, lw_fits_2022b.csv = fit_2022))
  expect_error(read_length_weight(cfg, 2), "more than once")

  # nested tree as on S: (Output_R/<region>/<zone>/<year>/): found in subfolders
  cfg <- lw_project(ok, list(`Iles/20A/2022/lw_fits_2022_20A.csv` = fit_2022))
  expect_equal(nrow(read_length_weight(cfg, 2)), 1)
  # a stale copy in another subfolder is a duplicate fit_id, reported with its path
  cfg <- lw_project(ok, list(`Iles/20A/2022/lw_fits_2022_20A.csv` = fit_2022,
                             `old/lw_fits_2022_20A.csv` = fit_2022))
  expect_error(read_length_weight(cfg, 2), "old/lw_fits_2022_20A.csv")

  cfg <- lw_project(ok)
  cfg$survey_fits <- NULL
  expect_error(read_length_weight(cfg, 2), "PEQ_SURVEY_FITS")
})

test_that("legacy rows need no survey export; archived survey rows are not checked by a run", {
  cfg <- lw_project(c("2025,,20A,1,,,3.1,-11.5,in_use,legacy_sas,,a,",
                      ",,20A,1,,,3.0,-11.0,archived,survey_fit,1999_20A_global_G,gone,"))
  cfg$survey_fits <- NULL
  expect_equal(nrow(read_length_weight(cfg, 2)), 1)
  expect_error(check_length_weight(cfg), "PEQ_SURVEY_FITS")   # the full check sees it
})

test_that("update_length_weight copies the refit into every row of that fit only", {
  cfg <- lw_project(c("2025,,20A,1,2,global,3.11275,-11.51698,archived,legacy_sas,,\"SAS, step 2\",",
                      "2025,,20A,1,,Centre,3.1,-11.8,in_use,survey_fit,2022_20A_Centre_G,export,",
                      "2025,,20F,1,,Centre,3.1,-11.8,in_use,survey_fit,2022_20A_Centre_G,export,",
                      "2025,,20A,2,,global,3.2,-11.6,in_use,survey_fit,2022_20A_global_G,export,"),
                    list(lw_fits_2022.csv = fit_2022))
  expect_error(read_length_weight(cfg, 2), "values differ")
  expect_error(update_length_weight(cfg, "2022_20A_Centre_G"), "reason")
  expect_error(update_length_weight(cfg, "2022_20A_Ouest_G", reason = "x"), "No survey_fit row")

  suppressMessages(update_length_weight(cfg, "2022_20A_Centre_G", reason = "refit", author = "me"))
  lw <- read_length_weight_file(cfg$root)
  expect_equal(lw$slope, c(3.11275, 3.180521, 3.180521, 3.2))
  expect_equal(lw$intercept, c(-11.51698, -11.86752, -11.86752, -11.6))
  expect_equal(lw$updated, c(NA, rep(paste0(format(Sys.Date()), ": refit (me)"), 2), NA))
  expect_equal(lw$source[1], "SAS, step 2")
  expect_error(check_length_weight(cfg), "2022_20A_global_G")  # other fit untouched
})

test_that("params/length_weight.csv: 2025 SAS relations of steps 2 and 3", {
  cfg <- list(year = 2025, root = test_path("..", ".."), use_survey_fits = FALSE)
  s2 <- read_length_weight(cfg, 2)
  s3 <- read_length_weight(cfg, 3)
  expect_setequal(unique(s2$zone), c("19A", "20A", "20F"))
  expect_equal(s3$slope[s3$zone == "20A" & s3$esp == 1], 3.14212)
  expect_true(all(c("16A1", "16F", "18A", "18B1") %in% s3$zone))
})

# Survey export for the selection tests: 20A giant 2024 and 2026 (and a 2026
# sub-zone fit, never used), 16E Iceland 2025, 16F Iceland 2022 (3 years away).
fits_sel <- data.frame(
  fit_id = c("2024_20A_global_G", "2026_20A_global_G", "2026_20A_Centre_G", "2025_16E_global_I",
             "2022_16F_global_I"),
  annee = c(2024, 2026, 2026, 2025, 2022), zone = c("20A", "20A", "20A", "16E", "16F"),
  s_zone = c("global", "global", "Centre", "global", "global"), espece = c("G", "G", "G", "I", "I"),
  esp = c(1L, 1L, 1L, 2L, 2L), intercept = c(-12.0, -12.1, -11.8, -11.1, -10.6),
  slope = c(3.20, 3.24, 3.19, 3.10, 2.92), n = 300L, r2 = 0.98)
legacy_sel <- c("2025,,20A,1,2,global,3.11,-11.5,in_use,legacy_sas,,step 2,",
                "2025,,20A,1,3,global,3.14,-11.7,in_use,legacy_sas,,step 3,",
                "2025,,20A,2,,global,2.95,-10.46,in_use,legacy_sas,,both,",
                "2025,,20F,1,,global,3.14,-11.7,in_use,legacy_sas,,both,",
                "2025,,16F,2,3,C,2.97,-10.55,in_use,legacy_sas,,step 3,",
                "2025,,16E,2,3,Ext,3.1,-11.23,in_use,legacy_sas,,step 3,")

test_that("a survey_fit row replaces the SAS values of its zone and species in both steps", {
  rows <- c(legacy_sel[1:2], "2025,2025,20A,1,,global,3.2,-12,in_use,survey_fit,2024_20A_global_G,sel,")
  cfg <- lw_project(rows, list(lw_fits_sel.csv = fits_sel))
  for (step in 2:3) {
    lw <- read_length_weight(cfg, step)
    expect_equal(lw$fit_id, "2024_20A_global_G")
  }
  cfg$use_survey_fits <- FALSE                    # parity tests: SAS values only
  expect_equal(read_length_weight(cfg, 3)$slope, 3.14)
  expect_equal(read_length_weight(modifyList(cfg, list(year = 2026, use_survey_fits = TRUE)), 3)$slope,
               3.14)                              # the fit row is valid in 2025 only
})

test_that("a mean of two fits is checked against both", {
  row <- "2025,2025,20A,1,,global,3.22,-12.05,in_use,survey_fit,2024_20A_global_G + 2026_20A_global_G,sel,"
  cfg <- lw_project(row, list(lw_fits_sel.csv = fits_sel))
  expect_equal(read_length_weight(cfg, 2)$slope, 3.22)

  cfg <- lw_project(sub("3.22", "3.2", row), list(lw_fits_sel.csv = fits_sel))
  expect_error(read_length_weight(cfg, 2), "values differ.*3.2 / -12.05 vs 3.22 / -12.05")
  cfg <- lw_project(sub("2026_20A", "2027_20A", row), list(lw_fits_sel.csv = fits_sel))
  expect_error(read_length_weight(cfg, 2), "not in the survey export")
})

test_that("an implausible fit stops the run", {
  bad <- fits_sel
  bad$r2[1] <- 0.02
  bad$slope[1] <- -0.2
  row <- "2025,2025,20A,1,,global,-0.2,-12,in_use,survey_fit,2024_20A_global_G,sel,"
  cfg <- lw_project(row, list(lw_fits_sel.csv = bad))
  expect_error(read_length_weight(cfg, 2),
               "implausible survey fit 2024_20A_global_G \\(lw_fits_sel.csv\\): r2 0.02 < 0.9, slope -0.2 outside 2.5-3.5")

  cfg$constants <- NULL
  expect_error(read_length_weight(cfg, 2), "config.yml: constants: length_weight: missing max_gap")
})

test_that("select_length_weight: same year, else closest within 2 years (mean on a tie), else SAS", {
  cfg <- lw_project(legacy_sel, list(lw_fits_sel.csv = fits_sel))
  messages <- paste(testthat::capture_messages(select_length_weight(cfg, author = "me")), collapse = "")
  expect_match(messages, "16E esp 2: survey fit 2025_16E_global_I\n")
  expect_match(messages, "16F esp 2: SAS value \\(line\\(s\\) 6\\)")
  expect_match(messages, "20A esp 1: survey fit 2024_20A_global_G \\+ 2026_20A_global_G \\(1 year\\(s\\) away\\)")
  expect_match(messages, "20A esp 2: SAS value")
  expect_match(messages, "20F esp 1: survey fit 2024_20A_global_G \\+ 2026_20A_global_G")   # borrowed

  lw <- read_length_weight_file(cfg$root)
  new <- lw[lw$origin == "survey_fit", ]
  expect_equal(paste(new$zone, new$esp), c("16E 2", "20A 1", "20F 1"))
  expect_equal(new$slope[2], mean(c(3.20, 3.24)))
  expect_equal(new$intercept[2], mean(c(-12.0, -12.1)))
  expect_true(all(new$valid_from == 2025 & new$valid_to == 2025 & is.na(new$step)))
  expect_match(new$source[2], "survey fit of 20A 2024, 2026 \\(mean of 2024, 2026, 1 year\\(s\\) away\\)")
  expect_equal(new$updated[1], paste0(format(Sys.Date()), " (me)"))
  expect_equal(nrow(lw), length(legacy_sel) + 3)  # SAS rows kept

  s2 <- read_length_weight(cfg, 2)
  s3 <- read_length_weight(cfg, 3)
  expect_equal(s2$slope[s2$zone == "20A" & s2$esp == 1], s3$slope[s3$zone == "20A" & s3$esp == 1])
  expect_equal(s3$slope[s3$zone == "16F"], 2.97)

  expect_message(select_length_weight(cfg), "did not change")
  expect_message(check_lw_selection(cfg), "up to date")
})

test_that("a new fit is warned at each run and taken by the next selection", {
  cfg <- lw_project(legacy_sel, list(lw_fits_sel.csv = fits_sel))
  suppressMessages(select_length_weight(cfg))
  more <- rbind(fits_sel, data.frame(fit_id = "2025_20A_global_G", annee = 2025, zone = "20A",
                                     s_zone = "global", espece = "G", esp = 1L, intercept = -11.9,
                                     slope = 3.18, n = 300L, r2 = 0.98))
  utils::write.csv(more, file.path(cfg$survey_fits, "lw_fits_sel.csv"), row.names = FALSE)

  expect_warning(check_lw_selection(cfg),
                 "20A esp 1 \\(2024_20A_global_G \\+ 2026_20A_global_G -> 2025_20A_global_G\\)")
  suppressMessages(select_length_weight(cfg))
  lw <- read_length_weight_file(cfg$root)
  expect_equal(lw$fit_id[lw$origin == "survey_fit" & lw$zone == "20A"], "2025_20A_global_G")
  expect_equal(sum(lw$origin == "survey_fit"), 3)  # replaced, not added
})

test_that("check_lw_selection warns when no fit has been selected yet for the year", {
  cfg <- lw_project(legacy_sel, list(lw_fits_sel.csv = fits_sel))
  expect_warning(check_lw_selection(cfg),
                 "20A esp 1 \\(SAS value -> 2024_20A_global_G \\+ 2026_20A_global_G\\)")
})

test_that("check_lw_selection accepts a year without any fit within max_gap", {
  far <- fits_sel
  far$annee <- 1990L
  cfg <- lw_project(legacy_sel, list(lw_fits_sel.csv = far))
  expect_message(chosen <- check_lw_selection(cfg), "up to date")
  expect_equal(nrow(chosen), 0)
})

test_that("select_length_weight writes nothing when a chosen fit is implausible", {
  bad <- fits_sel
  bad$n[4] <- 5L
  cfg <- lw_project(legacy_sel, list(lw_fits_sel.csv = bad))
  before <- readLines(file.path(cfg$root, "params", "length_weight.csv"))
  expect_error(suppressMessages(select_length_weight(cfg)),
               "Nothing written.*2025_16E_global_I.*n 5 < 10")
  expect_equal(readLines(file.path(cfg$root, "params", "length_weight.csv")), before)
})

test_that("update_length_weight recomputes the mean of a two-fit row", {
  cfg <- lw_project(legacy_sel, list(lw_fits_sel.csv = fits_sel))
  suppressMessages(select_length_weight(cfg))
  refit <- fits_sel
  refit$slope[2] <- 3.30
  utils::write.csv(refit, file.path(cfg$survey_fits, "lw_fits_sel.csv"), row.names = FALSE)
  expect_error(read_length_weight(cfg, 3), "values differ")

  suppressMessages(update_length_weight(cfg, "2026_20A_global_G", reason = "refit", author = "me"))
  lw <- read_length_weight_file(cfg$root)
  expect_equal(lw$slope[lw$origin == "survey_fit" & lw$esp == 1], rep(mean(c(3.20, 3.30)), 2))
  expect_no_error(read_length_weight(cfg, 3))
})
