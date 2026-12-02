#' Check the zone of each tow against the zone of its quad (SAS step 3, part A)
#'
#' Applies `params/zone_journ_rules.csv` (zone expected from the quad, SAS
#' `z_journ`; some zones are not checked, see the rules) and adds `z_journ` and
#' `z_journ_rule`. Tows whose zone differs from `z_journ` are reported with a
#' warning (the run goes on, as in SAS, which prints them); list them with
#' [zone_mismatches()].
#'
#' @param tows Tows (with `zone` and `quad`).
#' @param cfg Configuration from [load_config()].
check_zone_journ <- function(tows, cfg) {
  tows <- add_rule_column(tows, cfg, "zone_journ", "z_journ")
  mismatch <- zone_mismatches(tows)
  if (nrow(mismatch) > 0) {
    warning(nrow(mismatch), " tow(s) whose zone differs from the zone of their quad (z_journ): ",
            "line(s) ", paste(utils::head(mismatch$line, 10), collapse = ", "), call. = FALSE)
  } else {
    message("zone check: the zone of every tow agrees with its quad")
  }
  tows
}

#' Tows whose zone differs from the zone of their quad
#'
#' @param tows Tows (from [check_zone_journ()]).
zone_mismatches <- function(tows) {
  differ <- is.na(tows$zone) | tows$zone != tows$z_journ
  fields <- intersect(c("line", "nbpc", "no_ech", "jour", "mois", "an", "trait", "zone", "quad",
                        "z_journ", "z_journ_rule"), names(tows))
  out <- tows[differ, fields, drop = FALSE]
  rownames(out) <- NULL
  out
}

#' Commercial size and size class of the length records (SAS step 3, part C)
#'
#' Applies `params/prerecruit_rules.csv` (commercial size in mm by zone and
#' species; "none" where it is not defined) and adds `taille_comm` and
#' `classe`: "pre" (pre-recruit, `taille` < `taille_comm`), "comm"
#' (commercial) or missing (no commercial size; SAS `gross`).
#'
#' @param details Length records (from [prep_taille_detail()]).
#' @param cfg Configuration from [load_config()].
add_size_class <- function(details, cfg) {
  out <- apply_rules(details, read_rules("prerecruit", cfg$year, cfg$root), "prerecruit")
  size <- suppressWarnings(as.numeric(out$value))
  bad <- is.na(size) & out$value != "none"
  if (any(bad)) {
    stop("prerecruit_rules.csv: result must be a size in mm or none, not ",
         paste(unique(out$value[bad]), collapse = ", "), call. = FALSE)
  }
  details$taille_comm <- size
  details$taille_comm_rule <- out$rule
  details$classe <- ifelse(is.na(size) | is.na(details$taille), NA_character_,
                           ifelse(details$taille < size, "pre", "comm"))
  counts <- table(paste0(out$value, " mm (rule ", out$rule, ")"))
  message("prerecruit: ", paste0(names(counts), ": ", counts, collapse = ", "))
  details
}

#' Weighted median as SAS computes it with a WEIGHT statement
#'
#' Values sorted, W = sum of the weights: the median is the first value whose
#' cumulative weight exceeds W / 2, or the mean of two consecutive values when
#' a cumulative weight equals W / 2 exactly. Records with a missing or zero
#' weight are left out.
#'
#' @param x Values.
#' @param w Weights.
weighted_median <- function(x, w) {
  ok <- !is.na(x) & !is.na(w) & w > 0
  if (!any(ok)) return(NA_real_)
  o <- order(x[ok])
  x <- x[ok][o]
  cum <- cumsum(w[ok][o])
  half <- cum[length(cum)] / 2
  i <- which(abs(cum - half) < 1e-9 * cum[length(cum)])
  if (length(i) > 0 && i[1] < length(x)) return((x[i[1]] + x[i[1] + 1]) / 2)
  x[which(cum > half)[1]]
}

#' Apply a summary to each group of records
#'
#' @param data Records.
#' @param by Grouping fields.
#' @param stats Function of the records of one group, returning a one-row data
#'   frame.
table_by <- function(data, by, stats) {
  groups <- group_rows(data, by)
  if (length(groups) == 0) {
    return(cbind(data[0, by, drop = FALSE], stats(data[0, , drop = FALSE])[0, , drop = FALSE]))
  }
  out <- do.call(rbind, lapply(groups, function(i) {
    cbind(data[i[1], by, drop = FALSE], stats(data[i, , drop = FALSE]))
  }))
  rownames(out) <- NULL
  out
}

#' Number and size of the scallops measured, for one group (SAS step 3, part B)
#'
#' `n_obs` (length records), `nb_tot` (live scallops, SAS sumwgt), and the
#' size of the live scallops: `taille_moy`, `taille_med`, `taille_min`,
#' `taille_max` (mm; records weighted by `nb_vif`).
#'
#' @param x Length records of the group.
size_stats <- function(x) {
  live <- !is.na(x$taille) & !is.na(x$nb_vif) & x$nb_vif > 0
  w <- x$nb_vif[live]
  t <- x$taille[live]
  data.frame(n_obs = nrow(x), nb_tot = sum_na(x$nb_vif),
             taille_moy = if (any(live)) sum(w * t) / sum(w) else NA_real_,
             taille_med = weighted_median(t, w),
             taille_min = if (any(live)) min(t) else NA_real_,
             taille_max = if (any(live)) max(t) else NA_real_)
}

#' Dead and pre-recruit scallops, for one group (SAS step 3, part C)
#'
#' `vif_tot`, `mort_tot`: live and dead scallops; `mort_p` = dead / (live +
#' dead) x 100. `vif_pre`, `vif_comm`: live scallops under and over the
#' commercial size; `pour_pre` = pre-recruits / (pre-recruits + commercial) x
#' 100, missing when the group has no commercial size.
#'
#' @param x Length records of the group (from [add_size_class()]).
mortality_stats <- function(x) {
  vif <- sum_na(x$nb_vif)
  mort <- sum_na(x$nb_mort)
  sized <- !is.na(x$classe)
  pre <- sum(x$nb_vif[sized & x$classe == "pre"], na.rm = TRUE)
  comm <- sum(x$nb_vif[sized & x$classe == "comm"], na.rm = TRUE)
  data.frame(vif_tot = vif, mort_tot = mort, mort_p = mort / (vif + mort) * 100,
             vif_pre = if (any(sized)) pre else NA_real_,
             vif_comm = if (any(sized)) comm else NA_real_,
             pour_pre = if (any(sized)) pre / (pre + comm) * 100 else NA_real_)
}

#' Groupings of the step 3 tables
#'
#' `sizes`: number and size of the scallops measured; `mortality`: dead and
#' pre-recruit percentages. As SAS step 3, species first.
size_tables <- list(
  zone = c("esp", "zone"),
  zone_mois = c("esp", "zone", "mois"),
  zone_nbpc_mois = c("esp", "zone", "nbpc", "mois"),
  gisement = c("esp", "gisement"),
  gisement_mois = c("esp", "gisement", "mois")
)
#' @rdname size_tables
mortality_tables <- list(
  zone = c("esp", "zone"),
  zone_nbpc_mois = c("esp", "zone", "nbpc", "mois"),
  gisement = c("esp", "gisement"),
  trait = c("esp", "zone", "nbpc", "jour", "mois", "trait")
)

#' Size tables of the at-sea samples (SAS step 3, parts B and C)
#'
#' Unweighted (each scallop measured counts once): the number and size of the
#' scallops by [size_tables], the dead and pre-recruit percentages by
#' [mortality_tables], and `freq`, the number of live scallops of each length
#' by species, zone and month (input of the weighting by landings).
#'
#' Returns a list with `sizes`, `mortality` (lists of tables) and `freq`.
#'
#' @param details Length records (from [add_size_class()]).
estimate_sizes <- function(details) {
  details <- details[!is.na(details$taille), ]
  sizes <- lapply(size_tables, function(by) table_by(details, by, size_stats))
  mortality <- lapply(mortality_tables, function(by) table_by(details, by, mortality_stats))
  freq <- table_by(details, c("esp", "zone", "mois", "taille"),
                   function(x) data.frame(nb_vif = sum_na(x$nb_vif)))
  message("sizes: ", nrow(details), " length records; ",
          paste0(names(sizes), " (", vapply(sizes, nrow, 0), ")", collapse = ", "))
  list(sizes = sizes, mortality = mortality, freq = freq)
}
