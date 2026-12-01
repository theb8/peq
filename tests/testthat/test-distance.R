cfg <- list(constants = list(distance_tolerance = list(min = 0.75, max = 1.25)))

test_that("geodesic_distance is ellipsoidal (WGS84) and NA for missing positions", {
  d <- geodesic_distance(c(0, -61.7, NA), c(0, 47.1, 47), c(0, -61.7, -61), c(1, 47.2, 47))

  expect_equal(d[1], 110574.4, tolerance = 1e-6)   # 1 degree of latitude at the equator
  expect_equal(d[2], 11122, tolerance = 1e-3)
  expect_true(is.na(d[3]))
})

test_that("positions are kept within the tolerance, otherwise speed x duration", {
  # 1 knot for 60 min = 1852 m; 0.0166... degree of latitude ~ 1850 m
  tows <- data.frame(vitesse = c(1, 1, 1, NA, 1), duree = c(60, 60, 60, 60, 60),
                     lon_deb = -61.7, lat_deb = 47.1, lon_fin = -61.7,
                     lat_fin = c(47.1 + 1 / 60, 47.1 + 3 / 60, 47.1 + 0.6 / 60, 47.1 + 1 / 60, NA))
  out <- suppressMessages(add_tow_distance(tows, cfg))

  expect_equal(out$dist_vit, c(1852, 1852, 1852, NA, 1852))
  expect_equal(out$val_pos, c("OK", "Pos?", "Pos?", "OK", "Pos?"))
  expect_equal(out$distance[2:3], c(1852, 1852))
  expect_equal(out$distance[c(1, 4)], out$dist_pos[c(1, 4)])
  expect_equal(out$distance[5], 1852)
})

test_that("the tolerance comes from the configuration", {
  # dist_pos ~ 3 x dist_vit: rejected with [0.75, 1.25], kept with [0.75, 3.5]
  tows <- data.frame(vitesse = 1, duree = 60, lon_deb = -61.7, lat_deb = 47.1,
                     lon_fin = -61.7, lat_fin = 47.1 + 3 / 60)
  wide <- list(constants = list(distance_tolerance = list(min = 0.75, max = 3.5)))

  expect_equal(suppressMessages(add_tow_distance(tows, cfg))$val_pos, "Pos?")
  expect_equal(suppressMessages(add_tow_distance(tows, wide))$val_pos, "OK")
})
