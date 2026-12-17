root <- testthat::test_path("..", "..")

w_details <- data.frame(
  zone = "20A", gisement = "Dix-milles",
  mois = c(3L, 3L, 3L, 6L),
  esp = c(1L, 1L, 2L, 1L),
  taille = c(100L, 120L, 80L, 110L),
  nb_vif = c(10L, 4L, 2L, 5L)
)

w_assigned <- function(kg = c(1000, 500), cod_esp = 612L, mois = c(3L, 6L)) {
  data.frame(level = "zone", zone = "20A", gisement = "", mois = mois, cod_esp = cod_esp,
             kg_muscle = kg, status = "sampled", sample_gisement = "", sample_mois = mois,
             note = "")
}

muscle_kg <- function(cfg, esp, taille) {
  lw <- read_length_weight(cfg, 3)
  r <- lw[lw$zone == "20A" & lw$esp == esp, ]
  exp(r$slope * log(taille) + r$intercept) / 1000
}

test_that("landings are raised by the sampled muscle weight of both species", {
  cfg <- load_config(2025, root = root)
  w <- weight_sizes(w_details, w_assigned(), cfg)
  m1 <- 10 * muscle_kg(cfg, 1, 100) + 4 * muscle_kg(cfg, 1, 120)
  m2 <- 2 * muscle_kg(cfg, 2, 80)
  f3 <- 1000 / (m1 + m2)
  f6 <- 500 / (5 * muscle_kg(cfg, 1, 110))

  f <- w$facteurs
  expect_equal(f$mois, c(3L, 3L, 6L))
  expect_equal(f$facteur, c(f3, f3, f6))
  expect_equal(f$prop_pds, c(m1 / (m1 + m2), m2 / (m1 + m2), 1))
  expect_equal(f$deb_esp, c(1000 * m1 / (m1 + m2), 1000 * m2 / (m1 + m2), 500))
  # n_annee = counts x factor, summed over the months
  expect_equal(w$zone$n_annee, c(10 * f3, 5 * f6, 4 * f3, 2 * f3))
  expect_equal(w$zone$taille, c(100L, 110L, 120L, 80L))
  expect_null(w$gisement)  # no gisement-level landings given
})

test_that("ZIFF Iceland scallop landings (617) go to esp 2 only", {
  cfg <- load_config(2025, root = root)
  a <- w_assigned(kg = c(1000, 30), cod_esp = c(612L, 617L), mois = c(3L, 3L))
  f <- weight_sizes(w_details[w_details$mois == 3, ], a, cfg)$facteurs
  m1 <- 10 * muscle_kg(cfg, 1, 100) + 4 * muscle_kg(cfg, 1, 120)
  m2 <- 2 * muscle_kg(cfg, 2, 80)
  expect_equal(f$facteur, c(1000 / (m1 + m2), 1000 / (m1 + m2) + 30 / m2))
  expect_equal(sum(f$deb_esp), 1030)

  no_iceland <- w_details[w_details$esp == 1 & w_details$mois == 3, ]
  expect_error(weight_sizes(no_iceland, a, cfg), "617.*no Iceland scallop")
})

test_that("unknown species codes and missing relations stop the run", {
  cfg <- load_config(2025, root = root)
  expect_error(weight_sizes(w_details, w_assigned(cod_esp = 999L), cfg), "unknown ZIFF species code: 999")
  d <- w_details
  d$zone <- "15"
  a <- w_assigned()
  a$zone <- "15"
  expect_error(weight_sizes(d, a, cfg), "No step 3 length-weight relation .* 15 esp 1")
})

test_that("tows sampled once per species must share their sampling fraction", {
  tows <- data.frame(nbpc = 1, date = as.Date("2025-03-01"), trait = c(1, 1, 2),
                     esp = c(1, 2, 1), frac_ech = c(50, 50, 25), line = c(2, 30, 60))
  expect_true(check_species_samples(tows))
  tows$frac_ech[2] <- 25
  expect_error(check_species_samples(tows), "boat 1 2025-03-01 tow 1 esp 2 frac_ech 25 \\(line 30\\)")
})
