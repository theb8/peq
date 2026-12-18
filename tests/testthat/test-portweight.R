root <- testthat::test_path("..", "..")

# Port samples: 20A giant in March (mean 22.5 g), 15 Iceland in June (mean 10 g).
pw_port <- function(esp_15 = 2L, extra = NULL) {
  d <- data.frame(zone = c("20A", "20A", "15", "15"), mois = c(3L, 3L, 6L, 6L),
                  esp = c(1L, 1L, esp_15, esp_15), poids = c(20L, 30L, 8L, 12L), nb = c(3L, 1L, 5L, 5L))
  list(details = rbind(d, extra))
}

pw_assigned <- function(kg = c(1000, 50), cod_esp = 612L, zone = c("20A", "15"), mois = c(3L, 6L)) {
  data.frame(level = "port", zone = zone, gisement = "", mois = mois, cod_esp = cod_esp,
             kg_muscle = kg, status = "sampled", sample_gisement = "", sample_mois = mois, note = "")
}

# At-sea weighting: in 20A, 90 % of the March landings and 70 % of the June
# landings (by muscle weight) are giant scallop.
pw_weighted <- list(facteurs = data.frame(
  level = "zone", zone = "20A", gisement = "", mois = c(3L, 3L, 6L, 6L), esp = c(1L, 2L, 1L, 2L),
  prop_pds = c(0.9, 0.1, 0.7, 0.3), deb_mois = c(300, 300, 100, 100)))

pw_cfg <- function(rules = c("2025,,10,15,port_sample,,", "2025,,99,,at_sea,,")) {
  cfg <- load_config(2025, root = root)
  dir <- withr::local_tempdir(.local_envir = parent.frame())
  dir.create(file.path(dir, "params"))
  for (f in c("zone_rules.csv", "field_names.csv")) file.copy(file.path(root, "params", f), file.path(dir, "params"))
  writeLines(c("valid_from,valid_to,order,zone,result,result_field,note", rules),
             file.path(dir, "params", "port_species_rules.csv"))
  cfg$root <- dir
  cfg
}

test_that("at-sea species share: muscle weight share over the year, months weighted by landings", {
  s <- at_sea_species_share(pw_weighted$facteurs)
  expect_equal(s$share, c((270 + 70) / 400, (30 + 30) / 400))
})

test_that("number landed = landings of the species / mean muscle weight of the port sample", {
  cfg <- pw_cfg()
  w <- suppressWarnings(weight_port_samples(pw_port(), pw_assigned(), pw_weighted, cfg))
  f <- w$facteurs
  giant <- f[f$zone == "20A" & f$esp == 1, ]
  expect_equal(giant$methode, "at_sea")
  expect_equal(giant$deb_esp, 1000 * 0.85)
  expect_equal(giant$n_debarque, 850 * 1000 / 22.5)
  expect_equal(giant$facteur, giant$n_debarque / 4)
  iceland15 <- f[f$zone == "15", ]
  expect_equal(iceland15$methode, "port_sample")
  expect_equal(iceland15$n_debarque, 50 * 1000 / 10)

  cl <- w$classe[w$classe$zone == "20A", ]
  expect_equal(cl$n_annee, c(3, 1) * giant$facteur)
  expect_equal(sum(cl$n_annee), giant$n_debarque)
  z <- w$zone[w$zone$zone == "20A", ]
  expect_equal(z$pds_moy, 22.5)
  expect_equal(z$nb_454g, 454 / 22.5)
})

test_that("Iceland scallop landings with no port sample are warned and left out", {
  cfg <- pw_cfg()
  expect_warning(w <- weight_port_samples(pw_port(), pw_assigned(), pw_weighted, cfg),
                 "not sampled at port.*20A month 3 esp 2 \\(150 kg\\)")
  expect_true(is.na(w$facteurs$n_debarque[w$facteurs$zone == "20A" & w$facteurs$esp == 2]))
  expect_false(any(w$zone$zone == "20A" & w$zone$esp == 2))
})

test_that("the split can be forced for one run", {
  cfg <- pw_cfg()
  w <- suppressMessages(weight_port_samples(pw_port(), pw_assigned(), pw_weighted, cfg,
                                            species_split = "port_sample"))
  expect_equal(unique(w$facteurs$methode), "port_sample")
  expect_equal(w$facteurs$deb_esp[w$facteurs$zone == "20A"], 1000)
  expect_error(weight_port_samples(pw_port(), pw_assigned(), pw_weighted, cfg, species_split = "x"),
               "species_split must be")
})

test_that("ZIFF 617 landings go to Iceland scallop under at_sea", {
  cfg <- pw_cfg()
  port <- pw_port(extra = data.frame(zone = "20A", mois = 3L, esp = 2L, poids = 10L, nb = 4L))
  a <- pw_assigned(kg = c(1000, 20, 50), cod_esp = c(612L, 617L, 612L), zone = c("20A", "20A", "15"),
                   mois = c(3L, 3L, 6L))
  f <- weight_port_samples(port, a, pw_weighted, cfg)$facteurs
  expect_equal(f$deb_esp[f$zone == "20A"], c(850, 150 + 20))
})

test_that("the split method must fit the samples", {
  cfg <- pw_cfg(c("2025,,99,,at_sea,,"))
  expect_error(suppressWarnings(weight_port_samples(pw_port(), pw_assigned(), pw_weighted, cfg)),
               "zone 15: species split 'at_sea' but no at-sea sample")
  cfg <- pw_cfg(c("2025,,99,,port_sample,,"))
  port <- pw_port(extra = data.frame(zone = "20A", mois = 3L, esp = 2L, poids = 10L, nb = 4L))
  expect_error(weight_port_samples(port, pw_assigned(), pw_weighted, cfg),
               "zone 20A month 3: species split 'port_sample' needs one species .* found 1 and 2")
  cfg <- pw_cfg(c("2025,,99,,other,,"))
  expect_error(weight_port_samples(pw_port(), pw_assigned(), pw_weighted, cfg), "unknown result")
})
