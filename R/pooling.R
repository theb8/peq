# Which landings weight which sample (SAS step 3, `data pond2` by zone and
# `data pondgis` by gisement, where summed months were typed into a sampled
# month).
#
# A landing (zone x month, or zone x gisement x month) is used as is when that
# month has length samples. Otherwise years/<year>/pooling.csv must say what
# to do with it: `pool` (counted with the sample of another month, or of
# another gisement) or `exclude` (not weighted). A pooling row can also send
# the landings of a sampled month to another sample (SAS 2025: Dix-milles
# April -> March).
# Only zones with samples are checked: a landing of a sampled zone that is
# neither sampled nor in pooling.csv stops the run; zones without samples are
# listed in a warning.
# Level `port` (SAS step 4, `data deb`): the same for the port samples (zone x
# month); a port `exclude` row may name a gisement to leave out part of a
# zone's landings (SAS 2025: zone 15, Blanc-Sablon quads only).

# Columns of years/<year>/pooling.csv.
pooling_columns <- c("level", "zone", "gisement", "mois", "action", "sample_gisement",
                     "sample_mois", "note")

#' Zones weighted by gisement in a year
#'
#' `params/gisement_weighting.csv`, rows valid in the year.
#'
#' @param cfg Configuration from [load_config()].
gisement_weighting_zones <- function(cfg) {
  file <- file.path(cfg$root, "params", "gisement_weighting.csv")
  x <- utils::read.csv(file, colClasses = "character", na.strings = "", encoding = "UTF-8",
                       strip.white = TRUE)
  x$valid_from <- suppressWarnings(as.numeric(x$valid_from))
  x$valid_to <- suppressWarnings(as.numeric(x$valid_to))
  unique(valid_in(x, cfg$year)$zone)
}

#' Read the pooling choices of the year
#'
#' Reads `years/<year>/pooling.csv` (header only if nothing is pooled). Stops
#' on an invalid row, with its line number.
#'
#' @param cfg Configuration from [load_config()].
read_pooling <- function(cfg) {
  path <- file.path(cfg$year_dir, "pooling.csv")
  if (!file.exists(path)) {
    stop(path, " not found. It says which landings are counted with which sample ",
         "(columns: ", paste(pooling_columns, collapse = ", "), "); ",
         "a header line alone if nothing is pooled.", call. = FALSE)
  }
  x <- utils::read.csv(path, colClasses = "character", na.strings = character(0),
                       encoding = "UTF-8", strip.white = TRUE)
  missing <- setdiff(pooling_columns, names(x))
  if (length(missing) > 0) {
    stop(path, ": missing column(s) ", paste(missing, collapse = ", "), call. = FALSE)
  }
  x <- x[pooling_columns]
  line <- seq_len(nrow(x)) + 1L
  x$mois <- suppressWarnings(as.integer(x$mois))
  x$sample_mois <- suppressWarnings(as.integer(x$sample_mois))
  zones <- gisement_weighting_zones(cfg)

  problems <- character(0)
  check <- function(bad, what) {
    if (any(bad)) problems <<- c(problems, paste0(what, " (line(s) ",
                                                   paste(line[bad], collapse = ", "), ")"))
  }
  is_zone <- x$level == "zone"
  is_gis <- x$level == "gisement"
  is_port <- x$level == "port"
  pool <- x$action == "pool"
  check(!is_zone & !is_gis & !is_port, "level must be zone, gisement or port")
  check(!x$action %in% c("pool", "exclude"), "action must be pool or exclude")
  check(!nzchar(x$zone), "zone needed on every row")
  check(is.na(x$mois) | !x$mois %in% 1:12, "mois must be 1 to 12")
  check(pool & (is.na(x$sample_mois) | !x$sample_mois %in% 1:12),
        "a pool row needs sample_mois (1 to 12)")
  check(x$action == "exclude" & (!is.na(x$sample_mois) | nzchar(x$sample_gisement)),
        "an exclude row has no sample_gisement or sample_mois")
  check(is_zone & (nzchar(x$gisement) | nzchar(x$sample_gisement)),
        "a zone row has no gisement or sample_gisement")
  check(is_port & (nzchar(x$sample_gisement) | (pool & nzchar(x$gisement))),
        "a port row has no sample_gisement, and a gisement only to exclude it")
  check(is_gis & !nzchar(x$gisement), "a gisement row needs gisement")
  check(is_gis & pool & !nzchar(x$sample_gisement), "a gisement pool row needs sample_gisement")
  check(is_gis & !x$zone %in% zones,
        paste0("zone not weighted by gisement in ", cfg$year, " (params/gisement_weighting.csv: ",
               paste(zones, collapse = ", "), ")"))
  key <- paste(x$level, x$zone, x$gisement, x$mois, sep = "|")
  check(key %in% key[duplicated(key)], "same level, zone, gisement and mois on two rows")
  if (length(problems) > 0) {
    stop(path, ":\n  ", paste(problems, collapse = "\n  "), call. = FALSE)
  }
  x$line <- line
  x
}

#' Zone, gisement and month of the length samples
#'
#' Groups with at least one live scallop measured.
#'
#' @param details Length records (from [prep_taille_detail()]).
sampled_groups <- function(details) {
  d <- details[!is.na(details$nb_vif) & details$nb_vif > 0, c("zone", "gisement", "mois")]
  d <- unique(d)
  rownames(d) <- NULL
  d
}

#' Assign each landing to the sample that it weights
#'
#' Two levels, as in SAS step 3: `zone` (landings by zone and month, all
#' zones) and `gisement` (by zone, gisement and month, for the zones of
#' `params/gisement_weighting.csv`). Each landing gets a `status`:
#' - `sampled`: its month (and gisement) has samples;
#' - `pooled`: counted with the sample of `sample_gisement` / `sample_mois`
#'   (pooling.csv);
#' - `excluded`: not weighted (pooling.csv);
#' - `zone not sampled`: the zone has no sample this year (warning).
#'
#' Stops if a landing of a sampled zone is neither sampled nor in pooling.csv,
#' or if a pooling row names a landing that does not exist or a sample that
#' does not exist.
#'
#' @param landings Landings from [read_landings()].
#' @param pooling Pooling rows from [read_pooling()].
#' @param details Length records (from [prep_taille_detail()]).
#' @param cfg Configuration from [load_config()].
assign_landings <- function(landings, pooling, details, cfg) {
  samples <- sampled_groups(details)
  gis_zones <- gisement_weighting_zones(cfg)

  levels <- list(
    zone = list(by = c("zone", "mois"), data = landings),
    gisement = list(by = c("zone", "gisement", "mois"),
                    data = landings[landings$zone %in% gis_zones, ])
  )
  problems <- character(0)
  out <- list()
  for (level in names(levels)) {
    by <- levels[[level]]$by
    l <- levels[[level]]$data
    if (nrow(l) == 0) next
    l <- stats::aggregate(l["kg_muscle"], l[c(by, "cod_esp")], sum)
    if (level == "zone") l$gisement <- ""
    key <- function(x, cols) do.call(paste, c(x[cols], sep = "|"))
    sample_key <- key(unique(samples[by]), by)
    p <- pooling[pooling$level == level, ]

    # pooling rows: the landing and the target sample must exist
    target <- if (level == "zone") data.frame(zone = p$zone, mois = p$sample_mois)
              else data.frame(zone = p$zone, gisement = p$sample_gisement, mois = p$sample_mois)
    no_landing <- !key(p, by) %in% key(l, by)
    no_sample <- p$action == "pool" & !key(target, by) %in% sample_key
    if (any(no_landing)) {
      problems <- c(problems, paste0("pooling.csv: no ", level, " landing for line(s) ",
                                     paste(p$line[no_landing], collapse = ", ")))
    }
    if (any(no_sample)) {
      problems <- c(problems, paste0("pooling.csv: no sample for the target of line(s) ",
                                     paste(p$line[no_sample], collapse = ", ")))
    }

    i <- match(key(l, by), key(p, by))
    sampled_zone <- l$zone %in% samples$zone
    l$status <- ifelse(!is.na(i), ifelse(p$action[i] == "pool", "pooled", "excluded"),
                       ifelse(key(l, by) %in% sample_key, "sampled",
                              ifelse(sampled_zone, "missing", "zone not sampled")))
    l$sample_gisement <- ifelse(l$status == "sampled", l$gisement,
                                ifelse(l$status == "pooled", p$sample_gisement[i], ""))
    l$sample_mois <- ifelse(l$status == "sampled", l$mois,
                            ifelse(l$status == "pooled", p$sample_mois[i], NA))
    l$note <- ifelse(is.na(i), "", p$note[i])
    missing <- l$status == "missing"
    if (any(missing)) {
      problems <- c(problems, paste0(
        level, " landings of a sampled zone with no sample that month and no line in ",
        "pooling.csv (pool or exclude them): ",
        paste0(unique(do.call(paste, c(l[missing, by], sep = " "))), " (",
               round(tapply(l$kg_muscle[missing], key(l[missing, ], by), sum)), " kg)",
               collapse = ", ")))
    }
    l$level <- level
    out[[level]] <- l[c("level", "zone", "gisement", "mois", "cod_esp", "kg_muscle", "status",
                        "sample_gisement", "sample_mois", "note")]
  }
  if (length(problems) > 0) {
    stop("Landings and samples of ", cfg$year, ":\n  ", paste(problems, collapse = "\n  "),
         call. = FALSE)
  }
  out <- do.call(rbind, out)
  out <- out[order(out$level != "zone", out$zone, out$gisement, out$mois, out$cod_esp), ]
  rownames(out) <- NULL

  unsampled <- out[out$level == "zone" & out$status == "zone not sampled", ]
  if (nrow(unsampled) > 0) {
    kg <- tapply(unsampled$kg_muscle, unsampled$zone, sum)
    warning("Landings of zones without samples in ", cfg$year, " (not weighted): ",
            paste0(names(kg), " (", round(kg), " kg)", collapse = ", "), call. = FALSE)
  }
  out
}

#' Landings by sample
#'
#' Sums the landings assigned to each sample (status sampled or pooled), by
#' ZIFF species code: the monthly landings (SAS `deb_mois`, before the species
#' split) of the weighting.
#'
#' @param assigned Landings from [assign_landings()].
#' @param level "zone", "gisement" or "port".
landings_by_sample <- function(assigned, level) {
  a <- assigned[assigned$level == level & assigned$status %in% c("sampled", "pooled"), ]
  by_zone <- level %in% c("zone", "port")
  if (nrow(a) == 0) {
    out <- data.frame(zone = character(0), gisement = character(0), mois = integer(0),
                      cod_esp = integer(0), kg_muscle = numeric(0))
    return(if (by_zone) out[c("zone", "mois", "cod_esp", "kg_muscle")] else out)
  }
  if (by_zone) {
    out <- stats::aggregate(a["kg_muscle"], list(zone = a$zone, mois = a$sample_mois,
                                                 cod_esp = a$cod_esp), sum)
  } else {
    out <- stats::aggregate(a["kg_muscle"], list(zone = a$zone, gisement = a$sample_gisement,
                                                 mois = a$sample_mois, cod_esp = a$cod_esp), sum)
  }
  out <- out[do.call(order, out[setdiff(names(out), "kg_muscle")]), , drop = FALSE]
  rownames(out) <- NULL
  out
}

#' Assign each landing to the port sample that it weights (SAS step 4)
#'
#' As [assign_landings()], with the port samples (zone x month) and the
#' `port` rows of pooling.csv. Landings are kept by zone, gisement, month and
#' ZIFF species code; a port `exclude` row with a gisement leaves out that
#' gisement only (e.g. the quads of zone 15 outside Blanc-Sablon), a row
#' without gisement applies to the whole zone and month.
#'
#' @param landings Landings from [read_landings()].
#' @param pooling Pooling rows from [read_pooling()].
#' @param port Port samples from [prep_port_samples()].
#' @param cfg Configuration from [load_config()].
assign_port_landings <- function(landings, pooling, port, cfg) {
  d <- port$details[!is.na(port$details$nb) & port$details$nb > 0, ]
  samples <- unique(d[c("zone", "mois")])
  key <- function(...) paste(..., sep = "|")
  sample_key <- key(samples$zone, samples$mois)
  p <- pooling[pooling$level == "port", ]
  l <- stats::aggregate(landings["kg_muscle"], landings[c("zone", "gisement", "mois", "cod_esp")], sum)

  problems <- character(0)
  exact <- match(key(l$zone, l$gisement, l$mois), key(p$zone, p$gisement, p$mois))
  whole <- match(key(l$zone, "", l$mois), key(p$zone, p$gisement, p$mois))
  i <- ifelse(is.na(exact), whole, exact)
  used <- seq_len(nrow(p)) %in% i
  if (any(!used)) {
    problems <- c(problems, paste0("pooling.csv: no port landing for line(s) ",
                                   paste(p$line[!used], collapse = ", ")))
  }
  no_sample <- p$action == "pool" & !key(p$zone, p$sample_mois) %in% sample_key
  if (any(no_sample)) {
    problems <- c(problems, paste0("pooling.csv: no port sample for the target of line(s) ",
                                   paste(p$line[no_sample], collapse = ", ")))
  }
  sampled_zone <- l$zone %in% samples$zone
  l$status <- ifelse(!is.na(i), ifelse(p$action[i] == "pool", "pooled", "excluded"),
                     ifelse(key(l$zone, l$mois) %in% sample_key, "sampled",
                            ifelse(sampled_zone, "missing", "zone not sampled")))
  l$sample_gisement <- ""
  l$sample_mois <- ifelse(l$status == "sampled", l$mois,
                          ifelse(l$status == "pooled", p$sample_mois[i], NA))
  l$note <- ifelse(is.na(i), "", p$note[i])
  missing <- l$status == "missing"
  if (any(missing)) {
    kg <- tapply(l$kg_muscle[missing], key(l$zone, l$mois)[missing], sum)
    problems <- c(problems, paste0(
      "port landings of a zone with port samples, with no port sample that month and no port line ",
      "in pooling.csv (pool or exclude them): ",
      paste0(sub("|", " ", names(kg), fixed = TRUE), " (", round(kg), " kg)", collapse = ", ")))
  }
  if (length(problems) > 0) {
    stop("Landings and port samples of ", cfg$year, ":\n  ", paste(problems, collapse = "\n  "),
         call. = FALSE)
  }
  l$level <- "port"
  out <- l[order(l$zone, l$mois, l$gisement, l$cod_esp),
           c("level", "zone", "gisement", "mois", "cod_esp", "kg_muscle", "status",
             "sample_gisement", "sample_mois", "note")]
  rownames(out) <- NULL
  unsampled <- out[out$status == "zone not sampled", ]
  if (nrow(unsampled) > 0) {
    kg <- tapply(unsampled$kg_muscle, unsampled$zone, sum)
    warning("Landings of zones without port samples in ", cfg$year, " (not weighted at port): ",
            paste0(names(kg), " (", round(kg), " kg)", collapse = ", "), call. = FALSE)
  }
  out
}
