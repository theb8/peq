# Size frequencies weighted by the landings (SAS step 3, `data pond2` by zone
# and `data pondgis` by gisement).
#
# For each sample (zone x month, or zone x gisement x month) and the landings
# assigned to it (assign_landings()):
#   pds_clas = nb_vif x w(taille) / 1000      muscle weight of a size class (kg),
#                                              w from the step 3 length-weight relation
#   n_taille = nb_vif x facteur                number landed in the size class
#   facteur  = deb_612 / pds_ech_musc_tot      (+ deb_617 / pds_ech_musc of esp 2, Iceland)
# deb_612: ZIFF landings of all scallops (code 612), split between the species
# as the sample is (by muscle weight): no typed species ratio. deb_617: ZIFF
# landings declared as Iceland scallop, counted for esp 2 only.
# n_annee = sum of n_taille over the months.

# ZIFF species codes: 612 = all scallops (split by the sample), 617 = Iceland scallop (esp 2).
ziff_species <- c("612" = NA, "617" = 2L)

# Grouping of the samples at each level of the weighting.
weighting_levels <- list(zone = c("zone", "mois"), gisement = c("zone", "gisement", "mois"))

#' Check the tows sampled once per species
#'
#' Some tows have one sample per species (same boat, date and tow number,
#' different `esp`). Their counts are added in the weighting, which is only
#' right if both samples are the same fraction of the catch: a tow whose
#' samples differ in `frac_ech` stops the run.
#'
#' @param tows Tows (from [prep_taille_header()]).
check_species_samples <- function(tows) {
  key <- paste(tows$nbpc, tows$date, tows$trait)
  twice <- key %in% key[duplicated(key)]
  if (!any(twice)) return(invisible(TRUE))
  fractions <- tapply(tows$frac_ech[twice], key[twice], function(x) length(unique(x)))
  bad <- names(fractions)[fractions > 1]
  if (length(bad) > 0) {
    rows <- tows[key %in% bad, ]
    stop("Tows sampled once per species with different sampling fractions (frac_ech); ",
         "their counts cannot be added in the weighting: ",
         paste0("boat ", rows$nbpc, " ", rows$date, " tow ", rows$trait, " esp ", rows$esp,
                " frac_ech ", rows$frac_ech, " (line ", rows$line, ")", collapse = "; "),
         call. = FALSE)
  }
  invisible(TRUE)
}

#' Weight the size frequencies of the samples by the landings
#'
#' @param details Length records (from [prep_taille_detail()]).
#' @param assigned Landings from [assign_landings()].
#' @param cfg Configuration from [load_config()].
#' @return A list: `facteurs` (one row per sample and species: landings,
#'   sampled muscle weight, species proportion, raising factor), `zone`
#'   (number landed by esp x zone x taille, SAS `Peq<year>__t.out`) and
#'   `gisement` (by esp x zone x gisement x taille, SAS `Freq_gis_<year>(t)`).
weight_sizes <- function(details, assigned, cfg) {
  lw <- read_length_weight(cfg, 3)
  out <- list(facteurs = list())
  for (level in names(weighting_levels)) {
    by <- weighting_levels[[level]]
    res <- weight_level(details, landings_by_sample(assigned, level), by, lw, cfg)
    if (is.null(res)) next
    out$facteurs[[level]] <- cbind(level = level, res$facteurs)
    keys <- c("esp", setdiff(by, "mois"), "taille")
    n <- stats::aggregate(res$sizes["n_taille"], res$sizes[keys], sum)
    names(n)[names(n) == "n_taille"] <- "n_annee"
    out[[level]] <- n[do.call(order, n[keys]), , drop = FALSE]
    rownames(out[[level]]) <- NULL
  }
  f <- out$facteurs
  for (level in names(f)) if (!"gisement" %in% names(f[[level]])) f[[level]]$gisement <- ""
  out$facteurs <- do.call(rbind, lapply(f, function(x) x[c("level", "zone", "gisement", "mois",
    "esp", "nb_vif", "pds_ech_musc", "pds_ech_musc_tot", "prop_pds", "deb_mois", "deb_esp",
    "facteur")]))
  rownames(out$facteurs) <- NULL
  out
}

#' Weighting at one level (zone or gisement)
#'
#' @param details Length records.
#' @param landings Landings by sample ([landings_by_sample()]).
#' @param by Grouping of the samples.
#' @param lw Step 3 length-weight relations ([read_length_weight()]).
#' @param cfg Configuration.
weight_level <- function(details, landings, by, lw, cfg) {
  if (nrow(landings) == 0) return(NULL)
  unknown <- setdiff(as.character(landings$cod_esp), names(ziff_species))
  if (length(unknown) > 0) {
    stop("Landings with an unknown ZIFF species code: ", paste(unknown, collapse = ", "),
         " (known: ", paste(names(ziff_species), collapse = ", "), ")", call. = FALSE)
  }
  key <- function(x) do.call(paste, c(x[by], sep = "|"))
  deb <- unique(landings[by])
  for (code in names(ziff_species)) {
    l <- landings[landings$cod_esp == as.integer(code), ]
    deb[[paste0("deb_", code)]] <- l$kg_muscle[match(key(deb), key(l))]
    deb[[paste0("deb_", code)]][is.na(deb[[paste0("deb_", code)]])] <- 0
  }

  d <- details[!is.na(details$nb_vif) & details$nb_vif > 0, ]
  d <- d[key(d) %in% key(deb), ]
  freq <- stats::aggregate(d["nb_vif"], d[c(by, "esp", "taille")], sum)

  # muscle weight of each size class (step 3 relation of the zone and species)
  i <- match(paste(freq$zone, freq$esp), paste(lw$zone, lw$esp))
  if (anyNA(i)) {
    miss <- unique(paste0(freq$zone[is.na(i)], " esp ", freq$esp[is.na(i)]))
    stop("No step 3 length-weight relation in params/length_weight.csv (", cfg$year, ") for ",
         paste(miss, collapse = ", "), ": needed to weight its samples by the landings",
         call. = FALSE)
  }
  freq$pds_clas <- freq$nb_vif * exp(lw$slope[i] * log(freq$taille) + lw$intercept[i]) / 1000

  # sampled muscle weight by sample and species, and of the whole sample
  f <- stats::aggregate(freq[c("nb_vif", "pds_clas")], freq[c(by, "esp")], sum)
  names(f)[names(f) == "pds_clas"] <- "pds_ech_musc"
  tot <- stats::aggregate(f["pds_ech_musc"], f[by], sum)
  f$pds_ech_musc_tot <- tot$pds_ech_musc[match(key(f), key(tot))]
  f$prop_pds <- f$pds_ech_musc / f$pds_ech_musc_tot
  j <- match(key(f), key(deb))
  f$deb_612 <- deb$deb_612[j]
  f$deb_617 <- deb$deb_617[j]
  iceland <- !is.na(f$esp) & f$esp == ziff_species[["617"]]

  no_iceland <- deb$deb_617 > 0 & !key(deb) %in% key(f[iceland, ])
  if (any(no_iceland)) {
    stop("Iceland scallop landings (ZIFF 617) with no Iceland scallop in their sample: ",
         paste(do.call(paste, deb[no_iceland, by]), collapse = ", "), call. = FALSE)
  }
  f$deb_mois <- f$deb_612 + f$deb_617
  f$deb_esp <- f$deb_612 * f$prop_pds + ifelse(iceland, f$deb_617, 0)
  f$facteur <- f$deb_612 / f$pds_ech_musc_tot + ifelse(iceland, f$deb_617 / f$pds_ech_musc, 0)

  k <- match(paste(key(freq), freq$esp), paste(key(f), f$esp))
  freq$n_taille <- freq$nb_vif * f$facteur[k]
  f <- f[do.call(order, f[c(by, "esp")]), ]
  rownames(f) <- NULL
  list(facteurs = f, sizes = freq)
}
