root <- testthat::test_path("..", "..")

# A small ZIFF file in a temporary Data folder, and a configuration whose
# years/<year>/ folder is temporary too.
ziff_fixture <- function(rows = NULL) {
  dir <- tempfile("ziff")
  dir.create(file.path(dir, "2025_R"), recursive = TRUE)
  if (is.null(rows)) {
    rows <- data.frame(
      origine = "ziff_preli",
      annee = c(2025, 2025, 2025, 2025, 2025, 2024),
      nbpc = c(1, 1, 2, 2, 3, 1),
      date_cap = c("2025-03-21", "2025-03-22", "2025-04-02", "2025-03-30", "2025-03-25", "2024-03-01"),
      zone_ges = c("20A", "20A", "20A", "20A", "16A", "20A"),
      quadril = c("HD51", "1HD51", "HC48", "HD51", "GX04", "HD51"),
      lat_deb = c(47.15, 47.15, 47.2, 47.15, 48.1, 47.15),
      lon_deb = c(-61.7, -61.7, -62.1, -61.7, -69.5, -61.7),
      cod_esp = 612,
      pds_muscle = c(100.5, 200.25, 50, 10, 30, 999)
    )
  }
  utils::write.table(rows, file.path(dir, "2025_R", "ziff_petoncle.csv"), sep = ";",
                     row.names = FALSE, fileEncoding = "latin1")
  dir
}

fixture_cfg <- function() {
  cfg <- load_config(2025, root = root)
  cfg$year_dir <- tempfile("year")
  cfg$ziff_dir <- NULL
  cfg
}

with_ziff <- function(dir, code) {
  old <- Sys.getenv("PEQ_ZIFF", unset = NA)
  Sys.setenv(PEQ_ZIFF = dir)
  on.exit(if (is.na(old)) Sys.unsetenv("PEQ_ZIFF") else Sys.setenv(PEQ_ZIFF = old))
  force(code)
}

test_that("landings are summed by zone, gisement, capture month and species with the peq rules", {
  cfg <- fixture_cfg()
  with_ziff(ziff_fixture(), {
    l <- ziff_landings(cfg)
  })
  # 1HD51 -> HD51 (leading digit dropped); 16A on GX04 -> 16A1 (zone rules);
  # HD51 west of -61.532 -> Dix-milles, HC48 -> Ouest (gisement rules); 2024 left out.
  expect_equal(l$zone, c("16A1", "20A", "20A"))
  expect_equal(l$gisement, c("Ile Rouge", "Dix-milles", "Ouest"))
  expect_equal(l$mois, c(3L, 3L, 4L))
  expect_equal(l$kg_muscle, c(30, 310.75, 50))
  expect_equal(l$n_records, c(1L, 3L, 1L))
  expect_true(all(grepl("^ZIFF 2025_R/ziff_petoncle.csv", l$source)))
})

test_that("a record without capture date stops the run with its line", {
  rows <- data.frame(annee = 2025, nbpc = 1, date_cap = c("2025-03-21", NA), zone_ges = "20A",
                     quadril = "HD51", lat_deb = 47.15, lon_deb = -61.7, cod_esp = 612,
                     pds_muscle = 1)
  cfg <- fixture_cfg()
  with_ziff(ziff_fixture(rows), {
    expect_error(ziff_landings(cfg), "line\\(s\\) 3")
  })
})

test_that("a missing ZIFF file says how to set its folder", {
  cfg <- fixture_cfg()
  with_ziff(tempfile("none"), {
    expect_error(read_ziff(cfg), "PEQ_ZIFF")
  })
})

test_that("import, read and check of the landings file", {
  cfg <- fixture_cfg()
  dir <- ziff_fixture()
  with_ziff(dir, {
    suppressMessages(import_landings(cfg))
    l <- read_landings(cfg)
    expect_equal(nrow(l), 3)
    expect_equal(sum(l$kg_muscle), 390.75)
    expect_message(check_landings(cfg, l), "agrees")

    l$kg_muscle[1] <- l$kg_muscle[1] + 5
    expect_warning(changes <- check_landings(cfg, l), "differs from the ZIFF file on 1 row")
    expect_equal(changes$difference, -5)
  })
  with_ziff(tempfile("none"), {
    expect_message(check_landings(cfg, read_landings(cfg)), "not reachable")
  })
})

test_that("read_landings stops on invalid rows", {
  cfg <- fixture_cfg()
  dir.create(cfg$year_dir)
  path <- file.path(cfg$year_dir, "landings.csv")
  expect_error(read_landings(cfg), "import_landings")
  writeLines(c("zone,gisement,mois,cod_esp,kg_muscle,n_records,source",
               "20A,Ouest,13,612,10,1,typed",
               "20A,Ouest,4,612,-1,1,typed",
               "20A,Ouest,4,612,2,1,typed"), path)
  err <- tryCatch(read_landings(cfg), error = conditionMessage)
  expect_match(err, "mois must be 1 to 12 \\(line\\(s\\) 2\\)")
  expect_match(err, "kg_muscle must be a number >= 0 \\(line\\(s\\) 3\\)")
  expect_match(err, "on two rows \\(line\\(s\\) 3, 4\\)")
})

test_that("a header-only landings file stops the run but can be filled by import_landings", {
  cfg <- fixture_cfg()
  dir.create(cfg$year_dir)
  write_header_only(landings_columns, file.path(cfg$year_dir, "landings.csv"))  # as start_year()
  expect_error(read_landings(cfg), "is empty \\(header line only\\).*import_landings\\(cfg\\)")

  with_ziff(ziff_fixture(), {
    expect_message(import_landings(cfg), "3 row\\(s\\) changed")
  })
  expect_equal(nrow(read_landings(cfg)), 3)
})
