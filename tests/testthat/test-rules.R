# Writes a rules CSV in a throwaway project and reads it back for a year.
rules_from <- function(lines, year = 2025, name = "test", env = parent.frame()) {
  root <- withr::local_tempdir(.local_envir = env)
  dir.create(file.path(root, "params"))
  writeLines(lines, file.path(root, "params", paste0(name, "_rules.csv")))
  read_rules(name, year, root)
}

records <- data.frame(
  line = c(10L, 20L, 30L, 40L, 50L),
  zone = c("16A", "16A", "17A", "20A", NA),
  quad = c("GX04", "GX10", "GX03", "HD50", "HD51"),
  latd = c(48.1, 48.2, 48.3, 47.12, 47.2),
  longd = c(-69.5, -69.4, -66.1, -61.70, -61.60)
)

test_that("zone recoding: first match wins, fallback keeps the field value", {
  # SAS: if zone="16A" and quad in("GX03","GX04") then zone="16A1"; (else 16A2) ...
  rules <- rules_from(c(
    "valid_from,valid_to,order,zone,quad,result,result_field,note",
    ",,1,16A,GX03 GX04,16A1,,",
    ",,2,16A,,16A2,,",
    ",,3,17A,GX03 GX04,17A1,,",
    ",,4,(blank),,****,,missing zone",
    ",,99,,,,zone,keep the zone"))
  out <- apply_rules(records, rules, "zone")

  expect_equal(out$value, c("16A1", "16A2", "17A1", "20A", "****"))
  expect_equal(out$rule, c(1, 2, 3, 99, 4))
})

test_that("gisement: an 'or' is two rows; lt and le are distinct; fallback is quad", {
  # SAS: else if quad="HD51" or (quad="HD50" and latd le 47.1300 and longd gt -61.7800)
  #        then gisement="Dix-milles"; ... else gisement=quad;
  rules <- rules_from(c(
    "valid_from,valid_to,order,quad,quad_not,latd_le,latd_lt,longd_gt,result,result_field",
    ",,1,HD51,,,,,Dix-milles,",
    ",,2,HD50,,47.12,,-61.78,Dix-milles,",
    ",,3,,GX04 GX10,,47.5,,Sud,",
    ",,9,,,,,,,quad"))
  out <- apply_rules(records, rules, "gisement")

  expect_equal(out$value, c("GX04", "GX10", "GX03", "Dix-milles", "Dix-milles"))
  expect_equal(out$rule, c(9, 9, 9, 2, 1))

  records$latd[4] <- 47.1201
  expect_equal(apply_rules(records, rules)$value[4], "Sud")
})

test_that("missing values never satisfy a numeric condition", {
  rules <- rules_from(c("order,longd_lt,result", "1,-61.9,West", "2,,Other"))
  records$longd[1] <- NA

  expect_equal(apply_rules(records, rules)$value[1], "Other")
})

test_that("numeric fields are compared as numbers", {
  rules <- rules_from(c("order,mois,result", "1,05 6,spring", "2,,other"))
  expect_equal(apply_rules(data.frame(mois = c(5L, 6L, 7L)), rules)$value,
               c("spring", "spring", "other"))
})

test_that("records matching no rule stop the run with their lines", {
  rules <- rules_from(c("order,zone,result", "1,16A,x"))
  expect_error(apply_rules(records, rules, "zone"),
               "zone: 3 record\\(s\\) match no rule \\(line\\(s\\) 30, 40, 50\\)")
})

test_that("conditions on fields missing from the data stop the run", {
  rules <- rules_from(c("order,gisement,result", "1,Est,x"))
  expect_error(apply_rules(records, rules, "z"), "field\\(s\\) not in the data: gisement")
})

test_that("rules are kept by year", {
  lines <- c("valid_from,valid_to,order,quad,result",
             ",2021,1,GX04,Old", "2022,,1,GX04,Ile Rouge", ",,9,,Other")

  expect_equal(rules_from(lines, 2020)$result, c("Old", "Other"))
  expect_equal(rules_from(lines, 2025)$result, c("Ile Rouge", "Other"))
})

test_that("invalid rule sets are refused", {
  expect_error(rules_from(c("order,quad,result", "1,A,x", "1,B,y")),
               "order used more than once: 1")
  expect_error(rules_from(c("order,quad,result,result_field", "1,A,x,quad")),
               "either result or result_field")
  expect_error(rules_from(c("order,latd_lt,result", "1,north,x")), "latd_lt: needs numbers")
  expect_error(rules_from(c("valid_from,order,result", "2030,1,x")), "No rules valid in 2025")
})
