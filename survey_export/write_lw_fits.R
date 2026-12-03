# ========================================================================== #
# Length-weight fits of the research surveys, for peq
#
# To be copied into the survey programs (Recherche/Mission/Program/) and run
# after build_biometry_from_survey_data.R. Base R only.
#
#   load(".../BaseDonnées/Biometrie_Petoncle_releve.Rdata")   # bio_pet
#   write_lw_fits(bio_pet, annee = 2022, out_dir = ".../Output_R/lw_fits")
#
# Writes lw_fits_<annee>.csv: one row per fit, for every zone and species with
# biometry that year: one fit per sub-zone (s_zone) and one for the whole zone
# (s_zone = "global"). The model is the one of write_survey() (Fonction_rech.R,
# reg_ml()): lm(log(pds_musc) ~ log(taille)), muscle weight in g, length in mm.
# A sub-zone fit gives the same coefficients as write_survey() for that year,
# zone, sub-zone and species. Differences with write_survey(): no fallback to
# another year or to the whole zone (a fit exists only where there are data),
# and rows with a length or weight <= 0 are left out (counted in n_dropped)
# instead of stopping lm().
#
# Rerunning for a year overwrites its file (a refit). peq compares the values it
# uses with these files and stops if they differ; there,
# update_length_weight() copies the new values into params/length_weight.csv.
#
# fit_id = <annee>_<zone>_<s_zone or global>_<espece>, e.g. 2022_20A_global_G.
# espece: G = géant (peq esp 1), I = Islande (peq esp 2).
# ========================================================================== #

# Minimum number of individuals for a fit.
lw_min_n <- 10

#' Fit one length-weight relation
#'
#' @param x Biometry rows (columns taille, pds_musc).
#' @param annee,zone,s_zone,espece Labels of the fit (s_zone "global" for the
#'   whole zone).
#' @return One-row data frame, or NULL when fewer than `lw_min_n` usable rows.
fit_lw <- function(x, annee, zone, s_zone, espece) {
  usable <- is.finite(x$taille) & is.finite(x$pds_musc) & x$taille > 0 & x$pds_musc > 0
  n_dropped <- sum(!usable & !(is.na(x$taille) | is.na(x$pds_musc)))
  x <- x[usable, ]
  if (nrow(x) < lw_min_n) {
    message("no fit for ", annee, " ", zone, " ", s_zone, " ", espece, ": ", nrow(x),
            " individual(s)")
    return(NULL)
  }
  regr <- stats::lm(log(pds_musc) ~ log(taille), data = x)
  s <- summary(regr)
  data.frame(
    fit_id = paste(annee, zone, s_zone, espece, sep = "_"),
    annee = annee, zone = zone, s_zone = s_zone, espece = espece,
    esp = c(G = 1L, I = 2L)[[espece]],
    intercept = unname(stats::coef(regr)[1]),
    slope = unname(stats::coef(regr)[2]),
    n = nrow(x), n_dropped = n_dropped,
    r2 = s$r.squared, sigma = s$sigma,
    taille_min = min(x$taille), taille_max = max(x$taille),
    fit_date = format(Sys.Date()),
    stringsAsFactors = FALSE
  )
}

#' All length-weight fits of one survey year
#'
#' @param bio_pet Biometry of all surveys (build_biometry_from_survey_data.R).
#' @param annee Survey year.
#' @return Data frame, one row per fit.
lw_fits <- function(bio_pet, annee) {
  bio <- bio_pet[bio_pet$annee %in% annee & bio_pet$espece %in% c("G", "I"), ]
  if (nrow(bio) == 0) stop("No biometry for ", annee, call. = FALSE)
  # "NA" (16F) and blank mean no sub-zone
  s_zone <- as.character(bio$s_zone)
  s_zone[is.na(s_zone) | s_zone %in% c("", "NA")] <- NA
  bio$s_zone <- s_zone

  fits <- list()
  for (zone in sort(unique(bio$zone))) {
    for (espece in sort(unique(bio$espece[bio$zone == zone]))) {
      x <- bio[bio$zone == zone & bio$espece == espece, ]
      fits[[length(fits) + 1]] <- fit_lw(x, annee, zone, "global", espece)
      for (s in sort(unique(stats::na.omit(x$s_zone)))) {
        fits[[length(fits) + 1]] <- fit_lw(x[x$s_zone %in% s, ], annee, zone, s, espece)
      }
    }
  }
  out <- do.call(rbind, fits)
  rownames(out) <- NULL
  out
}

#' Write the length-weight fits of one survey year
#'
#' @param bio_pet Biometry of all surveys.
#' @param annee Survey year.
#' @param out_dir Folder of the lw_fits_<annee>.csv files (shared with peq).
#' @return The fits, invisibly.
write_lw_fits <- function(bio_pet, annee, out_dir) {
  fits <- lw_fits(bio_pet, annee)
  if (!dir.exists(out_dir)) dir.create(out_dir, recursive = TRUE)
  file <- file.path(out_dir, paste0("lw_fits_", annee, ".csv"))
  utils::write.csv(fits, file, row.names = FALSE, fileEncoding = "UTF-8")
  message(nrow(fits), " fit(s) written to ", file)
  invisible(fits)
}
