#' Length records of the at-sea sampling, with the fields of their tow
#'
#' Joins each detail record (one length class of one sample) to its header
#' (tow), as SAS does with `retain`: species, sample number and date come from
#' the header. The detail records repeat `no_ech`, `date` (jj/mm/aa) and `esp`;
#' a warning lists the records where they differ from the header (SAS ignores
#' them).
#'
#' @param detail Detail records of `taille` (from [read_raw()]).
#' @param tows Tows from step 1 (from [prep_taille_header()], with zone and
#'   gisement).
prep_taille_detail <- function(detail, tows) {
  repeated <- intersect(c("no_ech", "date", "esp"), names(detail))
  check <- merge(detail[c("header_id", "line", repeated)], tows[c("header_id", repeated)],
                 by = "header_id", suffixes = c("", ".header"))
  for (field in repeated) {
    x <- check[[field]]
    h <- check[[paste0(field, ".header")]]
    if (inherits(h, "Date")) x <- as.Date(x, format = "%d/%m/%y")  # detail: jj/mm/aa
    differ <- !is.na(x) & !is.na(h) & as.character(x) != as.character(h)
    if (any(differ)) {
      warning(sum(differ), " length record(s) with ", field, " different from their header ",
              "(header value used): line(s) ",
              paste(utils::head(sort(check$line[differ]), 10), collapse = ", "), call. = FALSE)
    }
  }

  header_fields <- c("header_id", "nbpc", "no_ech", "an", "mois", "jour", "date", "trait",
                     "zone", "quad", "gisement", "esp", "lat_deb", "lon_deb")
  details <- merge(detail[setdiff(names(detail), repeated)],
                   tows[intersect(header_fields, names(tows))], by = "header_id")
  if (nrow(details) != nrow(detail)) {
    stop(nrow(detail) - nrow(details), " length record(s) without a header", call. = FALSE)
  }
  details <- details[order(details$line), ]
  rownames(details) <- NULL
  details
}

#' Read the length-weight relations valid in a year
#'
#' `params/length_weight.csv`: one row per zone and species, muscle weight (g)
#' = exp(slope x log(length in mm) + intercept). The relations come from the
#' research surveys (see `source`).
#'
#' @param year Year.
#' @param root Project root.
read_length_weight <- function(year, root = ".") {
  file <- file.path(root, "params", "length_weight.csv")
  lw <- utils::read.csv(file, colClasses = "character", na.strings = "", encoding = "UTF-8",
                        strip.white = TRUE)
  for (column in c("valid_from", "valid_to")) lw[[column]] <- as.numeric(lw[[column]])
  lw <- valid_in(lw, year)
  if (nrow(lw) == 0) {
    stop("No length-weight relation valid in ", year, " in ", file, call. = FALSE)
  }
  lw$esp <- suppressWarnings(as.integer(lw$esp))
  lw$slope <- suppressWarnings(as.numeric(lw$slope))
  lw$intercept <- suppressWarnings(as.numeric(lw$intercept))
  problems <- character(0)
  bad <- is.na(lw$zone) | is.na(lw$esp) | is.na(lw$slope) | is.na(lw$intercept)
  if (any(bad)) {
    problems <- c(problems, paste0("zone, esp, slope and intercept needed on every row (row(s) ",
                                   paste(which(bad), collapse = ", "), ")"))
  }
  key <- paste(lw$zone, lw$esp)
  if (anyDuplicated(key)) {
    problems <- c(problems, paste0("zone and esp given twice: ",
                                   paste(unique(key[duplicated(key)]), collapse = ", ")))
  }
  if (length(problems) > 0) {
    stop(file, " (", year, "):\n  ", paste(problems, collapse = "\n  "), call. = FALSE)
  }
  lw
}

#' Muscle weight of the measured scallops (SAS step 2)
#'
#' Keeps the length records of the zones that have a length-weight relation in
#' `params/length_weight.csv` (2025: 19A, 20A, 20F, as SAS `if zone in(...)`)
#' and a length, and adds:
#' - `poids_est`: muscle weight of one scallop of that length (g), from the
#'   relation of its zone and species (SAS `poids`);
#' - `pds_tot` = `poids_est` x `nb_vif` (g).
#' Warns about records whose species has no relation in their zone (weight
#' missing, left out of the sums as in SAS).
#'
#' @param details Length records (from [prep_taille_detail()]).
#' @param cfg Configuration from [load_config()].
add_muscle_weight <- function(details, cfg) {
  lw <- read_length_weight(cfg$year, cfg$root)
  details <- details[details$zone %in% lw$zone & !is.na(details$taille), ]
  i <- match(paste(details$zone, details$esp), paste(lw$zone, lw$esp))
  details$poids_est <- exp(log(details$taille) * lw$slope[i] + lw$intercept[i])
  details$pds_tot <- details$poids_est * details$nb_vif
  rownames(details) <- NULL

  if (anyNA(i)) {
    warning(sum(is.na(i)), " length record(s) with no length-weight relation for their zone ",
            "and species (", paste(unique(paste0(details$zone[is.na(i)], " esp ",
                                                 details$esp[is.na(i)])), collapse = ", "),
            "): no weight; line(s) ", paste(utils::head(details$line[is.na(i)], 10), collapse = ", "),
            call. = FALSE)
  }
  counts <- table(details$zone)
  message("muscle weight: ", nrow(details), " length records (",
          paste0(names(counts), ": ", counts, collapse = ", "), ")")
  details
}

#' Groupings of the species tables of SAS step 2
#'
#' Each table gives, for each species, the number of length records (`n_obs`),
#' of live scallops (`nb_vif`) and their muscle weight (`pds_tot`, g), and the
#' share of each species within the group (`prop_nb`, `prop_pds`).
species_tables <- list(
  mois = c("zone", "mois", "esp"),
  quad = c("zone", "mois", "quad", "esp"),
  gisement = c("zone", "gisement", "mois", "esp")
)

#' Species table for one grouping
#'
#' @param details Length records (from [add_muscle_weight()]).
#' @param by Grouping fields; the last one is the species.
species_by <- function(details, by) {
  groups <- group_rows(details, by)
  if (length(groups) == 0) {
    return(cbind(details[0, by, drop = FALSE],
                 data.frame(n_obs = integer(0), nb_vif = numeric(0), pds_tot = numeric(0),
                            prop_nb = numeric(0), prop_pds = numeric(0))))
  }
  out <- do.call(rbind, lapply(groups, function(i) {
    cbind(details[i[1], by, drop = FALSE],
          data.frame(n_obs = length(i), nb_vif = sum_na(details$nb_vif[i]),
                     pds_tot = sum_na(details$pds_tot[i])))
  }))
  # Share of each species within the group without the species
  group <- do.call(paste, c(lapply(out[setdiff(by, "esp")], as.character), sep = "\r"))
  total <- function(x) stats::ave(x, group, FUN = function(v) sum(v, na.rm = TRUE))
  out$prop_nb <- out$nb_vif / total(out$nb_vif)
  out$prop_pds <- out$pds_tot / total(out$pds_tot)
  rownames(out) <- NULL
  out
}

#' Species proportions in the samples (SAS step 2)
#'
#' Proportion in number and in muscle weight of the two species (1 = giant
#' scallop, 2 = Iceland scallop) in the at-sea samples, by zone and month; zone,
#' month and quad; zone, gisement and month. SAS prints the sums only (20A and
#' 20F together); the proportions were worked out by hand.
#'
#' @param details Length records (from [add_muscle_weight()]).
estimate_species <- function(details) {
  out <- lapply(species_tables, function(by) species_by(details, by))
  message("species: ", paste0(names(out), " (", vapply(out, nrow, 0), ")", collapse = ", "))
  out
}
