#' Ellipsoidal distance (m) between two series of positions (WGS84)
#'
#' Uses sf with lwgeom (s2 switched off for the call): geodesic distance on the
#' WGS84 ellipsoid, within a few cm of the legacy SAS routine (GEO_SAS.SUB,
#' Hradilek method, Clarke 1866 ellipsoid). Missing positions give NA.
#'
#' @param lon1,lat1 Start positions (decimal degrees, west negative).
#' @param lon2,lat2 End positions.
geodesic_distance <- function(lon1, lat1, lon2, lat2) {
  out <- rep(NA_real_, length(lon1))
  ok <- stats::complete.cases(lon1, lat1, lon2, lat2)
  if (!any(ok)) {
    return(out)
  }
  old <- suppressMessages(sf::sf_use_s2(FALSE))
  on.exit(suppressMessages(sf::sf_use_s2(old)))
  start <- sf::st_as_sf(data.frame(x = lon1[ok], y = lat1[ok]), coords = c("x", "y"), crs = 4326)
  end <- sf::st_as_sf(data.frame(x = lon2[ok], y = lat2[ok]), coords = c("x", "y"), crs = 4326)
  # suppressMessages: lwgeom prints its library versions when first used
  out[ok] <- as.numeric(suppressMessages(sf::st_distance(start, end, by_element = TRUE)))
  out
}

#' Distance of each tow
#'
#' As SAS step 1:
#' - `dist_vit` = vitesse (knots) x 1852 / 60 x duree (minutes), in m;
#' - `dist_pos` = distance between the start and end positions, in m (0.01);
#' - `distance` = `dist_pos` if it is within [min, max] x `dist_vit`
#'   (`distance_tolerance` in config.yml), otherwise `dist_vit`;
#' - `val_pos` = "OK" when the positions are used, "Pos?" otherwise.
#'
#' When only one of the two distances can be computed, it is used (SAS gives a
#' missing distance in that case).
#'
#' @param tows Prepared tows (from [prep_taille_header()]).
#' @param cfg Configuration from [load_config()].
add_tow_distance <- function(tows, cfg) {
  tolerance <- cfg$constants$distance_tolerance
  tows$dist_vit <- tows$vitesse * 1852 / 60 * tows$duree
  tows$dist_pos <- round(geodesic_distance(tows$lon_deb, tows$lat_deb,
                                           tows$lon_fin, tows$lat_fin), 2)

  use_pos <- !is.na(tows$dist_pos) &
    (is.na(tows$dist_vit) | (tows$dist_pos >= tolerance$min * tows$dist_vit &
                               tows$dist_pos <= tolerance$max * tows$dist_vit))
  tows$distance <- ifelse(use_pos, tows$dist_pos, tows$dist_vit)
  tows$val_pos <- ifelse(use_pos, "OK", "Pos?")

  message("distance: positions used for ", sum(use_pos), " tows, speed x duration for ",
          sum(!use_pos & !is.na(tows$distance)), ", missing for ", sum(is.na(tows$distance)))
  tows
}
