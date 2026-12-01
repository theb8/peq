#' Four-digit year from the two-digit year of the raw files
#'
#' 85-99 -> 1985-1999, 00-84 -> 2000-2084; four-digit years are kept.
#'
#' @param an Year as read.
full_year <- function(an) {
  ifelse(is.na(an) | an >= 1000, an, ifelse(an >= 85, 1900L + an, 2000L + an))
}

#' Decimal degrees from degrees and decimal minutes
#'
#' @param deg Degrees.
#' @param min Minutes (decimal).
#' @param west TRUE for a longitude west of Greenwich (result is negative).
decimal_degrees <- function(deg, min, west = FALSE) {
  x <- deg + min / 60
  if (west) -x else x
}

#' Prepare the header records of the at-sea sampling (taille)
#'
#' Adds the four-digit year (`an`, as SAS does), the sampling `date`, and the
#' start and end positions of the tow in decimal degrees: `lat_deb`, `lon_deb`,
#' `lat_fin`, `lon_fin` (longitudes negative, i.e. west). SAS step 1 calls the
#' start position `latd`/`longd`.
#'
#' @param header Header records (from [read_raw()], after corrections).
prep_taille_header <- function(header) {
  header$an <- as.integer(full_year(header$an))
  header$date <- as.Date(sprintf("%04d-%02d-%02d", header$an, header$mois, header$jour))
  header$lat_deb <- decimal_degrees(header$la_deg_m, header$la_min_m)
  header$lon_deb <- decimal_degrees(header$lo_deg_m, header$lo_min_m, west = TRUE)
  header$lat_fin <- decimal_degrees(header$la_deg_r, header$la_min_r)
  header$lon_fin <- decimal_degrees(header$lo_deg_r, header$lo_min_r, west = TRUE)
  header
}
