# Compares peq with the legacy SAS outputs of 2025 (years/2025/sources.yml,
# legacy_outputs). Accepted differences are listed in each test.

root <- testthat::test_path("..", "..")

# SAS used the relations typed in its programs: the parity tests use the
# legacy_sas rows of params/length_weight.csv, not the survey fits chosen for
# 2025 (select_length_weight(); their effect is an accepted difference).
parity_config <- function() {
  cfg <- load_config(2025, root = root)
  cfg$use_survey_fits <- FALSE
  cfg
}

prepared_tows <- function() {
  cfg <- parity_config()
  raw <- suppressMessages(correct_all(suppressMessages(read_all_raw(cfg)), read_corrections(cfg))$raw)
  tows <- prep_taille_header(raw$taille$header)
  tows <- suppressMessages(add_rule_column(tows, cfg, "zone"))
  suppressMessages(add_rule_column(tows, cfg, "gisement"))
}

legacy_tows <- function() {
  cfg <- parity_config()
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
  cfg <- parity_config()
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
  cfg <- parity_config()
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
  cfg <- parity_config()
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

test_that("step 3 sizes, counts and mortality match the SAS listing", {
  # Unweighted part of step 3 (the weighting by landings is not ported yet).
  # SAS prints formatted species and months; means 2 decimals, percentages 5
  # significant digits. SAS prints the dead scallops per tow and size class;
  # peq per tow (summed here).
  cfg <- parity_config()
  raw <- suppressMessages(correct_all(suppressMessages(read_all_raw(cfg)), read_corrections(cfg))$raw)
  details <- suppressMessages(add_size_class(prep_taille_detail(raw$taille$detail, prepared_tows()), cfg))
  out <- suppressMessages(estimate_sizes(details))
  listing <- source_path(cfg, "listing_step3", "legacy_outputs")
  months <- c(Mars = 3, Avril = 4, Mai = 5, Juin = 6, Juillet = 7, Aout = 8, Septembre = 9,
              Octobre = 10, Novembre = 11, Decembre = 12)
  sas_table <- function(x) {
    names(x) <- sub("^no_trait$", "trait", names(x))
    if (is.character(x$esp)) x$esp <- c(GEANT = 1L, ISLANDE = 2L)[trimws(x$esp)]
    if ("mois" %in% names(x) && is.character(x$mois)) x$mois <- months[trimws(x$mois)]
    x
  }
  # pairs: peq column = SAS column
  compare <- function(peq, sas, by, pairs, tolerance, label) {
    names(sas)[!names(sas) %in% by] <- paste0("sas_", names(sas)[!names(sas) %in% by])
    m <- merge(peq, sas, by = by)
    expect_equal(nrow(m), nrow(sas), label = paste(label, "rows"))
    expect_equal(nrow(peq), nrow(sas), label = paste(label, "rows in peq"))
    for (v in names(pairs)) {
      sas_v <- paste0("sas_", pairs[[v]])
      expect_true(all(c(v, sas_v) %in% names(m)), label = paste(label, v, "columns"))
      expect_lt(max(abs(m[[v]] - m[[sas_v]])), tolerance, label = paste(label, v))
    }
    m
  }
  # Accepted difference: SAS min/max include records with dead scallops only
  # (nb_vif = 0, weight 0); peq gives the size range of the live scallops.
  # 2025: 20A giant June (87 mm, dead only) in zone_mois and gisement_mois.
  stat_pairs <- c(n_obs = "N Obs", nb_tot = "Sum Wgts", taille_moy = "Mean", taille_med = "Median")
  means <- c(zone = "par ZONE", zone_mois = "par zone et par mois", gisement = "par GISEMENT",
             gisement_mois = "par GISEMENT et par mois")
  measured <- details[!is.na(details$taille), ]
  for (table in names(means)) {
    by <- size_tables[[table]]
    sas <- sas_table(read_sas_means(listing, paste(
      "Nombre total de pétoncles (sumwgt) et taille moyenne (mean)", means[[table]])))
    m <- compare(out$sizes[[table]], sas, by, stat_pairs, 0.005 + 1e-9, table)
    all_records <- table_by(measured, by, function(x) {
      data.frame(all_min = min(x$taille), all_max = max(x$taille))
    })
    m <- merge(m, all_records, by = by)
    expect_equal(m$sas_Minimum, m$all_min, label = paste(table, "SAS minimum (all records)"))
    expect_equal(m$sas_Maximum, m$all_max, label = paste(table, "SAS maximum (all records)"))
    live <- table_by(measured[measured$nb_vif > 0, ], by, function(x) {
      data.frame(live_min = min(x$taille), live_max = max(x$taille))
    })
    m <- merge(m, live, by = by)
    expect_equal(m$taille_min, m$live_min, label = paste(table, "peq minimum (live)"))
    expect_equal(m$taille_max, m$live_max, label = paste(table, "peq maximum (live)"))
  }

  sas <- sas_table(read_sas_listing(listing, "Nombre total de pétoncles mesurés par zone, bateau"))
  compare(out$sizes$zone_nbpc_mois, sas, size_tables$zone_nbpc_mois, c(nb_tot = "nb_tot"), 1e-9,
          "zone_nbpc_mois")

  dead <- c(zone_nbpc_mois = "par espèce, zone, NBPC", zone = "par espèce et zone",
            gisement = "par espèce et GISEMENT")
  for (table in names(dead)) {
    by <- mortality_tables[[table]]
    sas <- sas_table(read_sas_listing(listing, paste("Pourcentage des claquettes", dead[[table]])))
    compare(out$mortality[[table]], sas, by,
            c(vif_tot = "vif_tot", mort_tot = "mort_tot", mort_p = "mort_p"), 5e-5, table)
    sas <- sas_table(read_sas_listing(listing, paste("Pourcentage de pétoncles de taille prérecrues",
                                                     dead[[table]])))
    compare(out$mortality[[table]], sas, by,
            c(vif_pre = "vif_pre", vif_comm = "vif_comm", pour_pre = "pour_pre"), 5e-5, table)
  }

  by <- mortality_tables$trait
  sas <- sas_table(read_sas_listing(listing, "Pourcentage des claquettes par espèce et trait"))
  sas <- stats::aggregate(cbind(vif_tot, mort_tot) ~ esp + zone + nbpc + jour + mois + trait, sas, sum)
  compare(out$mortality$trait, sas, by, c(vif_tot = "vif_tot", mort_tot = "mort_tot"), 1e-9,
          "trait")
  sas <- sas_table(read_sas_listing(listing, "Pourcentage de pétoncles de taille prérecrues par espèce et trait"))
  compare(out$mortality$trait, sas, by,
          c(vif_pre = "vif_pre", vif_comm = "vif_comm", pour_pre = "pour_pre"), 5e-5, "trait")
})

test_that("landings (years/2025/landings.csv, from ZIFF) match the values typed in SAS step 3", {
  # SAS 3-Peq2025__t.sas types the monthly landings (kg muscle, all species) by
  # sampled month. peq: ZIFF summed by month of capture.
  # Accepted differences: 20A March is 180 kg higher in the ZIFF file used
  # (36 675 vs 36 495: ZIFF correction after the SAS run, presumably).
  cfg <- parity_config()
  l <- read_landings(cfg)
  kg <- function(zone, mois, gisement = NULL) {
    keep <- l$zone == zone & l$mois %in% mois
    if (!is.null(gisement)) keep <- keep & l$gisement %in% gisement
    sum(l$kg_muscle[keep])
  }
  expect_lt(abs(kg("16A1", 6) - (1036)), 1)
  expect_lt(abs(kg("16A1", 7) - (578.313)), 1e-3)
  expect_lt(abs(kg("20A", 4) - (18737)), 1)
  expect_lt(abs(kg("20A", 5:7) - (271 + 3297 + 6416)), 1)  # SAS: all in June
  expect_equal(kg("20A", 3), 36495, tolerance = 0.01)

  # By gisement (SAS: Chaine-Pas, Dix-milles, "Est"). ZIFF records near the
  # Dix-milles / Chaine-Pas line move between them with the peq rules (SAS
  # values come from the ZIFF polygons): within 25 %.
  expect_equal(kg("20A", 3:4, "Chaine-Pas"), 4562 + 2643, tolerance = 0.25)
  expect_equal(kg("20A", 6:7, "Chaine-Pas"), 2762 + 2183, tolerance = 0.25)
  expect_equal(kg("20A", 3:4, "Dix-milles"), 31144 + 11065, tolerance = 0.25)
  expect_equal(kg("20A", 5:7, "Dix-milles"), 270 + 200 + 3494, tolerance = 0.25)
  # SAS types 5028 as "Est" April landings: they are the Ouest landings (HC48),
  # weighted by the one Est sample of April. peq keeps the true gisement; the
  # substitution will be a pooling line. 160 kg of a quad typo (HC51) go to Est.
  expect_lt(abs(kg("20A", 4, c("Ouest", "Est")) - 5028), 1)
  expect_lt(kg("20A", 4, "Est"), 200)
})

test_that("landings by sample (pooling.csv) match the deb_mois typed in SAS step 3", {
  # SAS data pond2 (by zone) and pondgis (by gisement), before the species
  # split. Same accepted differences as the landings test above (20A March;
  # records near the Dix-milles / Chaine-Pas line).
  cfg <- parity_config()
  raw <- suppressMessages(correct_all(suppressMessages(read_all_raw(cfg)), read_corrections(cfg))$raw)
  details <- prep_taille_detail(raw$taille$detail, prepared_tows())
  a <- suppressWarnings(assign_landings(read_landings(cfg), read_pooling(cfg), details, cfg))
  zone <- landings_by_sample(a, "zone")
  gis <- landings_by_sample(a, "gisement")
  kg <- function(x, zone, mois, gisement = NULL) {
    keep <- x$zone == zone & x$mois == mois
    if (!is.null(gisement)) keep <- keep & x$gisement == gisement
    expect_equal(sum(keep), 1)
    x$kg_muscle[keep]
  }
  expect_equal(nrow(zone), 5)
  expect_lt(abs(kg(zone, "16A1", 6) - 1036), 1)
  expect_lt(abs(kg(zone, "16A1", 7) - 578.313), 1e-3)
  expect_equal(kg(zone, "20A", 3), 36495, tolerance = 0.01)
  expect_lt(abs(kg(zone, "20A", 4) - 18737), 1)
  expect_lt(abs(kg(zone, "20A", 6) - (271 + 3297 + 6416)), 1)

  expect_equal(nrow(gis), 5)
  expect_equal(kg(gis, "20A", 3, "Chaine-Pas"), 4562 + 2643, tolerance = 0.25)
  expect_equal(kg(gis, "20A", 6, "Chaine-Pas"), 2762 + 2183, tolerance = 0.25)
  expect_lt(abs(kg(gis, "20A", 3, "Dix-milles") - (31144 + 11065)), 5)
  expect_equal(kg(gis, "20A", 4, "Dix-milles"), 270 + 200 + 3494, tolerance = 0.25)
  expect_lt(abs(kg(gis, "20A", 4, "Est") - 5028), 1)  # Ouest April + Est April
})

test_that("size frequencies weighted by the landings match Peq2025__t.out", {
  # SAS splits the landings between the species with typed ratios (source not
  # recorded); peq splits them as the sample is, by muscle weight (no ratio).
  # Accepted differences: 20A giant +0.6 % (20A March landings +180 kg in ZIFF;
  # species split); 20A Iceland scallop (5 measured in 2025) not compared: its
  # share comes from the split (SAS 0.0016 / 0.0211 typed, peq 0.0002 / 0.0020)
  # and peq uses the step 2 Iceland relation for step 3 (SAS 3.21191 / -9.90759
  # gives 124 g at 98 mm).
  cfg <- parity_config()
  raw <- suppressMessages(correct_all(suppressMessages(read_all_raw(cfg)), read_corrections(cfg))$raw)
  details <- prep_taille_detail(raw$taille$detail, prepared_tows())
  a <- suppressWarnings(assign_landings(read_landings(cfg), read_pooling(cfg), details, cfg))
  w <- weight_sizes(details, a, cfg)$zone

  sas <- utils::read.fwf(source_path(cfg, "freq_taille", "legacy_outputs"),
                         widths = c(1, 2, 4, 2, 5, 3, 9),
                         col.names = c("esp", "x", "zone", "y", "taille", "z", "n_annee"))
  sas$zone <- trimws(sas$zone)
  for (g in list(c(1, "20A", 0.01), c(2, "16A1", 0.001))) {
    p <- w[w$esp == as.integer(g[1]) & w$zone == g[2], ]
    s <- sas[sas$esp == as.integer(g[1]) & sas$zone == g[2] & sas$n_annee > 0, ]
    expect_equal(sum(p$n_annee), sum(s$n_annee), tolerance = as.numeric(g[3]), label = g[2])
    expect_setequal(p$taille, s$taille)
    share <- merge(data.frame(taille = p$taille, peq = p$n_annee / sum(p$n_annee)),
                   data.frame(taille = s$taille, sas = s$n_annee / sum(s$n_annee)))
    expect_lt(max(abs(share$peq - share$sas)), 1e-3)
  }
})

port_2025 <- function() {
  cfg <- parity_config()
  raw <- suppressMessages(correct_all(suppressMessages(read_all_raw(cfg)), read_corrections(cfg))$raw)
  list(cfg = cfg, port = suppressMessages(prep_port_samples(raw$poids, cfg)))
}

test_that("step 4 tables of the port samples match the SAS listing and Freq_poids_2025.out", {
  e <- port_2025()
  t <- describe_port_samples(e$port)
  listing <- source_path(e$cfg, "listing_step4", "legacy_outputs")
  esp_name <- c(GEANT = 1L, ISLANDE = 2L)
  compare <- function(peq, title, by) {
    sas <- read_sas_means(listing, title)
    sas$esp <- esp_name[sas$esp]
    m <- merge(peq, sas, by = by)
    expect_equal(nrow(m), nrow(sas), label = title)
    expect_equal(m$nb_musc, m$`Sum Wgts`, label = title)
    expect_equal(m$pds_musc_tot, m$Sum, label = title)
    expect_lt(max(abs(m$pds_moy - m$Mean)), 0.006, label = title)  # 2 decimals printed
    expect_equal(m$pds_min, m$Minimum, label = title)
    expect_equal(m$pds_max, m$Maximum, label = title)
  }
  compare(t$esp, "pour l'ensemble des échantillons", "esp")
  compare(t$zone, "par zone de pêche", c("esp", "zone"))
  compare(t$zone_mois, "par Zone de pêche et Mois", c("esp", "zone", "mois"))
  compare(t$zone_quad_echantillon, "par Zone de pêche et Quadrilatère et Numéro d'échantillon",
          c("esp", "zone", "quad", "no_ech"))

  sas <- read_sas_listing(listing, "et le nombre de muscles par 500 g par échantillon")
  m <- merge(t$echantillon, sas, by = c("zone", "quad", "no_ech"))
  expect_equal(nrow(m), 11)
  expect_lt(max(abs(m$pds_moy - m$p_moy)), 1e-4)
  expect_lt(max(abs(m$nb_500g - m$n500g)), 1e-4)

  # Freq_poids_2025.out: zone esp poids count percent
  sas <- utils::read.table(source_path(e$cfg, "freq_poids", "legacy_outputs"),
                           col.names = c("zone", "esp", "poids", "count", "percent"))
  m <- merge(t$freq, sas, by = c("zone", "esp", "poids"), all = TRUE)
  expect_equal(nrow(m), nrow(sas))
  expect_equal(m$nb, m$count)
  expect_lt(max(abs(m$percent.x - m$percent.y)), 1e-8)
})

test_that("step 4 weighting: mean weight and muscles per 454 / 500 g match SAS", {
  # SAS formulas are not reproduced (DESIGN.md, step 4): its number landed
  # overstates (sum of share / class weight), and its typed landings differ
  # from ZIFF. The mean muscle weight is the same where the zone has one sample
  # month (20A, 18B1); 15 and 16A1 have two months, weighted differently.
  e <- port_2025()
  cfg <- e$cfg
  raw <- suppressMessages(correct_all(suppressMessages(read_all_raw(cfg)), read_corrections(cfg))$raw)
  details <- prep_taille_detail(raw$taille$detail, prepared_tows())
  l <- read_landings(cfg)
  pooling <- read_pooling(cfg)
  weighted <- weight_sizes(details, suppressWarnings(assign_landings(l, pooling, details, cfg)), cfg)
  a <- suppressWarnings(assign_port_landings(l, pooling, e$port, cfg))
  w <- suppressWarnings(weight_port_samples(e$port, a, weighted, cfg))$zone

  sas <- read_sas_listing(source_path(cfg, "listing_step4", "legacy_outputs"),
                          "et le nombre de muscles par 454 g (1 lb) et par 500g")
  sas <- sas[!is.na(sas$esp) & sas$zone %in% c("20A", "18B1"), ]
  m <- merge(w, sas, by = c("zone", "esp"))
  expect_equal(nrow(m), 2)
  expect_lt(max(abs(m$pds_moy - m$poid_moy)), 1e-3)
  expect_lt(max(abs(m$nb_454g.x - m$nb_454g.y)), 1e-3)
  expect_lt(max(abs(m$nb_500g.x - m$nb_500g.y)), 1e-3)
  expect_setequal(w$methode[w$zone %in% c("15", "18B1")], "port_sample")
})
