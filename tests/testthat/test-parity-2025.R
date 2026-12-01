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

test_that("step 1 tow distances match the SAS listing", {
  # SAS: GEO_SAS.SUB (Hradilek, Clarke 1866); peq: WGS84 ellipsoid -> a few cm apart.
  cfg <- load_config(2025, root = root)
  tows <- suppressMessages(add_tow_distance(prepared_tows(), cfg))
  sas <- read_sas_listing(source_path(cfg, "listing_step1", "legacy_outputs"),
                          "Impression des distances")
  key <- c("nbpc", "jour", "mois", "trait")
  m <- merge(unique(tows[, c(key, "dist_vit", "dist_pos", "distance", "val_pos")]), sas,
             by = key, suffixes = c(".peq", ".sas"))

  expect_equal(nrow(m), nrow(sas))

  # Accepted difference: SAS sets vitesse = 3 on all tows of boat 137520, peq
  # only fills its missing speed with 2.3 (years/2025/corrections.csv), so
  # dist_vit differs by 2.3 / 3 on those tows; distance and val_pos do not.
  boat <- m$nbpc == 137520
  expect_equal(m$dist_vit.peq[boat], m$dist_vit.sas[boat] * 2.3 / 3, tolerance = 1e-6)
  expect_lt(max(abs(m$dist_vit.peq[!boat] - m$dist_vit.sas[!boat])), 0.01)   # SAS prints 2 decimals
  expect_lt(max(abs(m$dist_pos.peq - m$dist_pos.sas)), 0.5)
  expect_equal(m$val_pos.peq, m$val_pos.sas)
  expect_lt(max(abs(m$distance.peq - m$distance.sas)), 0.5)
})
