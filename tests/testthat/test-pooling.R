root <- testthat::test_path("..", "..")

pool_cfg <- function(pooling_lines = NULL) {
  cfg <- load_config(2025, root = root)
  cfg$year_dir <- tempfile("year")
  dir.create(cfg$year_dir)
  writeLines(c("level,zone,gisement,mois,action,sample_gisement,sample_mois,note", pooling_lines),
             file.path(cfg$year_dir, "pooling.csv"))
  cfg
}

# 20A sampled in March (Dix-milles) and June (Chaine-Pas); 16A1 in June.
pool_details <- data.frame(
  zone = c("20A", "20A", "16A1", "20A"),
  gisement = c("Dix-milles", "Chaine-Pas", "Ile Rouge", "Ouest"),
  mois = c(3L, 6L, 6L, 7L),
  nb_vif = c(5L, 3L, 2L, 0L)  # no live scallop: not a sample
)

pool_landings <- data.frame(
  zone = c("20A", "20A", "20A", "20A", "16A1", "15"),
  gisement = c("Dix-milles", "Dix-milles", "Chaine-Pas", "Ouest", "Ile Rouge", "GD77"),
  mois = c(3L, 4L, 6L, 7L, 6L, 6L),
  cod_esp = 612L,
  kg_muscle = c(100, 40, 30, 5, 10, 7)
)

test_that("landings are sampled, pooled or excluded; zones without samples give a warning", {
  cfg <- pool_cfg(c(
    "zone,20A,,4,pool,,3,April with March",
    "zone,20A,,7,exclude,,,",
    "gisement,20A,Dix-milles,4,pool,Dix-milles,3,",
    "gisement,20A,Ouest,7,pool,Chaine-Pas,6,no Ouest sample"
  ))
  expect_warning(a <- assign_landings(pool_landings, read_pooling(cfg), pool_details, cfg),
                 "zones without samples in 2025 \\(not weighted\\): 15 \\(7 kg\\)")
  z <- a[a$level == "zone", ]
  expect_equal(z$status[z$zone == "20A"], c("sampled", "pooled", "sampled", "excluded"))
  expect_equal(z$status[z$zone == "15"], "zone not sampled")
  g <- a[a$level == "gisement", ]
  expect_equal(g$zone, rep("20A", 4))  # 16A1 not weighted by gisement
  expect_equal(g$sample_gisement[g$gisement == "Ouest"], "Chaine-Pas")

  expect_equal(landings_by_sample(a, "zone")$kg_muscle[1:3], c(10, 140, 30))
  expect_equal(landings_by_sample(a, "gisement"),
               data.frame(zone = "20A", gisement = c("Chaine-Pas", "Dix-milles"),
                          mois = c(6L, 3L), cod_esp = 612L, kg_muscle = c(35, 140)))
})

test_that("a landing of a sampled zone with no sample and no pooling line stops the run", {
  cfg <- pool_cfg()
  err <- tryCatch(suppressWarnings(assign_landings(pool_landings, read_pooling(cfg), pool_details, cfg)),
                  error = conditionMessage)
  expect_match(err, "zone landings .*20A 4 \\(40 kg\\), 20A 7 \\(5 kg\\)")
  expect_match(err, "gisement landings .*20A Dix-milles 4 \\(40 kg\\), 20A Ouest 7 \\(5 kg\\)")
})

test_that("a pooling row must name an existing landing and an existing sample", {
  cfg <- pool_cfg(c(
    "zone,20A,,4,pool,,5,",                         # no sample in May
    "zone,20A,,7,exclude,,,",
    "zone,20A,,8,exclude,,,",                       # no landing in August
    "gisement,20A,Dix-milles,4,pool,Dix-milles,3,",
    "gisement,20A,Ouest,7,exclude,,,"
  ))
  err <- tryCatch(suppressWarnings(assign_landings(pool_landings, read_pooling(cfg), pool_details, cfg)),
                  error = conditionMessage)
  expect_match(err, "no zone landing for line\\(s\\) 4")
  expect_match(err, "no sample for the target of line\\(s\\) 2")
})

test_that("read_pooling checks its rows", {
  cfg <- pool_cfg(c(
    "zone,20A,Ouest,4,pool,,3,",          # zone row with a gisement
    "gisement,16A1,GX03,6,exclude,,,",    # 16A1 not weighted by gisement
    "zone,20A,,4,move,,3,",               # bad action
    "zone,20A,,5,pool,,,",                # pool without sample_mois
    "zone,20A,,7,exclude,,6,",            # exclude with a sample
    "zone,20A,,7,pool,,6,"                # same key twice
  ))
  err <- tryCatch(read_pooling(cfg), error = conditionMessage)
  expect_match(err, "a zone row has no gisement or sample_gisement \\(line\\(s\\) 2\\)")
  expect_match(err, "zone not weighted by gisement in 2025 .*\\(line\\(s\\) 3\\)")
  expect_match(err, "action must be pool or exclude \\(line\\(s\\) 4\\)")
  expect_match(err, "a pool row needs sample_mois .*\\(line\\(s\\) 5\\)")
  expect_match(err, "an exclude row has no sample_gisement or sample_mois \\(line\\(s\\) 6\\)")
  expect_match(err, "on two rows \\(line\\(s\\) 6, 7\\)")

  cfg$year_dir <- tempfile("none")
  expect_error(read_pooling(cfg), "header line alone")
})

test_that("port level: samples by zone and month; a gisement exclude row leaves out part of a zone", {
  cfg <- pool_cfg(c(
    "port,15,,7,pool,,8,July with the August sample",
    "port,15,GE77,6,exclude,,,not Blanc-Sablon",
    "port,15,GE77,7,exclude,,,not Blanc-Sablon"
  ))
  port <- list(details = data.frame(zone = "15", mois = c(6L, 8L), nb = 5L))
  l <- data.frame(zone = c("15", "15", "15", "15", "15", "23"), gisement = c("GD77", "GE77", "GD77", "GE77", "GD77", "X"),
                  mois = c(6L, 6L, 7L, 7L, 8L, 6L), cod_esp = 612L, kg_muscle = c(10, 20, 30, 40, 50, 60))
  expect_warning(a <- assign_port_landings(l, read_pooling(cfg), port, cfg),
                 "without port samples .*23 \\(60 kg\\)")
  expect_equal(a$status, c("sampled", "excluded", "pooled", "excluded", "sampled", "zone not sampled"))
  expect_equal(landings_by_sample(a, "port")$kg_muscle, c(10, 80))

  cfg <- pool_cfg(c("port,15,GE77,6,pool,,8,"))
  expect_error(read_pooling(cfg), "a port row has no sample_gisement, and a gisement only to exclude it")
  cfg <- pool_cfg()
  expect_error(suppressWarnings(assign_port_landings(l, read_pooling(cfg), port, cfg)),
               "no port sample that month .*15 7 \\(70 kg\\)")
})
