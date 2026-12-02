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
  # step 1); SAS drops the esp = 2 copy of tows sampled twice in 20A (35 -> 32;
  # peq keeps them with estimate_use = "none", see the CPUE tests below).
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

estimated <- function() {
  cfg <- load_config(2025, root = root)
  tows <- suppressMessages(add_tow_cpue(add_tow_distance(prepared_tows(), cfg), cfg))
  cpue <- suppressMessages(estimate_cpue(tows, cfg))
  list(cfg = cfg, tows = tows, cpue = cpue, maps = map_positions(tows, cpue))
}

# Largest relative difference, NA in the same places required.
expect_close <- function(peq, sas, tolerance, label) {
  expect_equal(is.na(peq), is.na(sas), label = paste(label, "(missing values)"))
  ok <- !is.na(sas)
  rel <- abs(peq[ok] - sas[ok]) / pmax(abs(sas[ok]), 1e-12)
  expect_lt(max(c(0, rel)), tolerance, label = label)
}

test_that("step 1 CPUE tables match the SAS listing", {
  # SAS prints about 5 significant digits. t_dist and biomasse differ by the tow
  # distances (a few cm to 0.5 m per tow, see above). No other accepted
  # difference: the speed of boat 137520 changes no retained distance.
  e <- estimated()
  listing <- source_path(e$cfg, "listing_step1", "legacy_outputs")
  titles <- c(zone = "RENDEMENTS (poids de muscle) PAR ZONE DE P",
              zone_esp = "par ZONE de peche et ESP",
              zone_nbpc_esp = "par ZONE de peche et par BATEAU",
              zone_nbpc_mois_esp = "par BATEAU et par MOIS",
              zone_gisement_esp = "par gisementt et esp")
  values <- c("kg_musc", "t_duree", "mm_larg", "t_dist", "pue1", "biomasse", "effort",
              "capt_h", "pue", "varpue", "sepue", "ic1", "ic2", "n_pue")

  for (table in names(titles)) {
    sas <- read_sas_listing(listing, titles[[table]])
    names(sas) <- tolower(names(sas))
    peq <- e$cpue[[table]]
    by <- cpue_tables[[table]]$by
    m <- merge(peq, sas, by = by, suffixes = c(".peq", ".sas"))

    expect_equal(nrow(m), nrow(sas), label = paste(table, "rows"))
    expect_equal(nrow(peq), nrow(sas), label = paste(table, "rows in peq"))
    for (v in values) {
      expect_close(m[[paste0(v, ".peq")]], m[[paste0(v, ".sas")]], 1e-3, paste(table, v))
    }
  }
})

test_that("step 1 tow CPUE matches the SAS .dbf", {
  # The .dbf holds the tows of the zone table (estimate_use = "all"); pue 6.2, kg_tot 5.1.
  e <- estimated()
  key <- c("nbpc", "mois", "jour", "trait")
  peq <- e$cpue$tows[e$cpue$tows$estimate_use == "all", c(key, "esp", "kg_tot", "pue")]
  m <- merge(peq, legacy_tows(), by = key, suffixes = c(".peq", ".sas"))

  expect_equal(nrow(m), nrow(peq))
  expect_lt(max(abs(m$pue.peq - m$pue.sas)), 0.005 + 1e-9)
  expect_lt(max(abs(m$kg_tot.peq - m$kg_tot.sas)), 0.05 + 1e-9)
})

test_that("step 1 map exports match the SAS .out files", {
  # SAS writes the longitude positive in zon/mois; peq keeps it negative (west).
  e <- estimated()
  out <- function(name, cols) {
    utils::read.table(source_path(e$cfg, name, "legacy_outputs"), col.names = cols,
                      na.strings = ".", colClasses = c(zone = "character"))
  }

  sas <- out("map_tot", c("zone", "nbpc", "jour", "mois", "an", "lon_moy", "lat_moy"))
  m <- merge(e$maps$jour, sas, by = c("zone", "nbpc", "jour", "mois", "an"))
  expect_equal(nrow(m), nrow(sas))
  expect_equal(nrow(e$maps$jour), nrow(sas))
  expect_equal(m$lon_moy.x, m$lon_moy.y, tolerance = 1e-8)
  expect_equal(m$lat_moy.x, m$lat_moy.y, tolerance = 1e-8)

  sas <- out("map_zon", c("zone", "an", "lo_moy", "lat_moy", "pue"))
  m <- merge(e$maps$zone, sas, by = "zone")
  expect_equal(nrow(m), nrow(sas))
  expect_equal(-m$lon_moy, m$lo_moy, tolerance = 1e-8)
  expect_equal(m$lat_moy.x, m$lat_moy.y, tolerance = 1e-8)
  expect_equal(m$pue.x, m$pue.y, tolerance = 1e-8)

  sas <- out("map_mois", c("nbpc", "zone", "mois", "lo_moy", "lat_moy", "pue"))
  m <- merge(e$maps$mois, sas, by = c("nbpc", "zone", "mois"))
  expect_equal(nrow(m), nrow(sas))
  expect_equal(nrow(e$maps$mois), nrow(sas))
  expect_equal(-m$lon_moy, m$lo_moy, tolerance = 1e-8)
  expect_equal(m$pue.x, m$pue.y, tolerance = 1e-8)
})

test_that("step 2 species tables match the SAS listing", {
  # SAS prints 20A and 20F together ("Zone 20A"); 2025 has no 20F or 19A sample,
  # so the 20A tables of peq are compared directly. Sums printed to ~8 digits.
  cfg <- load_config(2025, root = root)
  raw <- suppressMessages(correct_all(suppressMessages(read_all_raw(cfg)), read_corrections(cfg))$raw)
  details <- prep_taille_detail(raw$taille$detail, prepared_tows())
  species <- suppressMessages(estimate_species(suppressMessages(add_muscle_weight(details, cfg))))
  expect_setequal(unique(species$mois$zone), "20A")

  listing <- source_path(cfg, "listing_step2", "legacy_outputs")
  titles <- list(mois = "Zone 20A", quad = "Zone 20A Centre",
                 gisement = "Gisements Îles-de-la-Madeleine")
  for (table in names(titles)) {
    sas <- read_sas_means(listing, titles[[table]])
    names(sas) <- sub("^quadril$", "quad", sub("^N Obs$", "n_obs", names(sas)))
    by <- setdiff(species_tables[[table]], "zone")
    peq <- species[[table]]
    m <- merge(peq, sas, by = by, suffixes = c(".peq", ".sas"))
    expect_equal(nrow(m), nrow(sas), label = paste(table, "rows"))
    expect_equal(nrow(peq), nrow(sas), label = paste(table, "rows in peq"))
    expect_equal(m$n_obs.peq, m$n_obs.sas, label = paste(table, "n_obs"))
    expect_equal(m$nb_vif.peq, m$nb_vif.sas, label = paste(table, "nb_vif"))
    expect_equal(m$pds_tot.peq, m$pds_tot.sas, tolerance = 1e-7, label = paste(table, "pds_tot"))
  }
})
