# Muscle weight frequencies of the port samples weighted by the landings
# (SAS step 4, part C).
#
# For each zone and sample month (after the port pooling, assign_port_landings()):
#   deb_esp    landings of the species (kg muscle), split by params/port_species_rules.csv:
#              at_sea      = landings x at-sea species share of the zone (step 3, by muscle weight)
#                            (+ ZIFF 617 for Iceland scallop)
#              port_sample = all landings to the species sampled at port (as SAS)
#   pds_moy    mean muscle weight of the port sample (g)
#   n_debarque = deb_esp x 1000 / pds_moy   number of scallops landed
#   facteur    = n_debarque / nb_musc       number landed per muscle measured
# n_annee by weight class = muscles of the class x facteur, summed over the months.
# SAS used deb_mois x (percent / 100) / (poids / 1000), which overstates the number
# landed (sum of share / weight instead of landings / mean weight).

# Methods of the species split.
port_split_methods <- c("at_sea", "port_sample")

#' Species share of the at-sea samples, by zone
#'
#' Muscle weight share of each species in the at-sea samples of the zone,
#' over the year, each month weighted by its landings (step 3 zone level:
#' sum of `deb_mois` x `prop_pds` / sum of `deb_mois`).
#'
#' @param facteurs `facteurs` of [weight_sizes()].
at_sea_species_share <- function(facteurs) {
  f <- facteurs[facteurs$level == "zone", ]
  if (nrow(f) == 0) return(data.frame(zone = character(0), esp = integer(0), share = numeric(0)))
  f$kg <- f$deb_mois * f$prop_pds
  s <- stats::aggregate(f["kg"], f[c("zone", "esp")], sum)
  tot <- tapply(s$kg, s$zone, sum)
  s$share <- s$kg / as.vector(tot[s$zone])
  s[order(s$zone, s$esp), c("zone", "esp", "share")]
}

#' Species split method of each zone
#'
#' From `params/port_species_rules.csv`, or `species_split` for every zone.
#'
#' @param zones Zones.
#' @param cfg Configuration from [load_config()].
#' @param species_split NULL (rule file), "at_sea" or "port_sample".
port_split_method <- function(zones, cfg, species_split = NULL) {
  if (!is.null(species_split)) {
    if (length(species_split) != 1 || !species_split %in% port_split_methods) {
      stop("species_split must be NULL (params/port_species_rules.csv) or one of ",
           paste(port_split_methods, collapse = ", "), call. = FALSE)
    }
    message("port weighting: species split forced to '", species_split, "' for every zone ",
            "(params/port_species_rules.csv not used)")
    return(rep(species_split, length(zones)))
  }
  method <- apply_rules(data.frame(zone = zones), read_rules("port_species", cfg$year, cfg$root),
                        "port_species")$value
  bad <- setdiff(method, port_split_methods)
  if (length(bad) > 0) {
    stop("params/port_species_rules.csv: unknown result(s) ", paste(bad, collapse = ", "),
         " (allowed: ", paste(port_split_methods, collapse = ", "), ")", call. = FALSE)
  }
  method
}

#' Weight the port samples by the landings
#'
#' @param port Port samples from [prep_port_samples()].
#' @param assigned Port landings from [assign_port_landings()].
#' @param weighted At-sea weighting from [weight_sizes()] (for the species share).
#' @param cfg Configuration from [load_config()].
#' @param species_split NULL to follow `params/port_species_rules.csv`, or
#'   "at_sea" / "port_sample" to use that method in every zone (one-run
#'   comparison; the method used is in the outputs).
#' @return A list: `facteurs` (zone x month x species: method, landings of the
#'   species, muscles measured, mean weight, number landed, factor), `zone`
#'   (zone x species over the year: landings, number landed, mean weight,
#'   number per 454 g and 500 g) and `classe` (number landed by zone, species
#'   and weight class, `n_annee`).
weight_port_samples <- function(port, assigned, weighted, cfg, species_split = NULL) {
  landings <- landings_by_sample(assigned, "port")
  if (nrow(landings) == 0) return(list())
  unknown <- setdiff(as.character(landings$cod_esp), names(ziff_species))
  if (length(unknown) > 0) {
    stop("Landings with an unknown ZIFF species code: ", paste(unknown, collapse = ", "),
         call. = FALSE)
  }
  key <- function(...) paste(..., sep = "|")
  deb <- unique(landings[c("zone", "mois")])
  for (code in names(ziff_species)) {
    l <- landings[landings$cod_esp == as.integer(code), ]
    v <- l$kg_muscle[match(key(deb$zone, deb$mois), key(l$zone, l$mois))]
    deb[[paste0("deb_", code)]] <- ifelse(is.na(v), 0, v)
  }
  zones <- unique(deb$zone)
  method <- stats::setNames(port_split_method(zones, cfg, species_split), zones)
  share <- at_sea_species_share(weighted$facteurs)

  d <- port$details[!is.na(port$details$nb) & port$details$nb > 0, ]
  samples <- table_by(d, c("zone", "mois", "esp"), port_weight_stats)

  problems <- character(0)
  rows <- list()
  for (k in seq_len(nrow(deb))) {
    z <- deb$zone[k]
    m <- deb$mois[k]
    sampled <- samples$esp[samples$zone == z & samples$mois == m]
    if (method[[z]] == "at_sea") {
      s <- share[share$zone == z, ]
      if (nrow(s) == 0) {
        problems <- c(problems, paste0(
          "zone ", z, ": species split 'at_sea' but no at-sea sample in the zone; set ",
          "port_sample for it in params/port_species_rules.csv"))
        next
      }
      esp <- sort(unique(c(s$esp, if (deb$deb_617[k] > 0) ziff_species[["617"]])))
      kg <- deb$deb_612[k] * ifelse(esp %in% s$esp, s$share[match(esp, s$esp)], 0) +
        ifelse(esp == ziff_species[["617"]], deb$deb_617[k], 0)
    } else {
      if (length(sampled) != 1) {
        problems <- c(problems, paste0(
          "zone ", z, " month ", m, ": species split 'port_sample' needs one species sampled at ",
          "port, found ", if (length(sampled) == 0) "none" else paste(sampled, collapse = " and "),
          " (the landings would count twice); use at_sea"))
        next
      }
      esp <- sampled
      kg <- deb$deb_612[k] + deb$deb_617[k]
    }
    rows[[k]] <- data.frame(zone = z, mois = m, esp = esp, methode = method[[z]], deb_esp = kg)
  }
  if (length(problems) > 0) {
    stop("Port weighting of ", cfg$year, ":\n  ", paste(problems, collapse = "\n  "), call. = FALSE)
  }
  f <- do.call(rbind, rows)
  f <- f[f$deb_esp > 0, ]
  j <- match(key(f$zone, f$mois, f$esp), key(samples$zone, samples$mois, samples$esp))
  f$nb_musc <- samples$nb_musc[j]
  f$pds_moy <- samples$pds_moy[j]
  f$n_debarque <- f$deb_esp * 1000 / f$pds_moy
  f$facteur <- f$n_debarque / f$nb_musc

  no_sample <- is.na(j)
  if (any(no_sample)) {
    warning("Port weighting: landings of a species not sampled at port in their zone and month ",
            "(not weighted): ",
            paste0(f$zone[no_sample], " month ", f$mois[no_sample], " esp ", f$esp[no_sample], " (",
                   round(f$deb_esp[no_sample], 1), " kg)", collapse = ", "), call. = FALSE)
  }
  f <- f[order(f$zone, f$mois, f$esp), ]
  rownames(f) <- NULL

  w <- f[!is.na(f$facteur), ]
  cl <- stats::aggregate(d["nb"], d[c("zone", "mois", "esp", "poids")], sum)
  cl$n_poids <- cl$nb * w$facteur[match(key(cl$zone, cl$mois, cl$esp), key(w$zone, w$mois, w$esp))]
  cl <- cl[!is.na(cl$n_poids), ]
  classe <- stats::aggregate(cl["n_poids"], cl[c("zone", "esp", "poids")], sum)
  names(classe)[names(classe) == "n_poids"] <- "n_annee"
  classe <- classe[order(classe$zone, classe$esp, classe$poids), ]
  rownames(classe) <- NULL

  zone <- stats::aggregate(w[c("deb_esp", "n_debarque")], w[c("zone", "esp", "methode")], sum)
  zone$pds_moy <- zone$deb_esp * 1000 / zone$n_debarque
  zone$nb_454g <- 454 / zone$pds_moy
  zone$nb_500g <- 500 / zone$pds_moy
  zone <- zone[order(zone$zone, zone$esp), ]
  rownames(zone) <- NULL
  list(facteurs = f, zone = zone, classe = classe)
}
