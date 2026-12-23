# R: the functions

All the logic of peq; `main.R` only calls these functions. Each function has a roxygen comment (`#'`) above it
explaining what it does, its arguments and what stops the run. Constants used by a file's functions (e.g. the
list of tables to compute) are defined at the top of that file.

Load them with `pkgload::load_all(".")` (section 2 of `main.R`); a function's documentation is the comment above
it in its file.

## Files, in the order of a run

| File | What | Main functions |
|---|---|---|
| `config.R` | configuration of a run: `config.yml`, folders, year | `load_config()` |
| `sources.R` | checksums of the raw files (`years/<year>/sources.yml`) | `check_sources()`, `accept_source()`, `source_path()` |
| `read.R` | reading the fixed-width raw files with the layouts valid in the year | `read_all_raw()`, `read_layout()`, `valid_in()` |
| `check_layout.R` | checking a raw file against the layouts (for older years) | `check_layout()` |
| `start_year.R` | starting a new year: `years/<year>/` and a first layout check | `start_year()` |
| `corrections.R` | applying `years/<year>/corrections.csv` | `read_corrections()`, `correct_all()` |
| `exclusions.R` | leaving out the detail lines, tows and port samples of `years/<year>/exclusions.csv` | `read_exclusions()`, `exclude_records()` |
| `prep.R` | tows: 4-digit year, date, positions in decimal degrees | `prep_taille_header()` |
| `rules.R` | the rules engine (`params/*_rules.csv`, first match wins) | `read_rules()`, `apply_rules()`, `add_rule_column()` |
| `distance.R` | tow distances (ellipsoid, replaces SAS `GEO_SAS.SUB`) | `add_tow_distance()` |
| `estimate.R` | step 1: CPUE per tow and by group (ratio estimator, variance), map positions | `add_tow_cpue()`, `estimate_cpue()`, `map_positions()` |
| `length_weight.R` | length-weight relations (`params/length_weight.csv`), choice and check of the survey fits | `read_length_weight()`, `select_length_weight()`, `check_lw_selection()`, `check_length_weight()`, `update_length_weight()` |
| `species.R` | step 2: length records, muscle weight, species proportions | `prep_taille_detail()`, `add_muscle_weight()`, `estimate_species()` |
| `sizefreq.R` | step 3: zone check, sizes, dead and pre-recruit percentages | `check_zone_journ()`, `add_size_class()`, `estimate_sizes()` |
| `landings.R` | step 3: monthly landings from ZIFF (`years/<year>/landings.csv`) | `import_landings()`, `read_landings()`, `check_landings()` |
| `pooling.R` | steps 3–4: which landings weight which sample (`years/<year>/pooling.csv`) | `read_pooling()`, `assign_landings()`, `assign_port_landings()`, `landings_by_sample()` |
| `weighting.R` | step 3: size frequencies weighted by the landings | `weight_sizes()`, `check_species_samples()` |
| `portsample.R` | step 4: port samples (zones, port names) and their tables | `prep_port_samples()`, `describe_port_samples()` |
| `portweight.R` | step 4: muscle weights weighted by the landings, species split | `weight_port_samples()`, `at_sea_species_share()` |
| `field_names.R` | descriptive column names of the outputs (`params/field_names.csv`) | `translate_names()` |
| `export.R` | writing the CSV outputs to `outputs/<year>/` | `write_output()`, `write_tables()` |
| `manifest.R` | record of the run (`outputs/<year>/manifest.yml`) | `write_manifest()`, `git_state()` |
| `legacy.R` | reading the SAS listings (`.htm`), for the parity tests only | `read_sas_listing()`, `read_sas_means()` |

## Functions to run by hand

Not in the normal run; for maintenance, from the RStudio console after sections 1–3 of `main.R` (`cfg` set):

- `accept_source(cfg, name, reason)`: accept a reviewed change of a raw file (`sources.yml`).
- `import_landings(cfg)`: create or update `years/<year>/landings.csv` from ZIFF.
- `select_length_weight(cfg)`: choose the survey length-weight fits of the year (same year, else closest within
  2 years, else SAS value) and write them in `params/length_weight.csv`.
- `update_length_weight(cfg, fit_ids, reason)`: copy refitted survey values into `params/length_weight.csv`.
- `start_year(year)`: start a new year (`years/<year>/`, layout check, list of what is left to do); no `cfg`
  needed, see [`years/README.md`](../years/README.md).
- `check_layout(path, dataset, year, layout_year = )`: check a raw file against the layouts of a year (or of
  `layout_year`, to try another year's layouts).

## Conventions

- Base R for tables (`merge`, `aggregate`); no dplyr. A new package is discussed first.
- The code uses the SAS field names (`quad`, `esp`, `no_ech`…); output files get the descriptive names of
  `params/field_names.csv`.
- No year in the code: what changes over time is in `params/` or `years/<year>/`.
- Bad data or parameters stop the run with what and where (file, line); `warning()` only for what a person
  should look at but that does not make the results wrong.
- Each file has its tests in `tests/testthat/test-<file>.R`.
