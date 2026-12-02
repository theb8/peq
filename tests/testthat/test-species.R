local_params <- function(lines) {
  root <- withr::local_tempdir(.local_envir = parent.frame())
  dir.create(file.path(root, "params"))
  writeLines(lines, file.path(root, "params", "length_weight.csv"))
  list(year = 2025, root = root)
}

tows <- data.frame(header_id = 1:3, line = c(1L, 4L, 6L), nbpc = 1L, no_ech = 7L, an = 2025L,
                   mois = c(6L, 6L, 7L), jour = 1L, date = as.Date("2025-06-01"), trait = 1:3,
                   zone = c("20A", "20A", "16A1"), quad = "HD50", gisement = "Chaine-Pas",
                   esp = c(1L, 2L, 1L), lat_deb = 47, lon_deb = -62)
detail <- data.frame(header_id = c(1L, 1L, 2L, 3L), line = c(2L, 3L, 5L, 7L),
                     no_ech = 7L, date = "01/06/25", taille = c(100L, 110L, 60L, 90L),
                     nb_vif = c(2L, 3L, 4L, 1L), nb_mort = 0L, esp = c(1L, 1L, 2L, 1L))

test_that("length records take the fields of their tow", {
  out <- prep_taille_detail(detail, tows)
  expect_equal(out$line, c(2L, 3L, 5L, 7L))
  expect_equal(out$esp, c(1L, 1L, 2L, 1L))
  expect_equal(out$zone, c("20A", "20A", "20A", "16A1"))
  expect_s3_class(out$date, "Date")
  expect_equal(sum(names(out) == "esp"), 1)
})

test_that("a length record that disagrees with its header gives a warning", {
  bad <- detail
  bad$esp[2] <- 2L
  bad$date[3] <- "02/06/25"
  expect_warning(expect_warning(prep_taille_detail(bad, tows), "esp different.*line\\(s\\) 3"),
                 "date different.*line\\(s\\) 5")
})

test_that("muscle weight from the length-weight relation of the zone and species", {
  cfg <- local_params(c("valid_from,valid_to,zone,esp,slope,intercept,source",
                        "2025,,20A,1,3,-11,a", "2025,,20A,2,2.9,-10,b", "2020,2024,16A1,1,3,-11,old"))
  out <- suppressMessages(add_muscle_weight(prep_taille_detail(detail, tows), cfg))
  expect_equal(out$line, c(2L, 3L, 5L))                  # 16A1: no relation valid in 2025
  expect_equal(out$poids_est, exp(c(3 * log(100) - 11, 3 * log(110) - 11, 2.9 * log(60) - 10)))
  expect_equal(out$pds_tot, out$poids_est * c(2, 3, 4))
})

test_that("a species without a relation gives a warning and no weight", {
  cfg <- local_params(c("valid_from,valid_to,zone,esp,slope,intercept,source",
                        "2025,,20A,1,3,-11,a"))
  expect_warning(out <- suppressMessages(add_muscle_weight(prep_taille_detail(detail, tows), cfg)),
                 "20A esp 2")
  expect_true(is.na(out$pds_tot[3]))
})

test_that("length-weight file problems stop the run", {
  cfg <- local_params(c("valid_from,valid_to,zone,esp,slope,intercept,source",
                        "2025,,20A,1,3,-11,a", "2025,,20A,1,3.1,-11,dup", "2025,,20F,1,,-11,"))
  expect_error(read_length_weight(2025, cfg$root), "given twice: 20A 1")
  expect_error(read_length_weight(2025, cfg$root), "row\\(s\\) 3")
  expect_error(read_length_weight(2019, cfg$root), "No length-weight relation")
})

test_that("species tables: sums and proportions within the group", {
  details <- data.frame(zone = "20A", mois = c(6L, 6L, 6L, 7L), quad = "HD50", gisement = "G",
                        esp = c(1L, 1L, 2L, 1L), nb_vif = c(2, 3, 5, 1), pds_tot = c(20, 40, 20, NA))
  out <- suppressMessages(estimate_species(details))
  m <- out$mois
  expect_equal(m$esp, c(1L, 2L, 1L))
  expect_equal(m$n_obs, c(2L, 1L, 1L))
  expect_equal(m$nb_vif, c(5, 5, 1))
  expect_equal(m$prop_nb, c(0.5, 0.5, 1))
  expect_equal(m$prop_pds, c(0.75, 0.25, NA))
  expect_equal(names(out), c("mois", "quad", "gisement"))
  expect_equal(nrow(species_by(details[0, ], species_tables$mois)), 0)
})
