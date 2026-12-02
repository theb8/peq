cfg <- list(constants = list(shell_to_muscle = 8.3, ci_multiplier = 1.96))

tows <- data.frame(
  zone = c("A", "A", "A", "B", "B"), esp = c(1L, 1L, 2L, 1L, 1L),
  kg_tot = c(83, 166, 41.5, 83, NA), larg_m = c(3, 3, 3, 4, 4),
  duree_h = c(1, 1.5, 0.5, 1, 1), distance = c(1000, 1500, 400, 900, 1100)
)
tows$kg_musc <- tows$kg_tot / 8.3
tows$effort <- tows$duree_h * tows$larg_m
tows$pue <- tows$kg_musc / tows$effort

test_that("CPUE of a group is a ratio of means with the variance of a ratio", {
  out <- cpue_by(tows[tows$zone == "A", ], "zone", cfg)
  kg <- c(10, 20, 5)
  eff <- c(3, 4.5, 1.5)
  pue <- mean(kg) / mean(eff)
  varpue <- pue^2 * (var(kg) / mean(kg)^2 + var(eff) / mean(eff)^2 -
                       2 * cov(kg, eff) / (mean(kg) * mean(eff)))

  expect_equal(out$pue, pue)
  expect_equal(out$varpue, varpue)
  expect_equal(out$sepue, sqrt(varpue / 3))
  expect_equal(out$ic1, pue - 1.96 * sqrt(varpue / 3))
  expect_equal(out$kg_musc, 35)
  expect_equal(out$t_duree, 3)
  expect_equal(out$pue1, 35 / (3 * 3))
  expect_equal(out$biomasse, 35 * 1000 / (2900 * 3))
  expect_equal(out$capt_h, 35 / 3)
  expect_equal(out$n_pue, 3)
})

test_that("groups follow the grouping fields; missing values are left out as in SAS", {
  out <- cpue_by(tows, c("zone", "esp"), cfg)

  expect_equal(out$zone, c("A", "A", "B"))
  expect_equal(out$esp, c(1L, 2L, 1L))
  # zone B: one tow with a weight -> CPUE but no variance
  expect_equal(out$n_traits[3], 2)
  expect_equal(out$n_pue[3], 1)
  expect_equal(out$pue[3], 10 / 4)
  expect_equal(out$kg_musc[3], 10)
  expect_true(is.na(out$varpue[3]) && is.na(out$ic2[3]))
})

test_that("missing values in a grouping field form their own group", {
  x <- data.frame(g = c("b", NA, "a", NA))
  expect_equal(unname(group_rows(x, "g")), list(3L, 1L, c(2L, 4L)))
})

test_that("tow weight in shell from C or M weights; estimate_use decides the tables", {
  root <- withr::local_tempdir()
  dir.create(file.path(root, "params"))
  writeLines(c("valid_from,valid_to,order,zone,esp,result,result_field,note",
               ",,10,Z,(blank),2,,", ",,99,,,,esp,"),
             file.path(root, "params", "esp_rules.csv"))
  writeLines(c("valid_from,valid_to,order,zone,esp,result,result_field,note",
               ",,10,X,2,none,,", ",,20,Y,2,species,,", ",,99,,,all,,"),
             file.path(root, "params", "estimate_use_rules.csv"))
  cfg_root <- c(cfg, list(year = 2025, root = root))
  raw <- data.frame(line = 1:5, zone = c("X", "X", "Y", "Y", "Z"), nbpc = 1L, mois = 6L, jour = 1L,
                    trait = c(1L, 1L, 2L, 2L, 3L), esp = c(1L, 2L, 1L, 2L, NA),
                    pd_trait = c(10, 10, 83, 83, 20), typ_tr = c("M", "M", "C", "C", "C"),
                    duree = 30, larg_m = 2, distance = 1000, gisement = "G")
  out <- suppressMessages(add_tow_cpue(raw, cfg_root))

  expect_equal(out$kg_tot, c(83, 83, 83, 83, 20))
  expect_equal(out$esp, c(1L, 2L, 1L, 2L, 2L))
  expect_equal(out$estimate_use, c("all", "none", "all", "species", "all"))
  expect_equal(out$pue[1], 10 / (0.5 * 2))

  cpue <- suppressMessages(estimate_cpue(out, cfg_root))
  expect_equal(cpue$zone$zone, c("X", "Y", "Z"))
  expect_equal(cpue$zone$n_traits, c(1, 1, 1))          # Y esp 2 left out of the zone table
  expect_equal(cpue$zone_esp$n_traits, c(1, 1, 1, 1))   # but kept by species; X esp 2 nowhere
  expect_equal(nrow(cpue$tows), 5)
})

test_that("a table with no tows gives a table with no rows, not an error", {
  x <- data.frame(zone = "A", nbpc = 1L, mois = 6L, jour = 1L, trait = 1L, esp = 2L,
                  kg_tot = 8.3, kg_musc = 1, effort = 1, pue = 1, duree_h = 1, larg_m = 1,
                  distance = 1, gisement = "G", estimate_use = "species",
                  lon_deb = -60, lat_deb = 48, an = 2025)
  cpue <- suppressMessages(estimate_cpue(x, cfg))
  expect_equal(nrow(cpue$zone), 0)
  expect_equal(names(cpue$zone), names(cpue$zone_esp)[-2])
  expect_equal(nrow(cpue$zone_esp), 1)

  none <- x
  none$estimate_use <- "none"
  maps <- map_positions(none, suppressMessages(estimate_cpue(none, cfg)))
  expect_equal(vapply(maps, nrow, 0), c(jour = 0, zone = 0, mois = 0))
  expect_true(all(c("lon_moy", "lat_moy", "pue") %in% names(maps$zone)))
})

test_that("an unknown estimate_use result stops the run", {
  root <- withr::local_tempdir()
  dir.create(file.path(root, "params"))
  writeLines(c("valid_from,valid_to,order,result,result_field", ",,99,,esp"),
             file.path(root, "params", "esp_rules.csv"))
  writeLines(c("valid_from,valid_to,order,result,result_field", ",,99,everything,"),
             file.path(root, "params", "estimate_use_rules.csv"))
  raw <- data.frame(line = 1L, zone = "A", esp = 1L, pd_trait = 1, typ_tr = "C",
                    duree = 30, larg_m = 2)
  expect_error(suppressMessages(add_tow_cpue(raw, c(cfg, list(year = 2025, root = root)))),
               "unknown result")
})
