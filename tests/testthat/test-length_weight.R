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
  withr::local_envvar(PEQ_SURVEY_FITS = "", .local_envir = env)
  list(year = 2025, root = root, survey_fits = fit_dir)
}

fit_2022 <- data.frame(fit_id = c("2022_20A_global_G", "2022_20A_Centre_G"), annee = 2022,
                       zone = "20A", s_zone = c("global", "Centre"), espece = "G", esp = 1L,
                       intercept = c(-11.7, -11.86752), slope = c(3.15, 3.180521))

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
  expect_error(read_length_weight(cfg, 2), "more than one relation in use for 20A 1 \\(line\\(s\\) 2, 3\\)")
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

test_that("the survey export fits each sub-zone and the whole zone", {
  env <- new.env()
  sys.source(test_path("..", "..", "survey_export", "write_lw_fits.R"), envir = env)
  set.seed(1)
  n <- 60
  taille <- runif(n, 40, 140)
  bio_pet <- data.frame(annee = 2022, zone = "20A", s_zone = rep(c("Centre", "Ouest"), each = n / 2),
                        espece = "G", taille = taille,
                        pds_musc = exp(-11.8 + 3.18 * log(taille) + rnorm(n, 0, 0.05)))
  bio_pet <- rbind(bio_pet, transform(bio_pet[1:12, ], zone = "16F", s_zone = "NA", espece = "I"),
                   transform(bio_pet[1, ], pds_musc = 0), transform(bio_pet[1, ], annee = 2021))
  out_dir <- withr::local_tempdir()
  fits <- suppressMessages(env$write_lw_fits(bio_pet, 2022, out_dir))
  expect_equal(fits$fit_id, c("2022_16F_global_I", "2022_20A_global_G", "2022_20A_Centre_G",
                              "2022_20A_Ouest_G"))
  centre <- bio_pet[bio_pet$annee == 2022 & bio_pet$s_zone == "Centre" & bio_pet$pds_musc > 0, ]
  expect_equal(fits$slope[3], unname(coef(lm(log(pds_musc) ~ log(taille), centre))[2]))
  expect_equal(fits$n[2], n)
  expect_equal(fits$n_dropped[2], 1)
  expect_equal(fits$esp, c(2L, 1L, 1L, 1L))

  # peq reads the file it wrote, at full precision
  read <- read_survey_fits(out_dir)
  expect_equal(read$intercept, fits$intercept)
})

test_that("params/length_weight.csv: 2025 relations of steps 2 and 3", {
  cfg <- list(year = 2025, root = test_path("..", ".."))
  s2 <- read_length_weight(cfg, 2)
  s3 <- read_length_weight(cfg, 3)
  expect_setequal(unique(s2$zone), c("19A", "20A", "20F"))
  expect_equal(s3$slope[s3$zone == "20A" & s3$esp == 1], 3.14212)
  expect_true(all(c("16A1", "16F", "18A", "18B1") %in% s3$zone))
})
