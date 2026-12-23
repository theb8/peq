# peq — design notes

Rewrite in R of the legacy SAS processing of the **commercial scallop (pétoncle) sampling**
(`~/projects/Commercial/Echantillonnage`): **at-sea sampling** (`petflq*.dat`, individual shell length, *taille*)
and **port sampling** (`petfpq*.dat`, individual muscle weight, *poids*).
This file is the handoff from the design discussion (2026-09-22/23). Current state: see `NEXT.md`; working
rules: `CLAUDE.md`.

## Principles

- `~/projects/Commercial` is the **read-only legacy archive**: raw data stays there, never copied or modified.
- Everything else lives in `~/projects/peq` under git: code, config, layouts, parameters,
  per-year human-authored data (landings, pooling, corrections) and outputs (outputs are git-ignored).
- **The year is a parameter, never an edit.** Set `year <- 2025` at the top of `main.R`, run it in RStudio (Source,
  or section by section). No year-specific code. `main.R` is written for non-programmers: numbered sections, one
  function call per step, plain comments; logic lives in `R/`.
- Must be able to **rebuild older years**: anything that changed over time carries `valid_from`/`valid_to`
  instead of being copied per year.
- **Source files are fingerprinted** in `years/<year>/sources.yml` (`check_sources()`, `R/sources.R`): sha256 of the
  bytes, size, and for text files `sha256_text` (content without CR bytes). Status per file: ok / ok, line endings
  differ / changed / missing; letter case in names is ignored (Windows ↔ Linux, data migrations). **Inputs come
  only from `Echantillonnage/data/raw`** (decision 2026-12-21; `raw_data_dir`): the year folders hold copies of
  the recent files (identical for 2024–2025), an input elsewhere stops the run. A changed or
  missing **input** stops the run; reference files and legacy outputs only warn. A reviewed change is recorded with
  `accept_source(cfg, name, reason)`, which appends it to the entry's `changes` (date, previous sha256, reason,
  author, data folder) → history in git. The data folder is `PEQ_INPUT_ROOT` (per machine) or `input_root`.
- Every run writes a **manifest** (`R/manifest.R`, `main.R` section 16, built 2026-12-21):
  `outputs/<year>/manifest.yml` with run time, user, machine, R; git commit, branch and uncommitted files (`git`
  program, else read from `.git`: changes unknown); data folders and constants; sha256 of each source read and of
  every file of `layouts/`, `params/`, `years/<year>/` (they define the run even uncommitted); `renv.lock` sha256,
  package and GEOS/GDAL/PROJ versions; every output file with sha256 and `written_by_this_run` (mtime ≥ start =
  `cfg$started`, set by `load_config()`): an older file gives a warning.
- Outputs: plain **CSV** for now.
- Scope for now: **Echantillonnage only**. Ziff (logbooks) is out of scope (its recent raw data lives
  outside `Commercial`, on `S:`/`\\dcqcimlna01a`).

## Layout

```
peq/
├── main.R                    # run in RStudio: set year, Source
├── DESCRIPTION               # internal package: deps + devtools::load_all()
├── renv.lock                 # renv; packages install into peq/renv/library
├── config.yml                # input root (~/projects/Commercial), output dir, global constants
├── layouts/                  # fixed-width record layouts, versioned by valid_from/valid_to
├── params/                   # rules and parameters, versioned by valid_from/valid_to
│   ├── gisement_rules.csv
│   ├── zone_rules.csv
│   ├── zone_journ_rules.csv
│   ├── length_weight.csv     # every length-weight relation (legacy SAS + survey fits), see below
│   ├── lw_zone_rules.csv     # survey zone whose fits a commercial zone takes
│   ├── species_zones.csv     # zones of step 2
│   ├── code_lists.csv
│   └── field_names.csv      # SAS field name → descriptive name, French label, unit
├── years/<year>/             # only what is truly specific to one year
│   ├── sources.yml           # which raw files under Commercial/ + sha256 checksums
│   ├── landings.csv
│   ├── pooling.csv
│   ├── corrections.csv
│   └── exclusions.csv
├── R/
│   ├── config.R  sources.R  start_year.R  read.R  check_layout.R  landings.R  rules.R  corrections.R  exclusions.R
│   ├── prep.R  distance.R  estimate.R  species.R  length_weight.R  sizefreq.R
│   ├── pooling.R  weighting.R  portsample.R  portweight.R  field_names.R  legacy.R
│   ├── export.R  manifest.R
├── tests/                    # testthat: unit tests for engines + parity tests vs legacy outputs
└── outputs/<year>/           # git-ignored; CSVs + manifest.yml + corrections_applied.csv
```

## Decisions

### Language / tooling
- **R** (4.5.2 on this machine; only `foreign` preinstalled).
- **renv** with committed `renv.lock`; library in `peq/renv/library` (sandbox only allows writes inside peq).
- Internal package structure (`R/` functions, `DESCRIPTION`, `testthat`).
- Orchestration: `main.R` for now ({targets} possible later).
- Packages: fixed-width files read in base R (`readLines` + `substring`; no readr), base R for table manipulation (`reshape`, `merge`, `aggregate`; no dplyr/tidyr), `lubridate`, `yaml`, `testthat`, `foreign` (legacy .dbf for parity).
  `sf` + `lwgeom` for geospatial work (tow distances replace `GEO_SAS.SUB`); need GDAL/GEOS/PROJ/udunits system libs
  (`sudo apt install libgdal-dev libgeos-dev libproj-dev libudunits2-dev`).

### Versioning over time
- Every row of `layouts/*` and `params/*` has `valid_from`, `valid_to` (years, inclusive; blank = open).
- A run for year Y uses only rows valid in Y.

### Layouts
- Official spec: `claude_context/Format des fichiers.doc` (IML, 1997, rev. 2003): positions, codes and units of
  both files. Layouts follow the spec, cross-checked with **each year's SAS `input` statements** and the raw bytes
  (spec ranges sometimes include a trailing blank column).
- One file per dataset × record type: `taille_header.csv`, `taille_detail.csv`, `poids_header.csv`, `poids_detail.csv`
  (dataset names = input names in `sources.yml`: `taille` = at-sea `petflq*.dat`, `poids` = port `petfpq*.dat`).
- Columns: `valid_from, valid_to, field, start, end, type, decimals, sas_read, note`
  (`type` = integer/double/character; `sas_read = FALSE` for fields present in the file but never read by SAS,
  kept for checks, e.g. detail `no_ech`/`esp`/date vs header).
- Numeric fields follow the SAS `w.d` informat: implied decimals only when the field has no decimal point
  (`0753` with `.2` → 7.53; `5.2` stays 5.2). A non-numeric value stops the run with its line numbers.
- Reading: base `readLines(encoding = "latin1")` + `substring()` (Latin-1 = 1 byte/char, so SAS columns = character
  positions). Details belong to the preceding header (`header_id`), as with SAS `retain`.
- Files have two record types: `v1 = 1` in column 1 = header (tow/sample), otherwise detail (size classes / weights).

### Field names
- Code uses the **SAS field names** (`quad`, `no_ech`, `esp`…): parity with legacy outputs stays direct.
- `params/field_names.csv` translates each to a **descriptive name** (`fond`, `no_drp`, `code_esp`…, from the
  earlier WIP dictionaries), a French label and a unit; `translate_names()` renames a table for team-facing outputs.
  A test requires every layout field to be in it. Not versioned (a field's meaning does not change over time).

### Glossary (legacy field names)
`pds`/`pd` = poids (weight), `esp` = espèce (1 = pétoncle géant, 2 = pétoncle d'Islande), `typ` = type,
`deb` = débarquement (landing), `ech` = échantillon (sample), `cat` = catégorie, `quad` = fond de pêche (fishing ground),
`nbpc` = boat code, `typ_deb`/`typ_tr`/`typ_cat`: C = coquille (shell), M = muscle; `typ_ech`: P = poids, T = taille.
Units (spec): taille mm, larg_m m, pds_deb/pd_trait kg (0.1), vitesse knots (0.1); duree presumably minutes (not in spec).
Not in the spec, written `non précisé`: `prof`. Port file weights, not in the spec, **kg** from the data (2026-12-18):
`pds_deb` matches the ZIFF trip of the same boat and landing date (135 port samples 2015–2025: median ratio 1.00 to
ZIFF `pds_muscle` when `typ_deb = M`, 1.005 to `pds_vif` when `C`; 2025-06-22 boat 17098: 8600 C = 8600 kg live);
grams are impossible (the muscles measured alone weigh 2–7 kg). `pds_cat` = `pds_deb` in 314 of 347 single-category
samples (2010–2025). `pds_ech` (filled in 64 samples, 2015, 16E, shell landings): 15–19 for 2 kg of muscles measured,
≈ 8.3 × → kg in the shell (no type field).
Every field has a unit in `field_names.csv` (non-measures: `nombre`, `code`, `texte`, …); `outputs/README.md`
carries a copy of the table, kept in step by `test-field_names.R`.

### Checking a layout on a raw file (`check_layout()`)
- `check_layout(path, dataset, year)` reads any raw file with the layouts valid in `year` and lists every problem:
  record type not 1/2, first line not a header, text in columns no field covers, invalid values, codes missing from
  `params/code_lists.csv`, detail `no_ech`/`esp`/`date` differing from the header. Its `summary` (missing values,
  range or top values per field) is for judging plausibility: "0 problems" means every character is covered and
  parses, not that the field meanings are right.
- `layout_year` (default `year`): read the file with another year's layouts, to try them before rows valid in the
  year exist (all rows start in 2025 for now).
- Workflow for an older year: start from the 2025 layouts (+ the earlier WIP YAML dictionaries in
  `claude_context/old_wip_peq/config/` as hypotheses), run `check_layout()`, confirm changes with that year's SAS
  `input` statements, add `valid_from`/`valid_to` rows.
- First results with the 2025 layouts (`Echantillonnage/data/raw/`): 2002 and 1996 → 0 problems, `vitesse` empty
  (speed absent before 2003, even in 1996 whose lines are 168 long); 1985 → 0 problems, `larg_m`/`pds_deb`/`pd_trait`/
  `vitesse` empty; 1990 → 3 free-text lines at the top (file merge note), a letter (E/B) in header col 76 (not in the
  spec), 35 details dated one day off their header, `larg_m`/`pds_deb`/`vitesse` empty.

### Starting a year (`start_year()`, `R/start_year.R`)
- Built 2026-12-21. Run by hand once per year (not a `main.R` section): creates `years/<year>/` (stops if it
  exists) with `sources.yml` (inputs `petflq<yy>.dat` / `petfpq<yy>.dat` found in `data/raw`, case ignored;
  other files of the year such as `_IDM`, `_taille`, `PETFLQQ90` are listed, chosen only with `files =`; no port
  file → `taille` only, no at-sea file → stop) and header-only `corrections.csv`, `exclusions.csv`, `pooling.csv`, `landings.csv`
  (columns from `correction_columns`, `pooling_columns`, `landings_columns`).
- Runs `check_layout()` with the layouts of the closest year that has them (`nearest_layout_year()`), writes
  `outputs/<year>/check_layout_<dataset>_problems.csv` / `_summary.csv` and prints what is left to do, with the
  SAS programs and outputs of `Echantillonnage/<year>/` (legacy outputs are not added to `sources.yml`: the
  parity test registers those it uses).
- Deliberately left to a person: extending `valid_from`/`valid_to` in `layouts/` and `params/` (the decision
  "the 2025 rules hold in 2024"), corrections, pooling, importing the landings.
- Trial (scratch copy, 2026-12-21): 2024 with the 2025 layouts: poids 0 problems; taille 1 problem, 42 details
  dated 16/04/24 under a header dated 26/03/24 (from line 1168). 2001: 0 problems for both; `_IDM` files listed.

### Rules (zone, zone_journ, gisement, …)
- **Structured columns only**, no R expressions in CSVs.
- File `params/<name>_rules.csv`, one rule per row: `valid_from, valid_to, order, <conditions…>, result, result_field, note`.
- Condition columns are named after the field they test: `quad` (one of the space-separated values, e.g. `GX03 GX04`),
  `quad_not` (none of them), `latd_gt`/`_ge`/`_lt`/`_le` (numeric). Blank cell = no condition; `(blank)` matches a
  missing value. All conditions of a row must hold; an SAS `or` becomes two rows with the same result.
- Checked in `order`, **first match wins** (mirrors SAS `if / else if` chains). The result is `result` (fixed) or
  the value of the field named in `result_field`; the fallback is a last row with no condition (e.g.
  `result_field = quad` for "else gisement = quad", `result_field = zone` to keep the zone). A record matching no
  rule stops the run. `apply_rules()` (`R/rules.R`) returns the value and the `order` of the rule that matched.
- Difference with SAS: a missing number never satisfies a numeric condition (in SAS, missing < any number, so
  `longd lt -61.9` is true for a missing position).
- Rule vs correction: a **rule** applies to every record meeting a condition
  (e.g. "drop esp=2 in 19A/20A/20F"); a **correction** fixes specific records.

### Corrections (`years/<year>/corrections.csv`)
- Columns: `nbpc, no_ech, trait, field, old_value, new_value, n_expected, reason, author`.
- Key = `nbpc + no_ech + trait`. **Blank key columns are wildcards**; `n_expected` = number of records the key must match
  (e.g. boat-wide fix `nbpc=137520, no_ech=, trait=, field=vitesse, old_value=, new_value=3`).
- **Fail loudly**, the run stops if:
  1. the key matches a number of records ≠ `n_expected` (0 → typo/record removed; more → key not specific enough);
  2. the current value of `field` ≠ `old_value` (empty `old_value` = expect missing) → raw data changed since the
     correction was written (fixed at source, re-extracted…), a human must review it.
- Applied corrections are logged to `outputs/<year>/corrections_applied.csv`.
- Legacy equivalent: `if nbpc=176089 and larg_m=4.9 then larg_m=4.8;` (silently does nothing if no match).
- Sample date reassignment (e.g. 2000: `if zone="16F" and mois=05 and jour in(29,30,31) then mois=6;`) is a correction on `mois`.

### Exclusions (`years/<year>/exclusions.csv`, `R/exclusions.R`)
- Built 2026-12-22, whole tows added 2026-12-23. Leaves records out (corrections only change headers). Columns:
  `dataset, record, nbpc, no_ech, trait, field, value, n_expected, reason, author`: header key (blank = any, after
  the corrections) and one field value. `record = detail`: detail lines, `field` of the line, the header (tow) stays,
  CPUE unchanged. `record = header`: tows or port samples with all their lines, `field` of the header, `n_expected` =
  number of headers. Same fail-loudly rule: another number of records than `n_expected`, or a record left out
  twice, stops the run.
- Log: `outputs/<year>/exclusions_applied.csv`, one row per line or header left out (`n_detail` lines with it), rewritten at each run. Not in
  `check_layout_*_problems.csv`: that one is written once by `start_year()`, one row per type of problem, and
  describes the raw file, not what a run did.
- Parity tests with SAS: apply only the exclusions that SAS also makes (2024: the `header` rows, not the `detail` row).
- Detail case (2024, sample 38, boat 176708, tow 17, header 26/03/24): 42 of its 99 length lines are dated
  16/04/24. As SAS, peq takes the header date and tow. Estimated muscle weight / (tow weight × `frac_ech`): 1.56 with
  them, 0.86 without (0.91–1.01 for the boat's other giant samples that day) → probably another tow, not identified: left out (decision 2026-12-23).
- Header case (2024, boat 17098, October): 12 at-sea tows and 2 port samples (1 and 6) left out as SAS steps 1, 3, 4
  (`if nbpc=17098 and mois=10 then delete`: no October fishing in ZIFF, VMS, purchase slips; decision 2026-12-23).
  SAS step 2 does not delete them; no effect (16A is not a step 2 zone).

### Landings and pooling (step 3 weighting)
- `years/<year>/landings.csv` (`R/landings.R`): monthly landings, **no pre-summed values**, one row per
  `zone, gisement, mois, cod_esp` with `kg_muscle`, `n_records`, `source`. Written by `import_landings(cfg)` from
  the ZIFF file `<ziff_dir>/<year>_R/ziff_petoncle.csv` (`PEQ_ZIFF` or `ziff_dir`): records of the year,
  `pds_muscle` summed by month of `date_cap`; zone and gisement from the **peq rules** (`zone_rules`,
  `gisement_rules`) applied to the ZIFF quad (`quadril` without its leading digit, `1HD50` → `HD50`) and start
  position, so landings and samples share one definition (decision 2026-12-17; ZIFF's own `secteur_assign` is not
  used). `cod_esp` is the ZIFF code (612 all scallops, 617 Iceland), not `esp`: the species split is separate.
  The file is committed: the ZIFF file is rewritten every year (preliminary → final), so it is not fingerprinted
  in `sources.yml`; instead each run (`check_landings()`) recomputes the landings when the ZIFF file is
  reachable and warns on any difference (rerun `import_landings()` to accept it). Years without ZIFF: rows typed
  by hand with their `source`. ZIFF records without zone (boat 190000, dated 1 January) get zone `****` (zone rules).
- Parity 2025: zone × month totals match the SAS typed values (20A March +180 kg, accepted); gisement sums within
  25 % (records near the Dix-milles / Chaine-Pas line move with the peq rules).
- `years/<year>/pooling.csv` (`R/pooling.R`): which landings are counted with which sample, replacing the sums
  typed in SAS (`data pond2` by zone, `data pondgis` by gisement):
  `level, zone, gisement, mois, action, sample_gisement, sample_mois, note`. `level` = zone (zone × month) or
  gisement (zone × gisement × month, zones of `params/gisement_weighting.csv`, versioned; 2025: 19A, 20A).
  `action` = `pool` (counted with the sample of `sample_mois`, and `sample_gisement` at gisement level, which may
  be another gisement) or `exclude` (not weighted). One row per landing month (no ranges). A row may send a
  sampled month elsewhere (SAS 2025: Dix-milles April → March). Species-independent (same pooling for both
  species, as SAS); the species split comes after.
- `assign_landings()`: samples = zone × gisement × month with live scallops measured. Each landing is `sampled`,
  `pooled`, `excluded` or `zone not sampled`. **Only zones with samples are checked** (decision 2026-12-17): a
  landing of a sampled zone that is neither sampled nor in `pooling.csv` stops the run; a pooling row naming a
  landing or a target sample that does not exist stops it too; zones without samples are listed in a warning
  (SAS dropped them silently). `landings_by_sample()` gives SAS `deb_mois` before the species split. Output
  `debarquements.csv`.
- 2025 `pooling.csv` reproduces SAS: 20A May, July → June; Chaine-Pas April → March, July → June; Dix-milles
  April → March, May–July → April; Ouest April → Est April (no Ouest sample); Ouest March, June, July excluded
  (not weighted in SAS). Parity: `deb_mois` by zone and by gisement match (same tolerances as the landings).
- Level `port` (step 4, `assign_port_landings()`): the port samples (zone × month), separate from the at-sea
  samples because they are taken in other months. Same checks (sampled zones checked, others warned). A port
  `exclude` row may name a gisement to leave out part of a zone (zone 15: Blanc-Sablon quads only); a port `pool`
  row has no gisement and no `sample_gisement`. 2025: 20A April–July → March; 15 July → August; 15 GE77 (June,
  July, September) and GL53 (June, July) excluded. Output `poids_debarquements.csv`.
- Legacy equivalent: summed values typed into SAS, e.g. 2000 `17A2` esp 2:
  `when (06) deb_mois = 770.84+998.31+1233.61;` (probably May+June+July; source months were never recorded,
  must be matched against that year's Ziff monthly summary).
- Zone merges (e.g. commented-out `16A/16B/16C → "HCN"`) go in `zone_rules`.

### Constants (`config.yml`, versioned if they ever changed)
- Shell→muscle factor `8.3` (`kg_tot = pd_trait*8.3` when `typ_tr="M"`; `kg_musc = kg_tot/8.3`).
- Distance tolerance: positional distance kept if within `[0.75, 1.25] × dist_vit`, else `dist_vit = vitesse*1852/60*duree`.
- CI multiplier `1.96`.

### Parity with legacy
- Each rebuilt year gets a test comparing peq outputs with the legacy `.out`/`.dbf`, within a stated tolerance.
- **Known legacy bugs are fixed, not reproduced**; each accepted difference is listed in that year's test.
- Parity tests use the SAS length-weight relations (`cfg$use_survey_fits = FALSE`): the survey fits are a
  parameter change, not a code difference; their effect is measured separately.
- `tests/testthat/test-parity-2025.R`: step 1 tows (positions, zone, gisement) match `Peq2025s__u_SE.trait.dbf` on all
  32 rows (positions within 1e-5°, the .dbf rounding).
- Tows sampled twice (one sample per species: same nbpc/date/trait, esp 1 and 2): SAS step 1 drops the esp = 2 copy
  in 19A/20A/20F (`if zone in("19A","20A","20F") and esp=2 then delete;`, the tow weight being the whole tow's):
  2025 has 3 such pairs (35 headers → 32 tows). Implemented as `params/estimate_use_rules.csv` (see CPUE estimates).

### CPUE estimates (`R/estimate.R`, SAS step 1 after the distances)
- Per tow (`add_tow_cpue()`): `kg_tot` = `pd_trait` (typ_tr C) or `pd_trait` × 8.3 (M); `kg_musc` = `kg_tot` / 8.3;
  `duree_h` = `duree` / 60 (SAS overwrites `duree`; peq keeps both); `effort` = `duree_h` × `larg_m`;
  `pue` = `kg_musc` / `effort`.
- Which tows enter which table: rule set `params/estimate_use_rules.csv` → `estimate_use` = `all` / `species`
  (tables by species only) / `none`. 2025: esp 2 in 19A/20A/20F → `none` (SAS deletes them in `trois`/`travail`);
  esp 2 in 20C/20O → `species` (SAS `final2` deletes esp 2 in 19A/20A/20C/20O/20F for the zone table only).
  Tows are never deleted, so the 35 → 32 drop is visible in `cpue_tows.csv`.
- Missing species: `params/esp_rules.csv` (esp missing in 16A1/16A2/16Ao/16Ae/16C/16E/16F/17A1/18A/15 → 2).
  `add_rule_column()` keeps a numeric column numeric.
- Group CPUE (`cpue_stats()`, H. Bourdages 2002): `pue` = mean(kg_musc) / mean(effort), variance of a ratio
  (Mood, Graybill & Boes p. 181) with sample var/cov (n − 1), `sepue` = √(varpue / n_pue), CI = ± 1.96 sepue
  (`ci_multiplier`); plus the older `pue1`, `biomasse` (g/m², the only use of the distance), `capt_h`. Missing
  values are ignored per variable as in `proc means`/`proc corr`; one tow → no variance (SAS `.`).
- Tables (`cpue_tables`): zone; zone × esp; zone × nbpc × esp; zone × nbpc × mois × esp; zone × gisement × esp.
- Maps (`map_positions()`, SAS `.out` for AXUM): mean start position by boat/zone/day (`carte_jour`), by zone with
  the zone CPUE (`carte_zone`), by boat/zone/month with the CPUE by species (`carte_mois`); longitude kept negative
  (SAS writes it positive in zon/mois).
- **Not ported**: SAS `type = "S"` (simulation; zones 20A/20B/20C/20F/16E/16F/19A): set but unused, every
  `by zone type` is commented out. The "doublon" print (same tow weight on two records) is a listing check only;
  the duplicates it shows are the `estimate_use = none` tows. `zonfinal` (step 1 end) is computed but never output.
- Parity 2025 (`test-parity-2025.R`): all five listing tables within 1e-3 relative (SAS prints ~5 digits; t_dist
  differs by < 2 m on 90 km), tow `pue`/`kg_tot` vs the .dbf within its rounding, the three map `.out` files exact.
  Boat 137520's speed changes no retained distance, so no CPUE difference.
- Outputs: `outputs/<year>/cpue_<table>.csv`, `cpue_tows.csv`, `carte_<map>.csv`, with descriptive column names
  (`translate_names()`).

### Species proportions (`R/species.R`, SAS step 2 `2-Pei2025___.sas`)
- Purpose: proportion (number, muscle weight) of giant (esp 1) and Iceland (esp 2) scallop in the at-sea samples of
  the Îles-de-la-Madeleine and Gaspésie, by month. SAS prints only the sums (listing); the proportions were worked out
  by hand and are not read by step 3 ("voir Pei" comment). peq adds `prop_nb` / `prop_pds`.
- Length records (`prep_taille_detail()`): detail records joined to their tow (step 1 `tows`: zone after zone rules,
  gisement). `esp`, `no_ech`, `date` come from the header as in SAS; a warning lists details that disagree (none in
  2025).
- Muscle weight (`add_muscle_weight()`): step 2 relations of `params/length_weight.csv` (see Length-weight relations in peq):
  `poids_est` = exp(slope × log(taille) + intercept) g (SAS `poids`, renamed: `poids` is the port weight class),
  `pds_tot` = `poids_est` × `nb_vif`. Zones kept = `params/species_zones.csv` (2025: 19A, 20A, 20F, = SAS `if zone in(...)`; before 2026-12-21: the
  zones with a step 2 relation, which no longer works once one survey relation serves both steps).
  2025 relations: 20A/20F giant 2022, Iceland 2019; 19A 2006 (commented 18B/16A1 relations not ported).
- Tables (`species_tables`): zone × mois × esp; zone × mois × quad × esp; zone × gisement × mois × esp, with `n_obs`
  (SAS N Obs), sums of `nb_vif`, `pds_tot`. Outputs `especes_<table>.csv`.
- Differences with SAS: tables by zone (SAS pools 20A + 20F in its "Zone 20A" tables; 2025 has no 20F); gisement from
  the step 1 rules (`gisement_rules.csv`): same rules except the fallback (step 1: the quad; step 2: "Autres") and
  GL37 (16E, not a step 2 zone); missing species kept as a group (SAS `class` drops them). The first two are
  undecided, see **Open questions**.
- Parity 2025: the three listing tables (`read_sas_means()`) — n_obs and nb_vif exact, pds_tot within 1e-7.
- `read_listing_html()`: listings are read as bytes and converted once (marking lines latin1 then converting again
  encoded accented letters twice; titles with accents could not be found).

## Legacy map (2025 programs, `Commercial/Echantillonnage/2025/`)

| Step | SAS | Input | What it does | peq module |
|---|---|---|---|---|
| 1 | `1-Peq2025_u_se.sas` (1198 l.) | `petflq25.dat` (headers) | corrections, zone recoding, gisement chain, distance (`geo_sas.sub`), CPUE + ratio variance by zone / zone×esp / zone×nbpc×esp / ×mois / zone×gisement×esp; map exports | prep, rules, corrections, distance, estimate |
| 2 | `2-Pei2025___.sas` (398 l.) | `petflq25.dat` (detail) | species proportions (Géant=1 / Islande=2) via length-weight regressions per zone | species, params/length_weight |
| 3 | `3-Peq2025__t.sas` (1709 l.) | `petflq25.dat` | header checks, corrections, `z_journ` by quad, size frequencies weighted by monthly landings | sizefreq, landings, pooling |
| 4 | `4-Peq2025__p.SAS` (806 l.) | `petfpq25.dat` | muscle weight frequencies, quad fixes per boat, port/zone tables | portsample, portweight |

Tow distance (`R/distance.R`, `add_tow_distance()`): `dist_vit` = vitesse × 1852 / 60 × duree; `dist_pos` = ellipsoidal
(WGS84) distance between start and end positions with `sf` + `lwgeom` (s2 off for the call), rounded to 0.01 m;
`distance` = `dist_pos` if within [0.75, 1.25] × `dist_vit` (inclusive), else `dist_vit`; `val_pos` OK / Pos?.
Spherical s2 distances were up to 0.29 % short of SAS while a 2025 tow sits 0.15 % from a bound → ellipsoid needed;
WGS84 vs SAS (Clarke 1866) = 0.15 m max on 2025. Distance is used only for BIOMASSE (g/m²) in the printed tables;
PUE = kg_musc / (duree_h × larg_m) does not use it. Difference with SAS: if only one of the two distances exists it is
used (SAS: missing). Parity vs the step 1 listing (`read_sas_listing()`, `R/legacy.R`): all 32 tows, val_pos identical.

Shared lookup: `Commercial/Echantillonnage/GEO_SAS.SUB`: one routine, `HRADILEK`, geodesic distance (km) and azimuths between
two points on the Clarke 1866 ellipsoid (a = 6378.2064, b = 6356.5838 km). Step 1 uses it only for the tow distance
(start → end position). **Not ported**: replaced by `sf::st_distance()` in `distance.R`. Expect small differences vs legacy
(ellipsoid/method), mainly relevant for tows near the 0.75/1.25 tolerance bounds → handle in the parity test.

### 2025 `petflq25.dat` header layout (from step 1 `input`; `lrecl=170` in step 1, `168` in steps 2–3)
```
v1 1 (=1 header)  nbpc 2-7  jour 8-9  mois 11-12  an 14-15  zone $17-19  quad $20-23  frac_ech 25-27
nb_trait 33-35  la_deg_m 41-42  la_min_m 43-46 .2  lo_deg_m 48-49  lo_min_m 50-53 .2
la_deg_r 55-56  la_min_r 57-60 .2  lo_deg_r 62-63  lo_min_r 64-67 .2  duree 69-70  comment $77-136
esp 137  no_ech $138-140  larg_m 141-144  pds_deb 145-151  typ_deb $152  trait 153-155
pd_trait 156-160  typ_tr $161  prof 162-164  vitesse 166-168 .1
```
Detail records (step 2/3): `taille 13-15  nb_vif 17-19  nb_mort 20-22`. `petfpq25.dat` detail: `poids 13-15` (`lrecl=105`).
Note: `.2`/`.1` = implied decimals in SAS. Step 1 reads `pds_deb 145-150`/`typ_deb $151` (wrong, but unused there);
step 3 reads them correctly (`145-151 .1`/`$152`). Full layouts, incl. `petfpq25.dat`, are in `layouts/*.csv`.
Records 2025: `petflq25.dat` 35 headers + 1318 details; `petfpq25.dat` 11 headers + 266 details.
`petflq` header cols 29–31 = district de débarquement (spec), read as text: 2025 values `4 4` and `428`; the port file
gives district 4 / 28 for the same boats → col 29 may be a separate code (to check). `petfpq` header 42–44 = nb total
de traits, 58–62 = poids échantillonné (blank in 2025); both not read by SAS.

### Older layouts (to check when adding years before 2025)
Two older documents in `claude_context/` describe the files before the current spec. They are hypotheses to check
against each year's SAS `input` statements and raw bytes (`check_layout()`), like the earlier WIP YAML layouts.
- `DOC_PET.docx` (D. Bernier for S. Hurtubise, December 1997): standardisation of the 1985–1996 files into the
  2-record format (`PETFLQxx.DAT` at sea, `PETFPQxx.DAT` / `PETFRPQxx.DAT` port). Its 1997 at-sea layout: no
  `vitesse`; `pds_deb` 145-150, `typ_deb` 151, `trait` 153-154, `pd_trait` 155-159, `typ_tr` 160, `prof` 161-163;
  detail `taille` 13-15 (1 mm). Its port layout matches the current one, but labels the detail weight
  (13-15) "Taille (1 mm)": a copy error, SAS reads it as `poids` (g).
- `Documentation_historique.DOC` (S. Hurtubise, about 1997, years 1985–1989): earlier version of the same work.
  At-sea header as `DOC_PET.docx` except `trait` 153-155, `pd_trait` 156-160, `typ_tr` 161, `prof` 162-164; detail
  **`taille` 13-16 in 0.1 mm** (its note: `taille=25.0` rewritten `250`; `DOC_PET.docx` says `25`). Which one the
  1985–1989 files follow is to be checked on the bytes.
- The 145-150 / 151 `pds_deb` / `typ_deb` of both documents is the reading of SAS step 1 (see Known legacy bugs):
  probably the old layout carried forward, not a typo. The current spec moved them to 145-151 / 152.
- Units: none of the three documents gives a unit for the port `pds_deb`, `pds_cat`, `pds_ech` (kg, deduced from
  the data: see Glossary), nor for `prof` (`non précisé`) or `duree` (minutes, presumed).
- Data fixes already made in 1997 (raw files are the fixed ones; do not repeat them in `corrections.csv`): boat names
  replaced by NBPC (names kept in `comment` when not traced); Loran-C positions converted to degree-minutes; species
  612/613 → 1/2; zone names OPANO, CENTRE, OUEST recoded to the scallop management zones (1990–1991; "centre" can
  spill over `zone` and `quad`); 1991 species 6 → 2 and lengths 0 → 60, 7 → 107, 702 → 102. Known gaps: 1986 samples
  105, 161, 199, 301, 302, 305, 341 without lengths; 1989 samples 818, 822, 830 without lengths; 1991 samples 13 and
  15 dated 09/05/85 (left as is); 1990–1991 port length samples in `PETFLQQ90/91.DAT` (at-sea vs port comparison).

## Known legacy bugs / oddities found so far
- `1-Peq2025_u_se.sas` `if nbpc=137520 then vitesse=3;` overwrites all 6 tows of that boat (five recorded at 2.3 kn) to
  fill the one missing speed (tow 29). peq fills only tow 29, with 2.3 → accepted parity difference (distance, CPUE).
- `1-Peq2025_u_se.sas` reads `pds_deb`/`typ_deb` one column off (145-150/151 instead of 145-151/152); unused in step 1.
- `1-Peq2025_u_se.sas` line ~920 hard-codes `an=2022` → 2025 `Peq2025s__u_SE.trait.dbf` labels rows as 2022.
- Program headers still say `Peq2022…` (copied forward each year).
- Ziff (out of scope, for reference): 2024/2025 `1-P_Zif`, `2-P_Valid`, `4-P_Summ` point at 2022 inputs; path typos
  `ziff\20242\`, `ziff\20252\`. Actual 2024/2025 output .dbf contain the right years → saved .sas ≠ what was run.
- `3-Peq2025__t.sas` part A computes `latd`/`longd` after `return` (never set) → gisements printed wrong (print only);
  `"Gk47"` in the z_journ list never matches.
- Legacy files are Latin-1 with CRLF.
- `3-Peq2025__t.sas` l. 1330 / 1609: the Iceland relation of 20A/20F (3.21191 / −9.90759, "2021 Recherche Islande
  Globale") gives 124 g for a 98 mm Iceland scallop, eight times a 100 mm giant (16 g) and six times the step 2
  Iceland relation (21 g). Probably a wrong intercept. SAS step 3 used it for the Iceland numbers landed in 20A.
  peq (2026-12-17): both rows archived in `params/length_weight.csv`, step 3 uses the step 2 relation
  (2.95065 / −10.45929) for 20A and 20F until a survey fit replaces it. To check in the survey biometry when the
  fits exist; also check which relation SAS used in earlier years when they are rebuilt.

### Sizes of the at-sea samples (`R/sizefreq.R`, SAS step 3 `3-Peq2025__t.sas`, unweighted part)
- Zone check (part A, `check_zone_journ()`): `params/zone_journ_rules.csv` gives the zone expected from the quad
  (SAS `z_journ`); 20A/20B/20C, 19A, 15, 17A are not checked (z_journ = zone), 16A1 only on GX04. Tows whose zone
  differs are a warning and `controle_zones.csv` (SAS prints them). 2025: none. SAS writes `"Gk47"`, which never
  matches GK47; peq writes GK47.
- Length records: the step 2 `details` (all zones), with step 1 zone and gisement. `add_size_class()`:
  `params/prerecruit_rules.csv` → `taille_comm` (giant 100 mm in 18B/18B1/19A and 20A/20B/20C/20O/20F, Iceland 70 mm,
  "none" elsewhere) and `classe` pre / comm (SAS `gross`).
- Tables (`estimate_sizes()`), not weighted: `sizes` by `size_tables` (esp × zone, × mois, × nbpc × mois,
  esp × gisement, × mois): `n_obs`, `nb_tot` (live, SAS sumwgt), weighted mean, median (SAS weighted definition,
  `weighted_median()`), min, max of `taille`; `mortality` by `mortality_tables` (esp × zone, × nbpc × mois,
  esp × gisement, per tow): `mort_p`, `pour_pre` with their counts; `freq`: live scallops by esp × zone × mois × taille
  (input of the weighting). Outputs `tailles_*.csv`, `mortalite_*.csv`.
- Differences with SAS: min/max are of the live scallops (SAS includes records with dead scallops only, weight 0:
  2025 June 20A giant, 87 vs 88 mm); dead scallops per tow (SAS per tow and size class); groups with no commercial
  size are kept with `pour_pre` missing (SAS leaves them out of the pre-recruit tables).
- Not ported: the header prints and `proc freq` descriptions of part A (data listing only); the 18A Excel import
  (commented out). Part A's gisement is computed before the positions exist (`latd`/`longd` set after `return`, so
  missing): every HD50 header prints as Chaine-Pas, HC49/HD49 as Ouest. Print only; part B (`combine`) is correct.
- Parity 2025: the four size tables (n_obs, sumwgt, mean, median within the 2 printed decimals; SAS min/max = all
  records, peq = live), boat × month counts, the three dead/pre-recruit tables and the per-tow tables.
- Weighting by the landings: see the next section.

### Step 3 weighting by landings in peq (`R/weighting.R`, `weight_sizes()`)
- Per sample (zone × month; zone × gisement × month for `params/gisement_weighting.csv`) and the landings assigned
  to it (`assign_landings()`, `landings_by_sample()`): `pds_clas` = `nb_vif` × w(taille) / 1000 (step 3 relation);
  `facteur` = `deb_612` / `pds_ech_musc_tot` (+ `deb_617` / `pds_ech_musc` for esp 2); `n_taille` = `nb_vif` ×
  `facteur`; `n_annee` = Σ months. Same result as SAS (`deb_mois(esp) × count / pds_tot(esp)`) when
  `deb_mois(esp)` = landings × the sample's species share by muscle weight: **the species split is implicit, no
  typed ratio** (decision 2026-12-17). ZIFF 617 (declared Iceland) goes to esp 2 only; 617 landings with no
  Iceland scallop in the sample stop the run.
- Checks: a species × zone without a step 3 relation stops the run (only samples that receive landings);
  `check_species_samples()`: a tow sampled once per species must have the same `frac_ech` in both samples (their
  counts are added); 2025: 3 such tows in 20A, all 50.
- Outputs `ponderation_zone.csv` (SAS `Peq2025__t.out`, without its zero rows), `ponderation_gisement.csv`
  (`Freq_gis_2025(t).xlsx`), `ponderation_facteurs.csv` (per sample and species: landings, share, factor).
- Parity 2025 (`Peq2025__t.out`): 16A1 Iceland +0.01 %, 20A giant +0.6 % (ZIFF March +180 kg, species split), same
  size classes, shares by size within 1e-3. 20A Iceland (5 scallops measured) 1 377 vs SAS 2 312: split
  (SAS 0.0016 / 0.0211 typed; peq 0.0002 / 0.0020 from the samples). Gisement table not compared (xlsx).
- **20A Iceland step 3 relation replaced** (decision 2026-12-17): SAS 3.21191 / −9.90759 gives 124 g for a 98 mm
  Iceland scallop, eight times a 100 mm giant (16 g); with the implicit split it set the Iceland share of the
  landings (2025 June: 1.1 %). Archived in `params/length_weight.csv`; step 3 now uses the step 2 relation
  (2.95065 / −10.45929, 21 g at 98 mm; June share 0.2 %). 20F switched the same way (same SAS relation; no 20F
  sample in 2025). **Temporary**: to replace by a survey fit (see Open questions).

### Step 3 weighting by landings: notes from reading `3-Peq2025__t.sas`
- Frequencies `frq`: live scallops by esp × zone × mois × taille (`proc freq ... weight nb_vif`; 20A/20F also by quad,
  which changes nothing since the computation is linear). Zones 15 and 18C are left out (no weighting).
- Per size class: `pds_clas` (kg) = count × w(taille) / 1000, w = muscle weight (g) from the step 3 length-weight
  relation of the zone and species; `pds_tot` = Σ pds_clas by esp × zone × mois;
  `n_taille` = deb_mois × (pds_clas / pds_tot) / (pds_clas / count) = **deb_mois × count / pds_tot**;
  `n_annee` = Σ n_taille over the months, by esp × zone × taille (number of scallops landed per size class).
  Months without `deb_mois` give nothing.
- Step 3 length-weight relations (slope / intercept, natural log, g): 16A2/16B/16C esp 2: 2.58 / −8.99;
  16A1/RSag/17A1 esp 2: 3.27 / −12.285 (research 2002); 16D/16E esp 2: 3.09897 / −11.23173 (research 2010,
  exterior); 16F esp 2: 2.96989 / −10.55349 (research 2008, sector C); 18A esp 2: 2.78316 / −10.29289 (commercial
  sampling 2016); 19A and 18B1 esp 1: 3.01341 / −11.26404, 19A esp 2: 2.88547 / −10.44993 (research 2006);
  20A/20F esp 1: 3.14212 / −11.68637 ("2022 global"), esp 2: 3.21191 / −9.90759 ("2021 global"; intercept suspect:
  ~64 g at 80 mm, more than a 100 mm giant). Step 2 uses other values for 20A (see Species proportions).
- 2025 landings typed in SAS (kg muscle, `deb_mois` by sampled month):
  - 16A1 (no species condition, so any species): June 1036 ("à valider"), July 578.313.
  - 20A esp 1: March 36495 × 0.9984; April 18737 × 1; June (271 + 3297 + 6416) × 0.9788 ("mai-juin-juillet").
    esp 2: × 0.0016, × 0, × 0.0211 (0.9788 + 0.0211 = 0.9999).
  - The ratios do not come from step 2 (step 2 March: 0.9998 giant by weight); the comment points to `Pei2025.lst`
    and `Deb_annee_zone_mois.xlsx` (not in the archive).
- Output `Peq2025__t.out` (also `Peq2025_t(pond).xlsx`): `esp zone taille n_annee`, fixed columns (esp 1, zone 4–7,
  taille 10–14, n_annee 18–26), zeros filled for esp 2 in 16A1/19A/20A (1–140 mm) and esp 1 in 18B1/19A/20A
  (5–180 mm). 2025 totals: 20A esp 1 = 2 966 382, 16A1 esp 2 = 186 475, 20A esp 2 = 2 312.
- By gisement (zones 19A/20A; Dix-milles, Chaine-Pas, Ouest, Est; same formula, 20A relations): Chaine-Pas esp 1
  March (4562 + 2643) × 0.9965 ("mars-avril"), June (2762 + 2183) × 0.9788 ("juin juillet"), esp 2 × 0.0035,
  × 0.02116; Dix-milles esp 1 March (31144 + 11065) × 1, April (270 + 200 + 3494) × 1 (comment "juin et juillet",
  three numbers: month attribution unclear); Est esp 1 April 5028. Cross-check: Chaine-Pas + Dix-milles + Est =
  35 706 in March (zone 36 495) and 18 736 in April (zone 18 737). Output only `Freq_gis_2025(t).xlsx`
  (esp 2 1–150 mm, esp 1 5–180 mm); reading it needs an xlsx reader (no package yet: discuss).
- **Landings from ZIFF** (`ZIFF/Data/<year>_R/ziff_petoncle.csv`, corrected cumulative file written by the ZIFF
  scripts; `;`-separated, Latin-1): the SAS typed values are `pds_muscle` summed by `zone_ges` × month of
  **`date_cap`** (capture; `date_deb` does not match). Species code is 612 (all scallops) on every 2025 record, so
  the species split cannot come from ZIFF. Gisement = `secteur_assign`, from the start position in the polygons of
  `Fonds_peche_petoncle_2012.shp` (names Chaine-de-la-Passe / Dix-Milles / Fond de l'Ouest). peq's gisement rules
  applied to the ZIFF 2025 20A records agree on 291 of 296 (4 near the Dix-milles / Chaine-Pas line; 1 HC51 record
  whose position is in the Fond de l'Ouest: quad typo).
- **2025 SAS gisement substitution**: the 5028 kg that SAS types as "Est" April landings are the **Ouest** April
  landings (ZIFF and peq rules agree: HC48, ~−62.1°). There was no Ouest sample ("pas éch ouest en 2025"); the only
  April "Est" sample is one tow in HD52. So the Ouest landings were weighted by the size structure of an Est tow,
  under the Est label. In peq such a choice must be explicit: pooling maps a landing (zone or gisement, month) to the
  sample (gisement, month) that represents it, with a note.

### Step 4, port sampling (`R/portsample.R`, `R/portweight.R`, SAS `4-Peq2025__p.SAS`)
**Built (2026-12-17)** as below; `main.R` section 15. Functions: `prep_port_samples()` (typ_ech, year, zone
rules, port names, quad warning), `describe_port_samples()` (part B tables), `assign_port_landings()`
(`pooling.R`, `level = port`), `weight_port_samples()` (species split, number landed, factors, `n_annee` by
weight class). 2025 port pooling: 20A April–July → March; zone 15 July → August, non-Blanc-Sablon gisements
(GE77, GL53) excluded; zone 15 September is GE77 only (excluded). 2025 results: 20A giant 65 367 kg (at_sea:
28 kg of Iceland, not sampled at port, warned and left out), 3 306 606 landed, 19.77 g, 22.97 / lb; 18B1
485 kg, 16 147 landed, 30.04 g.
Parity (`test-parity-2025.R`): part B tables, per-sample mean weight and number per 500 g, and
`Freq_poids_2025.out` match exactly (2-decimal print); mean weight and numbers per 454 / 500 g match for 20A and
18B1 (one sample month). Not compared, by design: numbers landed (SAS formula bug, typed landings), 15 and 16A1
mean weights over the year (two sample months, each weighted by its landings, and the SAS typed landings differ from ZIFF).

- Input `petfpq25.dat`: 11 samples, 266 details, 1819 muscles (4–54 g); one species per sample. SAS keeps
  `typ_ech = "P"`, recodes 16A → 16A1, 17A → 17A2, 18B → 18B1, fixes quads by boat (2025: only 176640 → GD77
  matters, already in `corrections.csv`; the 20A quad fixes are already in the file).
- Part A: header listing. Part B (not weighted): muscle counts port × zone and zone × month by species; `poids`
  mean/min/max/n/sum by esp, esp × zone, esp × zone × mois, esp × zone × quad × no_ech; mean weight and number per
  500 g by sample; frequency of each weight class by zone (`Freq_poids_2025.out`, `Data_Freq_zon(p).xls`).
  Part C: weighting by typed monthly landings (`data deb`): numbers landed by zone × esp × mois and × poids
  (`Data_N_m_pds(p).xls`), mean weight, number per 454 g / 500 g.
- **SAS formula bugs** (to fix, not reproduce): the "2004" routine `deb_mois × (percent/100) / (poids/1000)` sums
  share / class weight, which overstates the number landed (2025 20A: 3 670 482 reproduced exactly; landings /
  mean weight = 3 298 943, −10 %). The older routine sums the class values unweighted and mixes kg and g: its
  `count` and `muscle_t` are meaningless; its `poid_moy`, `nb_454g`, `nb_500g` are right. peq: number landed =
  landings / mean muscle weight, spread over the weight classes by their counts.
- **Step 4 typed landings disagree with step 3 and ZIFF**: 16A1 June 115 / July–Sept 1109 (step 3 and ZIFF:
  1036 / 578); zone 15 values look copied from an earlier year (comment: PCalc_2006); 18B1 Sept 25 (ZIFF 485).
  peq: both steps read `years/<year>/landings.csv`. Zone 15 weights only the Blanc-Sablon quads (GE74, GD76,
  GD77): `exclude` rows for the other quads. Port samples are taken in other months than the at-sea samples:
  their own pooling level (e.g. `level = port`).
- **Species split (decision 2026-12-17)**: rule file `params/port_species_rules.csv` (first match wins, versioned),
  result per zone `at_sea` (split the zone's landings by the at-sea species share by muscle weight over the year,
  from step 3 `deb_esp` / `deb_mois`) or `port_sample` (all landings to the species sampled at port, as SAS).
  2025: 15 and 18B1 `port_sample` (no at-sea sample), default `at_sea`. One-run override for comparisons:
  argument `species_split` (`NULL` = rule file; `"port_sample"` or `"at_sea"` = every zone); the method used is
  written in the outputs. Stops: `at_sea` in a zone without at-sea samples; `port_sample` with both species
  sampled at port in the same zone × month (landings would count twice; SAS typed × 0 by hand).
  `port_sample` reproduces only the SAS split: landed numbers still differ (ZIFF landings, fixed formula); mean
  weight, numbers per 454 / 500 g and shares by weight class should match.
- **Zones (decision 2026-12-17)**: port samples use the step 1 rules (`zone_rules.csv`), like the landings and
  steps 2–3, so samples and landings share one zone definition. SAS step 4 differs (16A → 16A1 and 17A → 17A2
  always); no 2025 effect (16A on GX04, 18B on GR32/GQ31). A port sample without quad in a zone where the quad
  decides the zone (zones with a `quad` condition in `zone_rules.csv`, e.g. 16A, 17A) gives a **warning**
  (with the zone rules it falls in the "otherwise" zone, e.g. 16A2, where SAS gave 16A1): fix it with a
  correction giving the quad.
- **Part A listing (decision 2026-12-17)**: no separate listing. The per-sample table (`poids_echantillon.csv`:
  mean muscle weight, number per 500 g) also carries the header fields (boat, date, port code and name,
  district, zone and quad after the rules, esp, landed weight, categories, `typ_ech`). Samples with `typ_ech`
  other than `P` are left out with a message (count). A port code missing from `params/code_lists.csv` (34 ports
  from the SAS format) stops the run; a blank port stays blank (SAS `port = 0`; 2025: boat 102684).

### Length-weight relations: where they come from (survey programs, `claude_context/survey_*`)
- Legacy survey SAS (`survey_legacy/Pri23___.sas` Îles, `Irm23_16E.sas` Minganie): `proc reg outest=estimes`
  by species × zone and `outest=estimes2` by species (global 20A). Both are temporary WORK datasets used only to
  fill missing muscle weights in the survey; the coefficients appear only in the printed listing. The commercial
  programs' values were copied by hand.
- New survey R (`survey_new/`, A. Théberge): `build_biometry_from_survey_data.R` builds all biometry (1998+) into
  `S:/Petoncle/Recherche/Mission/BaseDonnées/Biometrie_Petoncle_releve.Rdata` (`bio_pet`: annee, zone, s_zone
  Centre/Ouest, espece, taille, pds_musc…). `write_survey()` (`Fonction_rech.R`, `reg_ml()`) fits
  `lm(log(pds_musc) ~ log(taille))` by zone × sub-zone × species (all the zone only if the sub-zone has no data,
  so no 20A "global" fit) and writes class.1000 / d / debfin / global CSVs: **coefficients not exported**.
- Built (2026-12-03), see next section.

### Length-weight relations in peq (`R/length_weight.R`, `params/length_weight.csv`)
- `params/length_weight.csv` keeps **every relation ever used**, one row each:
  `valid_from, valid_to, zone, esp, step, s_zone, slope, intercept, status, origin, fit_id, source, updated`.
  - `origin`: `legacy_sas` (copied from the SAS programs, values not explained, `source` = program, line and SAS
    comment) or `survey_fit` (a fit of the survey export, named by `fit_id`).
  - `status`: `in_use` or `archived`. Archived rows are never used; they keep the years they applied to when known
    (blank = unknown; blank validity is harmless on an archived row). Legacy rows are never deleted, even when a
    survey fit replaces them: switching = `archived` on the old row, `in_use` on the new one.
  - `step`: 2, 3 or blank (both). Needed because SAS steps 2 and 3 use different 20A relations in 2025.
  - `s_zone`: part of the survey zone the fit comes from (Centre, Ouest, Ext, global…), for information.
- `read_length_weight(cfg, step)`: rows `in_use`, valid in the year; a `survey_fit` row (step blank, both steps)
  takes precedence over the `legacy_sas` rows of that step for its zone × esp; at most one of each per
  zone × esp, else the run stops. `cfg$use_survey_fits = FALSE` keeps only the SAS values (parity tests).
- **Selection rule (decision 2026-12-21)**, per zone × esp of a year: (1) survey fit of the same year, zone
  level (`s_zone = global`, never a sub-zone); (2) else the closest year within `max_gap` = 2 years inclusive
  (2020 → 2018–2022); two years equally close (2019 and 2021) → mean of slopes and intercepts (= geometric mean
  of the predicted weights, the model being linear in log weight); (3) else the SAS value of the year. One
  relation for both steps. A commercial zone takes the fits of the survey zone given by `params/lw_zone_rules.csv`
  (2025: 20F → 20A, 16D → 16E, as SAS borrowed them). Plausibility (`config.yml` `constants: length_weight:`
  r2 ≥ 0.9, n ≥ 10, slope 2.5–3.5, `check_fit_plausibility()`): an implausible fit stops the selection and the
  run (a bad 2024 20A export, slope −0.2 and r² 0.02, was caught only by eye before it was replaced).
- `select_length_weight(cfg)` writes the choice as `survey_fit` rows valid in that year only (`fit_id`
  `a + b` for a mean, `source` says same year / closest / mean), replacing that year's earlier rows; written,
  not recomputed at each run, so a rerun of an old year does not change silently when a new survey year is
  exported. `check_lw_selection(cfg)` (`main.R` section 11) warns when the current export would give another
  choice. Zones considered: those with a relation in use in the year, those named in `lw_zone_rules.csv`, and
  those with a fit within the gap.
- 2025 trial (scratch copy, 2026-12-21): 16E/16D and 16F Iceland → 2025 fits, 20A/20F giant → mean of 2024 and
  2026; others stay SAS (no 20A Iceland fit). Outputs: 20A giant n landed −1.7 %, 20A Iceland −1.8 % (implicit
  species split), step 2 20A giant muscle weight −1 to −2 %; port unchanged; 16E/16F not sampled in 2025.
- 2025 content: all relations of `2-Pei2025___.sas` (l. 188–206) and `3-Peq2025__t.sas` (l. 1304–1340) as
  `legacy_sas`: the active ones `in_use` from 2025 (earlier years to fill when rebuilt), the commented-out ones
  `archived` (15, 16G/H/I, 17A2, 18B/18C 2004, 20C 2008, 20D 2005, 20A Centre 2005 by quad, 18B/16A1 2022).
- **Survey export**: the survey routine (research survey programs, outside peq) writes `lw_fits_*.csv`, one row
  per fit for every zone × species with biometry that year: one per sub-zone and one `global` (whole zone). The
  export code was drafted in peq, then integrated into the survey routine (2026-12; removed from peq). Columns: `fit_id`
  (`<annee>_<zone>_<s_zone|global>_<G|I>`), `annee, zone, s_zone, espece, esp, intercept, slope, n, n_dropped, r2,
  sigma, taille_min, taille_max, fit_date`. Same model as `write_survey()` (`lm(log(pds_musc) ~ log(taille))`); a
  sub-zone fit equals `write_survey()`'s for that year. Differences: no fallback to another year or to the whole
  zone, weights/lengths ≤ 0 left out (`n_dropped`), at least 10 individuals. Rerunning a year overwrites its file.
- **Bridge**: the folder of the exports is `PEQ_SURVEY_FITS` (`.Renviron`) or `survey_fits` (`config.yml`); needed
  only once a `survey_fit` row exists. Every `lw_fits_*.csv` in it **and its subfolders** is read, so it can be the
  top of the survey tree (`Output_R/<region>/<zone>/<year>/lw_fits_<annee>_<zone>.csv`); a `fit_id` found in two
  files (e.g. a stale copy) stops the run, naming both paths. Every run checks its `survey_fit` rows: `fit_id` present in the export, same
  species, slope and intercept within 1e-5 (`lw_tolerance`), else it stops (fail loudly). `check_length_weight(cfg)`
  checks every `survey_fit` row of the file. After a reviewed refit, `update_length_weight(cfg, fit_ids, reason)`
  overwrites slope/intercept of every row of those fits (decision: rebuilt years use the refit) and writes
  date, reason, author in `updated`; git keeps the old values. Legacy rows are never changed by it.
- No checksum of the export in `sources.yml`: the value check is stronger, and the export lives outside the
  input root.

## Open questions (to revisit as more years are added)
Differences with SAS kept on purpose for now; no effect on 2025. Decide once older years show whether they matter.
- **20A and 20F: separate or pooled in step 2.** SAS pools them in its "Zone 20A" tables (`where zone in("20A","20F")`);
  peq gives them separately (`species_tables` group by zone). 2025 has no 20F sample. If pooling is wanted, it can be
  a grouping rule (e.g. a `secteur` column from a rule set) rather than code, so it can change with `valid_from`/`valid_to`.
- **Gisement fallback: the quad or "Autres".** Step 1 gives the quad when no gisement rule matches
  (`params/gisement_rules.csv`, order 99, `result_field = quad`); step 2 gives "Autres" (and has no GL37 rule). peq uses
  the step 1 rules for both steps. In 2025 every step 2 tow (20A) matches a named gisement. Options: keep the quad,
  switch to "Autres", or a separate rule set for step 2 (e.g. `params/gisement_species_rules.csv`).
  Step 3 has a third variant: fallback `zone` for 18A, else the quad, and no Prevel / Baie de Gaspé / Forillon / GL37
  rules. peq uses the step 1 rules everywhere.
- **Zone recoding differs between steps.** Step 1: 16A → 16A1 (GX03/GX04) / 16A2, 17A → 17A1 / 17A2, 18B → 18B1.
  Step 3 (`combine`): only 16A + GX04 → 16A1 (16A + GX03 stays 16A), 17A kept, 18B → 18B1 / 18B2 by quad. peq uses
  the step 1 zones everywhere; no 2025 effect (16A GX04, 20A). The zone check flags an 18B tow in an 18B2 quad.
- ~~Length-weight relations of step 3~~: decided 2026-12-21 (selection rule, see Length-weight relations in peq).
  20A/20F Iceland has no survey fit: it keeps the temporary step 2 SAS relation.
- **Sampling fraction across tows**: the weighting adds the counts of all tows of a sample, whatever their
  `frac_ech` (as SAS). Only the per-species samples of one tow are checked.

## Plan
1. Scaffold: `DESCRIPTION`, renv, `config.yml`, `.gitignore` (`outputs/`, `renv/library/`, `_targets/`), `main.R`.
2. `years/2025/sources.yml` (paths relative to input root + sha256).
3. Layouts for 2025 + `read.R`; check record counts.
4. Engines with unit tests: `corrections.R`, `rules.R`.
5. Step 1 content: 2025 zone/gisement rules as CSV, 2025 corrections, `distance.R` (`sf`, replaces `GEO_SAS.SUB`), `estimate.R`. **Done.**
6. Parity test vs `Peq2025s__u_SE.trait.dbf` and `Peq2025s_m_*.out` (known diff: `an`). **Done** (+ listing tables).
7. Then steps 2 (**done**) → 3 (**done**) → 4 (**done**) for 2025; then work backward one year at a time, filling `valid_from`/`valid_to`.

## Environment notes
- WSL2 (Ubuntu), R 4.5.2, renv with the project library in `renv/library`; `.Renviron` (git-ignored, see
  `.Renviron.example`) sets `PEQ_INPUT_ROOT`, the renv paths (`RENV_PATHS_*`, no cache) and `TZ` for the Claude Code
  sandbox. System libraries installed: libuv1-dev (fs), GDAL/GEOS/PROJ/udunits (sf, lwgeom).
- External data kept inside the project folder on the development machine only, git-ignored: `ZIFF/` (ZIFF data
  and scripts; `PEQ_ZIFF` → `ZIFF/Data`) and `survey_export/` (copies of the survey `lw_fits_*.csv`;
  `PEQ_SURVEY_FITS` → `survey_export`). Other machines point these variables at the real folders outside peq
  (`S:`).
- Commands needing `sudo` cannot be run by Claude: the user runs them in their own terminal.
- Claude Code sandbox: writes allowed only in the working directory (and the temp folder) → launch Claude from
  `~/projects/peq`; `Commercial` is then read-only (desired).
- The team runs peq on Windows with the data on the `S:` network drive (`PEQ_INPUT_ROOT`); file name case and CRLF
  line endings are handled by `check_sources()`.
