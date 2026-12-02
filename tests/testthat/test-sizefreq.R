test_that("weighted median follows the SAS definition", {
  expect_equal(weighted_median(c(1, 2, 3, 4), c(1, 1, 1, 1)), 2.5)   # cumulative weight = W/2 at 2
  expect_equal(weighted_median(c(1, 2, 3), c(1, 1, 1)), 2)
  expect_equal(weighted_median(c(3, 1, 2), c(1, 5, 1)), 1)           # sorted by value
  expect_equal(weighted_median(c(1, 2, 3), c(0, 1, 1)), 2.5)         # zero weight left out
  expect_true(is.na(weighted_median(c(1, 2), c(0, NA))))
})

details <- data.frame(esp = c(1L, 1L, 1L, 2L, 2L), zone = c("20A", "20A", "20A", "16A1", "16A1"),
                      nbpc = 1L, jour = 1L, mois = 6L, trait = 1L, gisement = "G",
                      taille = c(90L, 100L, 120L, 60L, 80L), nb_vif = c(2L, 3L, 0L, 1L, 3L),
                      nb_mort = c(1L, 0L, 4L, 0L, 1L))

test_that("size statistics are weighted by the live scallops", {
  s <- size_stats(details[details$esp == 1, ])
  expect_equal(s$n_obs, 3)
  expect_equal(s$nb_tot, 5)
  expect_equal(s$taille_moy, (2 * 90 + 3 * 100) / 5)
  expect_equal(s$taille_med, 100)
  expect_equal(c(s$taille_min, s$taille_max), c(90, 100))   # 120: dead only
})

test_that("dead and pre-recruit percentages", {
  x <- details
  x$classe <- c("pre", "comm", "comm", NA, NA)
  m <- mortality_stats(x[x$esp == 1, ])
  expect_equal(c(m$vif_tot, m$mort_tot), c(5, 5))
  expect_equal(m$mort_p, 50)
  expect_equal(c(m$vif_pre, m$vif_comm, m$pour_pre), c(2, 3, 40))
  m2 <- mortality_stats(x[x$esp == 2, ])
  expect_true(is.na(m2$pour_pre) && is.na(m2$vif_pre))
})

test_that("commercial size from the prerecruit rules; none -> no class", {
  root <- withr::local_tempdir()
  dir.create(file.path(root, "params"))
  writeLines(c("valid_from,valid_to,order,zone,esp,result,result_field,note",
               ",,10,20A,1,100,,", ",,30,,2,70,,", ",,99,,,none,,"),
             file.path(root, "params", "prerecruit_rules.csv"))
  x <- details
  x$zone[4] <- "20A"
  x$esp[1] <- 3L
  out <- suppressMessages(add_size_class(x, list(year = 2025, root = root)))
  expect_equal(out$taille_comm, c(NA, 100, 100, 70, 70))
  expect_equal(out$classe, c(NA, "comm", "comm", "pre", "comm"))

  writeLines(c("valid_from,valid_to,order,result,result_field", ",,99,big,"),
             file.path(root, "params", "prerecruit_rules.csv"))
  expect_error(suppressMessages(add_size_class(x, list(year = 2025, root = root))), "big")
})

test_that("zone check lists the tows whose zone differs from their quad", {
  root <- withr::local_tempdir()
  dir.create(file.path(root, "params"))
  writeLines(c("valid_from,valid_to,order,zone,quad,result,result_field,note",
               ",,10,20A,,20A,,", ",,30,,GL37,16E,,", ",,99,,,****,,"),
             file.path(root, "params", "zone_journ_rules.csv"))
  tows <- data.frame(line = 1:3, zone = c("20A", "16E", "16F"), quad = c("HD50", "GL37", "GL37"))
  expect_warning(out <- suppressMessages(check_zone_journ(tows, list(year = 2025, root = root))),
                 "1 tow\\(s\\).*line\\(s\\) 3")
  expect_equal(out$z_journ, c("20A", "16E", "16E"))
  expect_equal(zone_mismatches(out)$line, 3L)
})

test_that("size tables, mortality tables and frequencies", {
  x <- details
  x$classe <- NA_character_
  out <- suppressMessages(estimate_sizes(x))
  expect_equal(names(out), c("sizes", "mortality", "freq"))
  expect_equal(out$sizes$zone$esp, c(1L, 2L))
  expect_equal(nrow(out$freq), 5)
  expect_equal(nrow(table_by(x[0, ], c("esp", "zone"), size_stats)), 0)
})
