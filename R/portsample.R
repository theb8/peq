# Port sampling (SAS step 4, 4-Peq<year>__p.SAS): muscle weights measured at the
# port, one species per sample.
#
# prep_port_samples(): weight samples only (typ_ech = "P"), zone from the
# step 1 zone rules, port names; describe_port_samples(): the tables of the
# samples (SAS part B); the weighting by the landings is in portweight.R.

# Groupings of the muscle weight tables (SAS proc means, part B).
port_weight_tables <- list(
  esp = "esp",
  zone = c("esp", "zone"),
  zone_mois = c("esp", "zone", "mois"),
  zone_quad_echantillon = c("esp", "zone", "quad", "no_ech")
)
# Header fields carried into the per-sample table.
port_sample_fields <- c("zone", "quad", "nbpc", "no_ech", "esp", "date", "jour", "mois", "an",
                        "port", "port_nom", "district", "pds_deb", "typ_deb", "nb_cat", "cat_ech",
                        "pds_cat", "typ_ech", "zone_rule", "line")

#' Prepare the port samples
#'
#' Keeps the weight samples (`typ_ech = "P"`; others are left out with a
#' message, as SAS does), adds the four-digit year, the date, the zone from the
#' step 1 rules (`params/zone_rules.csv`, column `zone_rule`) and the port
#' name (`port_nom`, from the `port` codes of `params/code_lists.csv`; a code
#' missing there stops the run, a blank port stays blank). Each detail record
#' gets the fields of its sample (species, zone, quad, month, boat...), as the
#' SAS `retain`.
#'
#' Warns about samples without quad in a zone where the quad decides the zone
#' (zones with a `quad` condition in `params/zone_rules.csv`): fix them with a
#' correction giving the quad.
#'
#' @param poids Port sampling records (`raw$poids`, after corrections).
#' @param cfg Configuration from [load_config()].
#' @return A list: `samples` (one row per sample) and `details` (one row per
#'   weight class of a sample: `poids` g, `nb` muscles).
prep_port_samples <- function(poids, cfg) {
  h <- poids$header
  other <- is.na(h$typ_ech) | h$typ_ech != "P"
  if (any(other)) {
    message("port sampling: ", sum(other), " sample(s) not of muscle weights (typ_ech not P) ",
            "left out (line(s) ", paste(h$line[other], collapse = ", "), ")")
  }
  h <- h[!other, ]
  h$an <- as.integer(full_year(h$an))
  h$date <- as.Date(sprintf("%04d-%02d-%02d", h$an, h$mois, h$jour))

  # quad needed where the zone rules test it
  rules <- read_rules("zone", cfg$year, cfg$root)
  quad_zones <- unique(unlist(strsplit(rules$zone[!is.na(rules$quad) & !is.na(rules$zone)], " ")))
  no_quad <- is.na(h$quad) & h$zone %in% quad_zones
  if (any(no_quad)) {
    warning("port sampling: sample(s) without quad in a zone where the quad decides the zone (",
            paste(quad_zones, collapse = ", "), "): ",
            paste0("boat ", h$nbpc[no_quad], " sample ", h$no_ech[no_quad], " zone ", h$zone[no_quad],
                   " (line ", h$line[no_quad], ")", collapse = "; "),
            ". Give the quad in years/", cfg$year, "/corrections.csv.", call. = FALSE)
  }
  h <- add_rule_column(h, cfg, "zone")

  codes <- read_code_lists(cfg$year, cfg$root)
  codes <- codes[codes$field == "port", ]
  i <- match(as.character(h$port), codes$code)
  unknown <- !is.na(h$port) & is.na(i)
  if (any(unknown)) {
    stop("port sampling: port code(s) not in params/code_lists.csv (field port): ",
         paste0(h$port[unknown], " (line ", h$line[unknown], ")", collapse = ", "),
         ". Add the port name to the list.", call. = FALSE)
  }
  h$port_nom <- codes$label[i]

  d <- poids$detail[poids$detail$header_id %in% h$header_id, ]
  keep <- c("zone", "quad", "nbpc", "no_ech", "esp", "date", "jour", "mois", "an", "port")
  d <- cbind(d[setdiff(names(d), keep)], h[match(d$header_id, h$header_id), keep])
  rownames(d) <- NULL
  message("port sampling: ", nrow(h), " samples, ", sum_na(d$nb), " muscles")
  list(samples = h, details = d)
}

#' Muscle weight statistics for one group (SAS proc means, weight nb)
#'
#' `nb_musc` (muscles, SAS sumwgt), `pds_moy`, `pds_min`, `pds_max` (g; min and
#' max of the classes with muscles), `pds_musc_tot` (total weight, g).
#'
#' @param x Weight records of the group.
port_weight_stats <- function(x) {
  ok <- !is.na(x$poids) & !is.na(x$nb) & x$nb > 0
  n <- sum(x$nb[ok])
  data.frame(nb_musc = n,
             pds_moy = if (n > 0) sum(x$nb[ok] * x$poids[ok]) / n else NA_real_,
             pds_min = if (n > 0) min(x$poids[ok]) else NA_real_,
             pds_max = if (n > 0) max(x$poids[ok]) else NA_real_,
             pds_musc_tot = sum(x$nb[ok] * x$poids[ok]))
}

#' Tables of the port samples (SAS step 4, part B; not weighted)
#'
#' @param port Port samples from [prep_port_samples()].
#' @return A list of tables: `port_zone` (muscles by species, port and zone),
#'   one table per grouping of [port_weight_tables], `echantillon` (one row per
#'   sample: header fields, muscles, mean weight `pds_moy` and muscles per
#'   500 g `nb_500g`) and `freq` (muscles by zone, species and weight class, with
#'   the percentage in the zone and species; SAS `Freq_poids_<year>.out`).
describe_port_samples <- function(port) {
  d <- port$details
  out <- list()
  pz <- stats::aggregate(d["nb"], list(esp = d$esp, port = d$port, zone = d$zone), sum)
  codes <- unique(port$samples[c("port", "port_nom")])
  pz$port_nom <- codes$port_nom[match(pz$port, codes$port)]
  out$port_zone <- pz[order(pz$esp, pz$port, pz$zone), c("esp", "port", "port_nom", "zone", "nb")]
  for (name in names(port_weight_tables)) {
    out[[name]] <- table_by(d, port_weight_tables[[name]], port_weight_stats)
  }

  s <- table_by(d, "header_id", port_weight_stats)
  s$nb_500g <- 500 / s$pds_moy
  h <- port$samples
  out$echantillon <- cbind(h[match(s$header_id, h$header_id), port_sample_fields],
                           s[c("nb_musc", "pds_moy", "pds_min", "pds_max", "nb_500g")])
  out$echantillon <- out$echantillon[order(out$echantillon$esp, out$echantillon$zone,
                                           out$echantillon$quad, out$echantillon$no_ech), ]

  f <- stats::aggregate(d["nb"], d[c("zone", "esp", "poids")], sum)
  f <- f[f$nb > 0, ]
  tot <- stats::aggregate(f["nb"], f[c("zone", "esp")], sum)
  f$percent <- 100 * f$nb / tot$nb[match(paste(f$zone, f$esp), paste(tot$zone, tot$esp))]
  out$freq <- f[order(f$zone, f$esp, f$poids), ]
  out[] <- lapply(out, function(x) { rownames(x) <- NULL; x })
  out
}
