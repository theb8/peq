#' Catch, effort and CPUE of each tow
#'
#' As SAS step 1:
#' - `kg_tot` = tow weight in shell: `pd_trait` if `typ_tr` = "C", `pd_trait` x
#'   `shell_to_muscle` (config.yml) if "M", missing otherwise;
#' - `kg_musc` = `kg_tot` / `shell_to_muscle` (muscle weight, kg);
#' - `duree_h` = `duree` / 60 (SAS replaces `duree` by hours; peq keeps both);
#' - `effort` = `duree_h` x `larg_m` (h m);
#' - `pue` = `kg_musc` / `effort` (kg / h m).
#'
#' Also applies two rule sets: `params/esp_rules.csv` (species of a tow whose
#' species is missing) and `params/estimate_use_rules.csv` (`estimate_use`:
#' which tables the tow is used in, see [estimate_cpue()]).
#'
#' @param tows Tows with distances (from [add_tow_distance()]).
#' @param cfg Configuration from [load_config()].
add_tow_cpue <- function(tows, cfg) {
  factor <- cfg$constants$shell_to_muscle
  tows <- add_rule_column(tows, cfg, "esp")
  tows <- add_rule_column(tows, cfg, "estimate_use")
  bad <- setdiff(unique(tows$estimate_use), names(estimate_use_values))
  if (length(bad) > 0) {
    stop("estimate_use_rules.csv: unknown result(s) ", paste(bad, collapse = ", "),
         " (allowed: ", paste(names(estimate_use_values), collapse = ", "), ")", call. = FALSE)
  }

  tows$kg_tot <- ifelse(tows$typ_tr %in% "C", tows$pd_trait,
                        ifelse(tows$typ_tr %in% "M", tows$pd_trait * factor, NA_real_))
  tows$kg_musc <- tows$kg_tot / factor
  tows$duree_h <- tows$duree / 60
  tows$effort <- tows$duree_h * tows$larg_m
  tows$pue <- tows$kg_musc / tows$effort

  no_weight <- is.na(tows$kg_tot) & tows$estimate_use != "none"
  if (any(no_weight)) {
    warning(sum(no_weight), " tow(s) used in the estimates have no catch weight ",
            "(pd_trait missing or typ_tr not C/M): line(s) ",
            paste(utils::head(tows$line[no_weight], 10), collapse = ", "), call. = FALSE)
  }
  tows
}

#' Values of `estimate_use` and the tables they enter
estimate_use_values <- c(all = "every table",
                         species = "tables by species only (not the zone total)",
                         none = "no table")

#' Groupings of the CPUE tables of SAS step 1
#'
#' `by`: grouping fields; `use`: values of `estimate_use` that enter the table.
#' The zone table mixes species, so it leaves out the tows marked "species".
cpue_tables <- list(
  zone = list(by = "zone", use = "all"),
  zone_esp = list(by = c("zone", "esp"), use = c("all", "species")),
  zone_nbpc_esp = list(by = c("zone", "nbpc", "esp"), use = c("all", "species")),
  zone_nbpc_mois_esp = list(by = c("zone", "nbpc", "mois", "esp"), use = c("all", "species")),
  zone_gisement_esp = list(by = c("zone", "gisement", "esp"), use = c("all", "species"))
)

#' Sum, mean, variance and covariance that ignore missing values (as SAS)
#'
#' All missing gives NA (not 0); variance and covariance need 2 values.
#' @param x,y Numeric vectors.
#' @name sas_stats
sum_na <- function(x) if (all(is.na(x))) NA_real_ else sum(x, na.rm = TRUE)
#' @rdname sas_stats
mean_na <- function(x) if (all(is.na(x))) NA_real_ else mean(x, na.rm = TRUE)
#' @rdname sas_stats
var_na <- function(x) if (sum(!is.na(x)) < 2) NA_real_ else stats::var(x, na.rm = TRUE)
#' @rdname sas_stats
cov_na <- function(x, y) {
  ok <- !is.na(x) & !is.na(y)
  if (sum(ok) < 2) NA_real_ else stats::cov(x[ok], y[ok])
}

#' CPUE and its variance for one group of tows
#'
#' SAS step 1 (H. Bourdages, 2002): the CPUE of the group is a ratio of means,
#' `pue` = mean(kg_musc) / mean(effort), with the variance of a ratio (Mood,
#' Graybill and Boes, p. 181):
#' `varpue` = pue^2 x (var(kg_musc) / mean(kg_musc)^2 + var(effort) / mean(effort)^2
#'            - 2 cov(kg_musc, effort) / (mean(kg_musc) mean(effort)))`,
#' `sepue` = sqrt(varpue / n_pue), `ic1`/`ic2` = pue -/+ ci_multiplier x sepue.
#' Also the older totals: `pue1` = kg_musc / (t_duree x mm_larg), `biomasse`
#' (g/m2) = kg_musc x 1000 / (t_dist x mm_larg), `capt_h` = kg_musc / t_duree.
#'
#' @param tows Tows of the group (from [add_tow_cpue()]).
#' @param cfg Configuration from [load_config()].
cpue_stats <- function(tows, cfg) {
  m_kg <- mean_na(tows$kg_musc)
  m_eff <- mean_na(tows$effort)
  pue <- m_kg / m_eff
  varpue <- pue^2 * (var_na(tows$kg_musc) / m_kg^2 + var_na(tows$effort) / m_eff^2 -
                       2 * cov_na(tows$kg_musc, tows$effort) / (m_kg * m_eff))
  n_pue <- sum(!is.na(tows$pue))
  sepue <- sqrt(varpue) / sqrt(n_pue)

  kg_musc <- sum_na(tows$kg_tot) / cfg$constants$shell_to_muscle
  t_duree <- sum_na(tows$duree_h)
  mm_larg <- mean_na(tows$larg_m)
  t_dist <- sum_na(tows$distance)
  data.frame(n_traits = nrow(tows), kg_musc = kg_musc, t_duree = t_duree, mm_larg = mm_larg,
             t_dist = t_dist, pue1 = kg_musc / (t_duree * mm_larg),
             biomasse = kg_musc * 1000 / (t_dist * mm_larg), effort = sum_na(tows$effort),
             capt_h = kg_musc / t_duree, pue = pue, varpue = varpue, sepue = sepue,
             ic1 = pue - cfg$constants$ci_multiplier * sepue,
             ic2 = pue + cfg$constants$ci_multiplier * sepue, n_pue = n_pue)
}

#' Split rows into groups, missing values forming their own group (as SAS `by`)
#'
#' Returns a list of row indices, in the order of the grouping fields.
#' @param data Records.
#' @param by Grouping fields.
group_rows <- function(data, by) {
  if (nrow(data) == 0) {
    return(list())
  }
  ord <- do.call(order, unname(as.list(data[by])))
  key <- do.call(paste, c(lapply(data[by], function(v) ifelse(is.na(v), "\001NA", as.character(v))),
                          sep = "\r"))
  key <- factor(key[ord], levels = unique(key[ord]))
  split(ord, key)
}

#' CPUE table for one grouping
#'
#' @param tows Tows (from [add_tow_cpue()]).
#' @param by Grouping fields.
#' @param cfg Configuration from [load_config()].
cpue_by <- function(tows, by, cfg) {
  groups <- group_rows(tows, by)
  if (length(groups) == 0) {
    # No tows: a table with the same columns and no rows
    return(cbind(tows[0, by, drop = FALSE], cpue_stats(tows[0, ], cfg)[0, ]))
  }
  rows <- lapply(groups, function(i) cbind(tows[i[1], by, drop = FALSE], cpue_stats(tows[i, ], cfg)))
  out <- do.call(rbind, rows)
  rownames(out) <- NULL
  out
}

#' CPUE tables of SAS step 1
#'
#' One table per grouping of [cpue_tables]: by zone; zone x species; zone x
#' boat x species; zone x boat x month x species; zone x gisement x species.
#' Each table uses the tows whose `estimate_use` allows it (the zone table
#' leaves out the tows marked "species"; no table uses "none").
#'
#' Returns a named list of tables, plus `tows`: one row per tow with its CPUE.
#'
#' @param tows Tows (from [add_tow_cpue()]).
#' @param cfg Configuration from [load_config()].
estimate_cpue <- function(tows, cfg) {
  out <- lapply(cpue_tables, function(t) cpue_by(tows[tows$estimate_use %in% t$use, ], t$by, cfg))
  keep <- c("nbpc", "no_ech", "an", "mois", "jour", "trait", "zone", "quad", "gisement", "esp",
            "estimate_use", "estimate_use_rule", "lat_deb", "lon_deb", "lat_fin", "lon_fin",
            "prof", "duree", "duree_h", "larg_m", "vitesse", "distance", "val_pos",
            "pd_trait", "typ_tr", "kg_tot", "kg_musc", "effort", "pue")
  tows <- tows[do.call(order, unname(as.list(tows[c("zone", "mois", "jour", "nbpc", "trait", "esp")]))), ]
  out$tows <- tows[, intersect(keep, names(tows))]
  rownames(out$tows) <- NULL
  message("cpue: ", sum(tows$estimate_use != "none"), " of ", nrow(tows), " tows used; ",
          paste0(names(cpue_tables), " (", vapply(out[names(cpue_tables)], nrow, 0), ")",
                 collapse = ", "))
  out
}

#' Mean start position of the tows, and CPUE, for mapping
#'
#' As the map exports of SAS step 1 (`.out` files, for AXUM), from the tows not
#' marked "none" in `estimate_use`:
#' - `jour`: mean start position by boat, zone and day (SAS `_m_SE_.tot.out`);
#' - `zone`: by zone, with the CPUE of the zone table (`_m_u_SE_.zon.out`);
#' - `mois`: by boat, zone and month, with the CPUE of each species
#'   (`_m_u_SE_.mois.out`).
#' Longitudes are negative (west); SAS writes them positive in `zon`/`mois`.
#'
#' @param tows Tows (from [add_tow_cpue()]).
#' @param cpue Tables from [estimate_cpue()].
map_positions <- function(tows, cpue) {
  tows <- tows[tows$estimate_use != "none", ]
  mean_position <- function(by) {
    groups <- group_rows(tows, by)
    if (length(groups) == 0) {
      return(cbind(tows[0, by, drop = FALSE], data.frame(lon_moy = numeric(0), lat_moy = numeric(0))))
    }
    out <- do.call(rbind, lapply(groups, function(i) {
      cbind(tows[i[1], by, drop = FALSE],
            data.frame(lon_moy = mean_na(tows$lon_deb[i]), lat_moy = mean_na(tows$lat_deb[i])))
    }))
    rownames(out) <- NULL
    out
  }
  day <- mean_position(c("nbpc", "zone", "an", "mois", "jour"))
  zone <- merge(mean_position("zone"), cpue$zone[, c("zone", "pue")], by = "zone", all.x = TRUE)
  month <- merge(mean_position(c("nbpc", "zone", "an", "mois")),
                 cpue$zone_nbpc_mois_esp[, c("zone", "nbpc", "mois", "esp", "pue")],
                 by = c("nbpc", "zone", "mois"), all.x = TRUE)
  month <- month[order(month$nbpc, month$zone, month$mois, month$esp), ]
  rownames(month) <- NULL
  list(jour = day[, c("zone", "nbpc", "jour", "mois", "an", "lon_moy", "lat_moy")],
       zone = zone, mois = month)
}

#' Write the CPUE tables and map positions of the year
#'
#' Writes `cpue_<table>.csv` and `carte_<map>.csv` in the output folder, with
#' the descriptive column names of `params/field_names.csv`.
#'
#' @param cpue Tables from [estimate_cpue()].
#' @param maps Tables from [map_positions()].
#' @param cfg Configuration from [load_config()].
write_estimates <- function(cpue, maps, cfg) {
  fields <- read_field_names(cfg$root)
  for (name in names(cpue)) {
    write_output(translate_names(cpue[[name]], fields), cfg, paste0("cpue_", name, ".csv"))
  }
  for (name in names(maps)) {
    write_output(translate_names(maps[[name]], fields), cfg, paste0("carte_", name, ".csv"))
  }
}
