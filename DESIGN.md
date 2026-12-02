# peq — design notes

Rewrite in R of the legacy SAS processing of the **commercial scallop (pétoncle) sampling**
(`~/projects/Commercial/Echantillonnage`): **at-sea sampling** (`petflq*.dat`, individual shell length, *taille*)
and **port sampling** (`petfpq*.dat`, individual muscle weight, *poids*).
This file is the handoff from the design discussion (2026-09-22/23).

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
  differ / changed / missing; letter case in names is ignored (Windows ↔ Linux, data migrations). A changed or
  missing **input** stops the run; reference files and legacy outputs only warn. A reviewed change is recorded with
  `accept_source(cfg, name, reason)`, which appends it to the entry's `changes` (date, previous sha256, reason,
  author, data folder) → history in git. The data folder is `PEQ_INPUT_ROOT` (per machine) or `input_root`.
- Every run writes a **manifest** (input checksums, git commit, config used).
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
│   ├── length_weight.csv
│   ├── code_lists.csv
│   └── field_names.csv      # SAS field name → descriptive name, French label, unit
├── years/<year>/             # only what is truly specific to one year
│   ├── sources.yml           # which raw files under Commercial/ + sha256 checksums
│   ├── landings.csv
│   ├── pooling.csv
│   └── corrections.csv
├── R/
│   ├── config.R  layouts.R  read.R  landings.R  rules.R  corrections.R
│   ├── prep.R  distance.R  estimate.R  species.R  sizefreq.R  weightfreq.R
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

### Checking a layout on a raw file (`check_layout()`)
- `check_layout(path, dataset, year)` reads any raw file with the layouts valid in `year` and lists every problem:
  record type not 1/2, first line not a header, text in columns no field covers, invalid values, codes missing from
  `params/code_lists.csv`, detail `no_ech`/`esp`/`date` differing from the header. Its `summary` (missing values,
  range or top values per field) is for judging plausibility: "0 problems" means every character is covered and
  parses, not that the field meanings are right.
- Workflow for an older year: start from the 2025 layouts (+ the earlier WIP YAML dictionaries in
  `claude_context/old_wip_peq/config/` as hypotheses), run `check_layout()`, confirm changes with that year's SAS
  `input` statements, add `valid_from`/`valid_to` rows.
- First results with the 2025 layouts (`Echantillonnage/data/raw/`): 2002 and 1996 → 0 problems, `vitesse` empty
  (speed absent before 2003, even in 1996 whose lines are 168 long); 1985 → 0 problems, `larg_m`/`pds_deb`/`pd_trait`/
  `vitesse` empty; 1990 → 3 free-text lines at the top (file merge note), a letter (E/B) in header col 76 (not in the
  spec), 35 details dated one day off their header, `larg_m`/`pds_deb`/`vitesse` empty.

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

### Landings and pooling (step 3 weighting)
- `landings.csv`: raw monthly landings, one row per zone/species/month, **no pre-summed values**:
  `zone, esp, mois, kg_muscle, source`.
- `pooling.csv`: which landing months are counted toward which sampled month:
  `zone, esp, landing_mois, sample_mois, note`.
- Check: every (zone, esp, month) with landings is either sampled or pooled into a sampled month; otherwise fail.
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
- Muscle weight (`add_muscle_weight()`): `params/length_weight.csv` (zone × esp, valid_from/valid_to, source):
  `poids_est` = exp(slope × log(taille) + intercept) g (SAS `poids`, renamed: `poids` is the port weight class),
  `pds_tot` = `poids_est` × `nb_vif`. Zones kept = zones of the file (2025: 19A, 20A, 20F, = SAS `if zone in(...)`).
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
| 4 | `4-Peq2025__p.SAS` (806 l.) | `petfpq25.dat` | muscle weight frequencies, quad fixes per boat, port/zone tables | weightfreq |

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
- **Pending: the weighting by landings** (`frq` → `n_annee`, `Peq2025__t.out`; by gisement → `Freq_gis_2025(t).xlsx`).
  Needs: the length-weight relations of step 3 (differ from step 2 for 20A; Iceland intercept −9.90759 suspicious),
  the monthly landings (typed sums in SAS; `Répartition_mensuelle_…xlsx` is not the landings) and the species split
  ratios (typed, source not recorded). See open questions.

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
- **Length-weight relations (step 3), landings and species split for the weighting**: see the step 3 section;
  survey relations to be exported by the survey scripts (`write_survey()`) and checked by peq.

## Plan
1. Scaffold: `DESCRIPTION`, renv, `config.yml`, `.gitignore` (`outputs/`, `renv/library/`, `_targets/`), `main.R`.
2. `years/2025/sources.yml` (paths relative to input root + sha256).
3. Layouts for 2025 + `read.R`; check record counts.
4. Engines with unit tests: `corrections.R`, `rules.R`.
5. Step 1 content: 2025 zone/gisement rules as CSV, 2025 corrections, `distance.R` (`sf`, replaces `GEO_SAS.SUB`), `estimate.R`. **Done.**
6. Parity test vs `Peq2025s__u_SE.trait.dbf` and `Peq2025s_m_*.out` (known diff: `an`). **Done** (+ listing tables).
7. Then steps 2 (**done**) → 3 (unweighted part **done**; weighting pending) → 4 for 2025; then work backward one year at a time, filling `valid_from`/`valid_to`.

## Environment notes
- Claude Code sandbox: writes allowed only in the working directory → launch Claude from `~/projects/peq`;
  `Commercial` is then read-only (desired). `~/projects/Commercial` is owned by `nobody`, so a session whose working
  directory is inside it cannot start the sandbox.
- `~/.claude/settings.json`: `sandbox.excludedCommands: ["git"]`, network allow `*.r-project.org` (not yet verified working).
- To verify in the new session: CRAN reachable, `git` works, git `user.name`/`user.email` set for commits.
