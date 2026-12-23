# =============================================================================
#  peq - Commercial scallop sampling (at-sea and port), processing of one year
# =============================================================================
#
#  How to run in RStudio
#    1. Open the project: File > Open Project... > peq.Rproj
#    2. Open this file (main.R) and set the year in section 1.
#    3. Click "Source" (top right of this panel) to run everything,
#       or run one section at a time: put the cursor in it and press Ctrl+Enter.
#
#  Results are written to the folder outputs/<year>/.
#  If something is wrong in the data, the script stops with a message that
#  says what and where (file, line); nothing is changed silently.
#
# =============================================================================


# ---- 1. Settings ------------------------------------------------------------

year <- 2025


# ---- 2. Load the peq functions ----------------------------------------------
# Loads the functions from the R/ folder. Nothing to change here.

pkgload::load_all(".", quiet = TRUE)


# ---- 3. Configuration and check of the raw files ----------------------------
# Finds the raw files of the year (years/<year>/sources.yml) and checks they
# have not changed since they were recorded. The data folder is set by
# PEQ_INPUT_ROOT in .Renviron (see .Renviron.example).
# If an input file has changed, the script stops and says which one. If the
# change is expected (e.g. data corrected at the source), record it with
#   accept_source(cfg, "taille", reason = "why it changed")
# and commit years/<year>/sources.yml.

cfg <- load_config(year)
sources <- check_sources(cfg)


# ---- 4. Read the raw files --------------------------------------------------
# raw$taille = at-sea sampling (lengths), raw$poids = port sampling (weights),
# each with $header (one row per sample/tow) and $detail (frequencies).
# To look at a table: View(raw$taille$header)

raw <- read_all_raw(cfg)


# ---- 5. Corrections and exclusions ------------------------------------------
# Applies years/<year>/corrections.csv. The list of corrections applied is
# saved in outputs/<year>/corrections_applied.csv.
# Then leaves out the records selected in years/<year>/exclusions.csv: length
# (or muscle weight) lines, e.g. lines that belong to another tow, or whole
# tows and port samples. What is left out is listed in
# outputs/<year>/exclusions_applied.csv.

corrections <- read_corrections(cfg)
corrected <- correct_all(raw, corrections)
raw <- corrected$raw
write_output(corrected$log, cfg, "corrections_applied.csv")

exclusions <- read_exclusions(cfg)
excluded <- exclude_records(raw, exclusions, cfg)
raw <- excluded$raw
write_output(excluded$log, cfg, "exclusions_applied.csv")


# ---- 6. Prepare the at-sea sampling tows ------------------------------------
# One row per tow: adds the 4-digit year, the date and the positions in decimal
# degrees (lat_deb, lon_deb, lat_fin, lon_fin; longitudes negative = west).

tows <- prep_taille_header(raw$taille$header)


# ---- 7. Zones and gisements -------------------------------------------------
# Applies the rules of params/zone_rules.csv and params/gisement_rules.csv.
# The column zone_rule (gisement_rule) gives the rule that was used for each tow.

tows <- add_rule_column(tows, cfg, "zone")
tows <- add_rule_column(tows, cfg, "gisement")


# ---- 8. Tow distances -------------------------------------------------------
# dist_vit = from speed and duration; dist_pos = between the start and end
# positions. The positions are kept (val_pos = "OK") if dist_pos is within
# 0.75-1.25 x dist_vit (config.yml), otherwise dist_vit is used ("Pos?").

tows <- add_tow_distance(tows, cfg)


# ---- 9. Catch per unit effort (CPUE) ----------------------------------------
# For each tow: muscle weight (kg_musc), effort (hours x dredge width) and CPUE
# (kg of muscle per hour and metre of dredge). The species of a tow is
# completed with params/esp_rules.csv, and params/estimate_use_rules.csv says
# which tables each tow is used in (column estimate_use).
# Then the CPUE with its variance and confidence interval, by zone; zone and
# species; zone, boat and species; zone, boat, month and species; zone,
# gisement and species.
# To look at a table: View(cpue$zone)

tows <- add_tow_cpue(tows, cfg)
cpue <- estimate_cpue(tows, cfg)


# ---- 10. Positions for maps and writing the results -------------------------
# Mean start position of the tows by boat and day, by zone, and by boat and
# month, with the CPUE. Writes cpue_*.csv and carte_*.csv in outputs/<year>/.

maps <- map_positions(tows, cpue)
write_estimates(cpue, maps, cfg)


# ---- 11. Proportion of the two species (SAS step 2) -------------------------
# Length-weight relations (params/length_weight.csv): for each zone and
# species, the survey fit of the year, else of the closest year (at most 2
# years away), else the value of the SAS programs. The fits are chosen once
# per year, by hand, then reviewed and committed:
#   select_length_weight(cfg)
# The survey fit folder is set by PEQ_SURVEY_FITS in .Renviron. The run warns
# if the fits now available would give another choice (e.g. a fit of the
# year exported later), and stops if a fit used is implausible or changed.
# Then, in the zones of params/species_zones.csv (2025: 19A, 20A, 20F), the
# muscle weight of each measured scallop is estimated from its length, and
# the number and muscle weight of each species, and its proportion, by zone
# and month; zone, month and quad; zone, gisement and month. Writes
# especes_*.csv in outputs/<year>/.
# details = all length records of the year; weights = those with a muscle weight.
# To look at a table: View(species$mois)

check_lw_selection(cfg)
details <- prep_taille_detail(raw$taille$detail, tows)
weights <- add_muscle_weight(details, cfg)
species <- estimate_species(weights)
write_tables(species, cfg, "especes")


# ---- 12. Checks and sizes of the at-sea samples (SAS step 3) ----------------
# Zone check: the zone of each tow is compared with the zone of its quad
# (params/zone_journ_rules.csv); differences are listed in controle_zones.csv.
# Sizes: number of scallops measured and their size (mean, median, min, max)
# by species and zone, month, boat, gisement. Mortality: percentage of dead
# scallops and of pre-recruits (under the commercial size of
# params/prerecruit_rules.csv). Not weighted by the landings.
# Writes tailles_*.csv and mortalite_*.csv in outputs/<year>/.
# To look at a table: View(sizes$sizes$zone)

tows <- check_zone_journ(tows, cfg)
write_output(zone_mismatches(tows), cfg, "controle_zones.csv")

details <- add_size_class(details, cfg)
sizes <- estimate_sizes(details)
write_tables(c(sizes$sizes, list(freq = sizes$freq)), cfg, "tailles")
write_tables(sizes$mortality, cfg, "mortalite")


# ---- 13. Monthly landings (for the weighting of SAS step 3) ------------------
# Muscle weight landed by zone, gisement and month of capture, from the ZIFF
# (logbook) data, in years/<year>/landings.csv. Zones and gisements come from
# the peq rules applied to the quad and position of each ZIFF record.
# To create or update that file (once the ZIFF data of the year are corrected,
# or after a ZIFF correction), run by hand, then review and commit the file:
#   import_landings(cfg)
# The ZIFF folder is set by PEQ_ZIFF in .Renviron (see .Renviron.example). When
# it can be reached, the run warns if landings.csv differs from the ZIFF file.
# Then each landing is assigned to the sample it weights (zone and month; and
# zone, gisement and month for the zones of params/gisement_weighting.csv).
# Landings of a month without samples must be pooled with another month (or
# another gisement) or excluded in years/<year>/pooling.csv, otherwise the
# script stops and lists them. Zones without any sample are only listed in a
# warning. Writes debarquements.csv in outputs/<year>/.
# To look at the tables: View(landings), View(assigned)

landings <- read_landings(cfg)
check_landings(cfg, landings)
pooling <- read_pooling(cfg)
assigned <- assign_landings(landings, pooling, details, cfg)
write_output(translate_names(assigned, read_field_names(cfg$root)), cfg, "debarquements.csv")


# ---- 14. Size frequencies weighted by the landings (SAS step 3) ------------
# For each sample (zone and month; zone, gisement and month) the number of
# scallops landed by size class: the measured scallops are raised to the
# landings assigned to the sample (section 13), using their muscle weight from
# the step 3 length-weight relations (params/length_weight.csv). The landings
# are split between the two species as the sample is (by muscle weight), so no
# species ratio is typed; ZIFF landings declared as Iceland scallop (617) go to
# that species. Then the total over the months.
# Writes ponderation_zone.csv, ponderation_gisement.csv and
# ponderation_facteurs.csv (landings, species proportion and raising factor of
# each sample) in outputs/<year>/.
# To look at a table: View(weighted$zone)

check_species_samples(tows)
weighted <- weight_sizes(details, assigned, cfg)
write_tables(weighted, cfg, "ponderation")


# ---- 15. Port sampling: muscle weights (SAS step 4) --------------------------
# The port samples (one species each): zone from params/zone_rules.csv, port
# names from params/code_lists.csv. Tables of the samples (not weighted):
# muscles by port and zone, muscle weight by species, zone, month and sample,
# frequency of each weight class. Then the samples are weighted by the
# landings (port rows of years/<year>/pooling.csv): number of scallops landed,
# mean muscle weight, number of muscles per 454 g and 500 g.
# The landings are split between the species as set in
# params/port_species_rules.csv (at_sea = species share of the at-sea samples;
# port_sample = all to the species sampled at port, as SAS). To compare with
# SAS for one run, use species_split = "port_sample" (every zone).
# Writes poids_*.csv, poids_debarquements.csv and poids_ponderation_*.csv in
# outputs/<year>/.
# To look at a table: View(port_weighted$zone)

port <- prep_port_samples(raw$poids, cfg)
write_tables(describe_port_samples(port), cfg, "poids")
port_assigned <- assign_port_landings(landings, pooling, port, cfg)
write_output(translate_names(port_assigned, read_field_names(cfg$root)), cfg,
             "poids_debarquements.csv")
port_weighted <- weight_port_samples(port, port_assigned, weighted, cfg, species_split = NULL)
write_tables(port_weighted, cfg, "poids_ponderation")


# ---- 16. Record of the run (manifest) ----------------------------------------
# Writes manifest.yml in outputs/<year>/: which raw files were read (with their
# checksums), which version of the code and parameters ran (git commit, and
# any change not committed), the folders and constants used, and the list of
# output files. It says, months later or on another machine, what produced
# these outputs. A file of outputs/<year>/ that this run did not write (e.g.
# from an older run) gives a warning.

write_manifest(cfg, sources)
