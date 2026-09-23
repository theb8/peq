# peq — design notes

Rewrite in R of the legacy SAS processing of the **commercial scallop (pétoncle) sampling**
(`~/projects/Commercial/Echantillonnage`): **at-sea sampling** (`petflq*.dat`, individual shell length, *taille*)
and **port sampling** (`petfpq*.dat`, individual muscle weight, *poids*). Status: design agreed, no code written yet.
This file is the handoff from the design discussion (2026-09-22/23).

## Principles

- `~/projects/Commercial` is the **read-only legacy archive**: raw data stays there, never copied or modified.
- Everything else lives in `~/projects/peq` under git: code, config, layouts, parameters,
  per-year human-authored data (landings, pooling, corrections) and outputs (outputs are git-ignored).
- **The year is a parameter, never an edit.** `Rscript main.R --year 2025`. No year-specific code.
- Must be able to **rebuild older years**: anything that changed over time carries `valid_from`/`valid_to`
  instead of being copied per year.
- Every run writes a **manifest** (input checksums, git commit, config used).
- Outputs: plain **CSV** for now.
- Scope for now: **Echantillonnage only**. Ziff (logbooks) is out of scope (its recent raw data lives
  outside `Commercial`, on `S:`/`\\dcqcimlna01a`).

## Layout

```
peq/
├── main.R                    # Rscript main.R --year 2025
├── DESCRIPTION               # internal package: deps + devtools::load_all()
├── renv.lock                 # renv; packages install into peq/renv/library
├── config.yml                # input root (~/projects/Commercial), output dir, global constants
├── layouts/                  # fixed-width record layouts, versioned by valid_from/valid_to
├── params/                   # rules and parameters, versioned by valid_from/valid_to
│   ├── gisement_rules.csv
│   ├── zone_rules.csv
│   ├── zone_journ_rules.csv
│   ├── length_weight.csv
│   └── code_lists.csv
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
- Packages: `readr::read_fwf` (latin1, converted to plain data.frame on read), base R for table manipulation (`reshape`, `merge`, `aggregate`; no dplyr/tidyr), `lubridate`, `yaml`, `testthat`, `foreign` (legacy .dbf for parity).
  `sf` for geospatial work (tow distances replace `GEO_SAS.SUB`); needs GDAL/GEOS/PROJ/udunits system libs
  (`sudo apt install libgdal-dev libgeos-dev libproj-dev libudunits2-dev`), not installed yet.

### Versioning over time
- Every row of `layouts/*` and `params/*` has `valid_from`, `valid_to` (years, inclusive; blank = open).
- A run for year Y uses only rows valid in Y.

### Layouts
- Reconstructed from **each year's SAS `input` statements** (simplest source of truth).
- One file per dataset × record type: `taille_header.csv`, `taille_detail.csv`, `poids_header.csv`, `poids_detail.csv`
  (dataset names = input names in `sources.yml`: `taille` = at-sea `petflq*.dat`, `poids` = port `petfpq*.dat`).
- Columns: `valid_from, valid_to, field, start, end, type, decimals`.
- Files have two record types: `v1 = 1` in column 1 = header (tow/sample), otherwise detail (size classes / weights).

### Rules (zone, zone_journ, gisement, …)
- **Structured columns only**, no R expressions in CSVs.
- Proposed columns: `valid_from, valid_to, order, zone, quad, lat_min, lat_max, lon_min, lon_max, result, note`.
- Evaluated in `order`, **first match wins** (mirrors SAS `if / else if` chains); unmatched → fallback defined per rule set
  (e.g. legacy gisement falls back to `quad`).
- Generic engine `apply_rules()` in `R/rules.R`.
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

## Legacy map (2025 programs, `Commercial/Echantillonnage/2025/`)

| Step | SAS | Input | What it does | peq module |
|---|---|---|---|---|
| 1 | `1-Peq2025_u_se.sas` (1198 l.) | `petflq25.dat` (headers) | corrections, zone recoding, gisement chain, distance (`geo_sas.sub`), CPUE + ratio variance by zone / zone×esp / zone×nbpc×esp / ×mois / zone×gisement×esp; map exports | prep, rules, corrections, distance, estimate |
| 2 | `2-Pei2025___.sas` (398 l.) | `petflq25.dat` (detail) | species proportions (Géant=1 / Islande=2) via length-weight regressions per zone | species, params/length_weight |
| 3 | `3-Peq2025__t.sas` (1709 l.) | `petflq25.dat` | header checks, corrections, `z_journ` by quad, size frequencies weighted by monthly landings | sizefreq, landings, pooling |
| 4 | `4-Peq2025__p.SAS` (806 l.) | `petfpq25.dat` | muscle weight frequencies, quad fixes per boat, port/zone tables | weightfreq |

Shared lookup: `Commercial/Echantillonnage/GEO_SAS.SUB`: one routine, `HRADILEK`, geodesic distance (km) and azimuths between
two points on the Clarke 1866 ellipsoid (a = 6378.2064, b = 6356.5838 km). Step 1 uses it only for the tow distance
(start → end position). **Not ported**: replaced by `sf::st_distance()` in `distance.R`. Expect small differences vs legacy
(ellipsoid/method), mainly relevant for tows near the 0.75/1.25 tolerance bounds → handle in the parity test.

### 2025 `petflq25.dat` header layout (from step 1 `input`; `lrecl=170` in step 1, `168` in steps 2–3)
```
v1 1 (=1 header)  nbpc 2-7  jour 8-9  mois 11-12  an 14-15  zone $17-19  quad $20-23  frac_ech 25-27
nb_trait 33-35  la_deg_m 41-42  la_min_m 43-46 .2  lo_deg_m 48-49  lo_min_m 50-53 .2
la_deg_r 55-56  la_min_r 57-60 .2  lo_deg_r 62-63  lo_min_r 64-67 .2  duree 69-70  comment $77-136
esp 137  no_ech $138-140  larg_m 141-144  pds_deb 145-150  typ_deb $151  trait 153-155
pd_trait 156-160  typ_tr $161  prof 162-164  vitesse 166-168 .1
```
Detail records (step 2/3): `taille 13-15  nb_vif 17-19  nb_mort 20-22`. `petfpq25.dat` detail: `poids 13-15` (`lrecl=105`).
Note: `.2`/`.1` = implied decimals in SAS.

## Known legacy bugs / oddities found so far
- `1-Peq2025_u_se.sas` line ~920 hard-codes `an=2022` → 2025 `Peq2025s__u_SE.trait.dbf` labels rows as 2022.
- Program headers still say `Peq2022…` (copied forward each year).
- Ziff (out of scope, for reference): 2024/2025 `1-P_Zif`, `2-P_Valid`, `4-P_Summ` point at 2022 inputs; path typos
  `ziff\20242\`, `ziff\20252\`. Actual 2024/2025 output .dbf contain the right years → saved .sas ≠ what was run.
- Legacy files are Latin-1 with CRLF.

## Plan
1. Scaffold: `DESCRIPTION`, renv, `config.yml`, `.gitignore` (`outputs/`, `renv/library/`, `_targets/`), `main.R`.
2. `years/2025/sources.yml` (paths relative to input root + sha256).
3. Layouts for 2025 + `read.R`; check record counts.
4. Engines with unit tests: `corrections.R`, `rules.R`.
5. Step 1 content: 2025 zone/gisement rules as CSV, 2025 corrections, `distance.R` (`sf`, replaces `GEO_SAS.SUB`), `estimate.R`.
6. Parity test vs `Peq2025s__u_SE.trait.dbf` and `Peq2025s_m_*.out` (known diff: `an`).
7. Then steps 2 → 3 → 4 for 2025; then work backward one year at a time, filling `valid_from`/`valid_to`.

## Environment notes
- Claude Code sandbox: writes allowed only in the working directory → launch Claude from `~/projects/peq`;
  `Commercial` is then read-only (desired). `~/projects/Commercial` is owned by `nobody`, so a session whose working
  directory is inside it cannot start the sandbox.
- `~/.claude/settings.json`: `sandbox.excludedCommands: ["git"]`, network allow `*.r-project.org` (not yet verified working).
- To verify in the new session: CRAN reachable, `git` works, git `user.name`/`user.email` set for commits.
