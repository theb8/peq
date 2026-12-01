test_that("full_year turns two-digit years into four digits", {
  expect_equal(full_year(c(85L, 99L, 0L, 25L, 2025L, NA)), c(1985L, 1999L, 2000L, 2025L, 2025L, NA))
})

test_that("decimal_degrees converts degrees and minutes, negative for west", {
  expect_equal(decimal_degrees(48, 7.53), 48 + 7.53 / 60)
  expect_equal(decimal_degrees(69, 28.95, west = TRUE), -(69 + 28.95 / 60))
})

test_that("prep_taille_header adds year, date and positions", {
  header <- data.frame(jour = 22L, mois = 6L, an = 25L, la_deg_m = 48L, la_min_m = 7.53,
                       lo_deg_m = 69L, lo_min_m = 28.95, la_deg_r = 48L, la_min_r = 8.52,
                       lo_deg_r = 69L, lo_min_r = 28.68)
  out <- prep_taille_header(header)

  expect_equal(out$an, 2025L)
  expect_equal(out$date, as.Date("2025-06-22"))
  expect_equal(out$lat_deb, 48.1255)
  expect_equal(out$lon_fin, -(69 + 28.68 / 60))
})
