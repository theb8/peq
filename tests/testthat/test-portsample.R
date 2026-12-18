root <- testthat::test_path("..", "..")

# Three port samples: 20A giant (port 8), 16A Iceland on GX04 (port 29), and a
# length sample (typ_ech T) left out.
port_raw <- function(header = list(), detail = NULL) {
  h <- data.frame(header_id = 1:3, line = c(1L, 5L, 9L), nbpc = c(1L, 2L, 3L),
                  district = 28L, pds_deb = 100, typ_deb = "M", jour = 24L, mois = c(3L, 6L, 6L),
                  an = 25L, port = c(8L, 29L, 8L), zone = c("20A", "16A", "20A"),
                  quad = c("HD50", "GX04", "HD50"), nb_cat = 1L, cat_ech = 0L, pds_cat = NA,
                  typ_ech = c("P", "P", "T"), esp = c(1L, 2L, 1L), no_ech = 1:3)
  for (n in names(header)) h[[n]] <- header[[n]]
  if (is.null(detail)) {
    detail <- data.frame(header_id = c(1L, 1L, 2L, 2L, 3L), line = c(2L, 3L, 6L, 7L, 10L),
                         poids = c(20L, 30L, 5L, 7L, 40L), nb = c(3L, 1L, 2L, 2L, 9L))
  }
  list(header = h, detail = detail)
}

test_that("port samples: weight samples only, zone rules, port names", {
  cfg <- load_config(2025, root = root)
  expect_message(port <- prep_port_samples(port_raw(), cfg), "typ_ech not P.*line\\(s\\) 9")
  s <- port$samples
  expect_equal(s$zone, c("20A", "16A1"))
  expect_equal(s$an, c(2025L, 2025L))
  expect_equal(s$port_nom, c("Cap-aux-Meules", "Matane"))
  expect_equal(nrow(port$details), 4)
  expect_equal(port$details$zone, c("20A", "20A", "16A1", "16A1"))
  expect_equal(port$details$esp, c(1L, 1L, 2L, 2L))
})

test_that("an unknown port stops the run, a blank port stays blank", {
  cfg <- load_config(2025, root = root)
  expect_error(suppressMessages(prep_port_samples(port_raw(list(port = c(99L, 29L, 8L))), cfg)),
               "port code\\(s\\) not in params/code_lists.csv .*99 \\(line 1\\)")
  port <- suppressMessages(prep_port_samples(port_raw(list(port = c(NA, 29L, 8L))), cfg))
  expect_true(is.na(port$samples$port_nom[1]))
})

test_that("a sample without quad where the quad decides the zone gives a warning", {
  cfg <- load_config(2025, root = root)
  expect_warning(port <- suppressMessages(prep_port_samples(port_raw(list(quad = c("HD50", NA, NA))), cfg)),
                 "without quad .*boat 2 sample 2 zone 16A \\(line 5\\)")
  expect_equal(port$samples$zone[2], "16A2")  # the "otherwise" zone of the rules
})

test_that("tables of the port samples", {
  cfg <- load_config(2025, root = root)
  t <- describe_port_samples(suppressMessages(prep_port_samples(port_raw(), cfg)))
  z <- t$zone
  expect_equal(z$nb_musc, c(4, 4))
  expect_equal(z$pds_moy, c((3 * 20 + 30) / 4, 6))
  expect_equal(z$pds_min, c(20, 5))
  expect_equal(z$pds_max, c(30, 7))
  expect_equal(t$echantillon$nb_500g, 500 / c(22.5, 6))
  expect_equal(t$echantillon$port_nom, c("Cap-aux-Meules", "Matane"))
  expect_equal(t$freq$percent[t$freq$zone == "20A"], c(75, 25))
  expect_equal(t$port_zone$nb, c(4, 4))
})
