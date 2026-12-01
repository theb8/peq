# Compares peq with the legacy SAS outputs of 2025 (years/2025/sources.yml,
# legacy_outputs). Accepted differences are listed in each test.

root <- testthat::test_path("..", "..")

prepared_tows <- function() {
  cfg <- load_config(2025, root = root)
  raw <- suppressMessages(correct_all(suppressMessages(read_all_raw(cfg)), read_corrections(cfg))$raw)
  tows <- prep_taille_header(raw$taille$header)
  tows <- suppressMessages(add_rule_column(tows, cfg, "zone"))
  suppressMessages(add_rule_column(tows, cfg, "gisement"))
}

legacy_tows <- function() {
  cfg <- load_config(2025, root = root)
  foreign::read.dbf(source_path(cfg, "trait_dbf", "legacy_outputs"), as.is = TRUE)
}

test_that("step 1 tows: positions, zone and gisement match SAS", {
  # Known differences: the SAS .dbf labels every row an = 2022 (hard-coded in
  # step 1); SAS drops the esp = 2 copy of tows sampled twice in 20A (35 -> 32).
  key <- c("nbpc", "mois", "jour", "trait")
  peq <- unique(prepared_tows()[, c(key, "zone", "gisement", "lat_deb", "lon_deb",
                                     "lat_fin", "lon_fin")])
  sas <- legacy_tows()
  m <- merge(peq, sas, by = key, suffixes = c(".peq", ".sas"))

  expect_equal(nrow(m), nrow(sas))
  expect_equal(m$zone.peq, m$zone.sas)
  expect_equal(m$gisement.peq, m$gisement.sas)
  for (v in c("lat_deb", "lon_deb", "lat_fin", "lon_fin")) {
    expect_equal(m[[paste0(v, ".peq")]], m[[paste0(v, ".sas")]], tolerance = 1e-5)
  }
})
