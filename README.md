# peq: commercial scallop sampling

R rewrite of the legacy SAS processing of the commercial scallop (pétoncle) sampling of the Quebec region:

- **at-sea sampling** (`petflq<yy>.dat`): tows and shell lengths (*taille*);
- **port sampling** (`petfpq<yy>.dat`): muscle weights (*poids*).

One run processes one year. The raw data stay in the legacy archive (read-only); everything that defines how a
year is processed (layouts, rules, parameters, corrections, landings) is here, under git.

## How to use : running a year

1. **Once per machine (first time)**
   - Open `peq.Rproj` in RStudio. At start, R tries to
     download and install renv itself; the packages are not in the clone (`renv/library` is not in git).
     If R says renv is not installed  type `install.packages("renv")`,
     then restart R (Session > Restart R).
   - Then type `renv::restore()` to install the packages of `renv.lock` in `renv/library`.
   - Copy `.Renviron.example` to `.Renviron` and set the folders of this machine: `PEQ_INPUT_ROOT` (legacy
     archive, the folder that contains `Echantillonnage/`), `PEQ_ZIFF` (ZIFF Data folder), and `PEQ_SURVEY_FITS`
     when needed. Restart R.
2. **Each run**: open `main.R`, set `year` in section 1, click **Source** (or run one section at a time).
3. Results are written to `outputs/<year>/` (CSV, described in [`outputs/README.md`](outputs/README.md)).

If something is wrong in the data or the parameters, the run stops and says what and where (file, line).
Nothing is corrected silently.

For a year that is not in `years/` yet, see [Adding a year](#adding-a-year) first.

## What `main.R` does

| Sections | Legacy SAS program | What |
|---|---|---|
| 1–5 | | settings, check of the raw files (checksums), reading, corrections, lines left out |
| 6–10 | step 1 `1-Peq<year>_u_se.sas` | tows: zones, gisements, distances, catch per unit effort (CPUE), map positions |
| 11 | step 2 `2-Pei<year>___.sas` | proportion of giant and Iceland scallop in the samples |
| 12 | step 3 `3-Peq<year>__t.sas` | zone check, sizes, dead and pre-recruit percentages |
| 13–14 | step 3 | monthly landings (ZIFF), pooling, size frequencies weighted by the landings |
| 15 | step 4 `4-Peq<year>__p.SAS` | port sampling: muscle weights, weighted by the landings |
| 16 | | record of the run: `manifest.yml` (raw files, code version, parameters, outputs) |

## Automatic V.S. By hand features

**Automatic**: everything `main.R` calls. It reads `params/`, `layouts/` and `years/<year>/` but never changes them:
it writes only in `outputs/<year>/`, so it can be run as often as needed. Its checks (`check_sources()`,
`check_landings()`, `check_lw_selection()`) stop or warn, and name the function to run by hand if one is needed.

**By hand**: the functions listed below. `main.R` never runs them, because most of them change files that define the
results. Run them in the RStudio console, then review the change (git diff) and commit it.

| Function | When | What it changes |
|---|---|---|
| `start_year(year)` | once, to add a year | creates `years/<year>/`; writes the layout check in `outputs/<year>/` |
| `check_layout(path, dataset, year)` | to check a raw file against the layouts | nothing (prints a report) |
| `import_landings(cfg)` | once the ZIFF data of the year are corrected; again after a ZIFF correction | rewrites `years/<year>/landings.csv` |
| `select_length_weight(cfg)` | once per year; again when `main.R` warns that the survey fits give another choice | the survey rows of that year in `params/length_weight.csv` |
| `update_length_weight(cfg, fit_ids, reason)` | after a survey fit already in use was redone (`main.R` stops: values differ) | the rows using that fit in `params/length_weight.csv`, **for all years** |
| `accept_source(cfg, name, reason)` | after a raw file changed for a good reason (`main.R` stops: `CHANGED`) | the checksum in `years/<year>/sources.yml` |

The other files (`corrections.csv`, `exclusions.csv`, `pooling.csv`, the rules in `params/`, `layouts/`) have no
function: edit them directly, in a text editor or in Excel (saved as CSV UTF-8). Exception: edit `exclusions.csv` only
in a text editor, because Excel rewrites its dates.

Before using these functions, load peq and the settings of the year (`start_year()` and `check_layout()` do not
need `cfg`):

```r
pkgload::load_all(".")
cfg <- load_config(2024)
```

## Adding a year

Example with 2024. Follow the order: steps 4 and 5 need the rules of step 2.

**1. Create the year**

```r
pkgload::load_all(".")
start_year(2024)
```

This finds the raw files, creates `years/2024/` (`sources.yml`, and `corrections.csv`, `exclusions.csv`, `pooling.csv`,
`landings.csv` with only their header line), checks the raw files against the layouts and lists what is left to do. It never
overwrites an existing year.

Option `files`: use a raw file with another name (the function lists those it finds):
`start_year(2001, files = c(taille = "Petflq01_IDM.DAT"))`.

**2. Make the layouts and rules valid for the year**

Every row of `layouts/*.csv` and of most `params/*.csv` files has `valid_from` / `valid_to` (years included; blank =
no limit). The current rows start in 2025.

- **Later year** (2026…): rows with a blank `valid_to` already apply. Add rows only for what changed.
- **Older year** (2024…): compare with the SAS programs of that year.
  - Same rule: change `valid_from` to the older year (2025 → 2024).
  - Different rule: leave the row as it is and add one for the older year (`valid_from` = `valid_to` = 2024).

| File | What to check for the year |
|---|---|
| `layouts/*.csv` | field positions: read `outputs/2024/check_layout_*_problems.csv` and `_summary.csv` |
| `zone_rules.csv`, `gisement_rules.csv`, `zone_journ_rules.csv` | zones and gisements |
| `esp_rules.csv`, `estimate_use_rules.csv`, `prerecruit_rules.csv` | missing species, tows used for the CPUE, commercial sizes |
| `species_zones.csv` | zones of the species proportions |
| `gisement_weighting.csv` | zones also weighted by gisement. **No row valid = no weighting by gisement, without any message** |
| `port_species_rules.csv` | species split of the port landings. **Review it every year**: the row for zones 15 and 18B1 is valid in 2025 only |
| `lw_zone_rules.csv` | zones that take the survey fits of another zone |
| `length_weight.csv` | the SAS relations of the year (`legacy_sas` rows), used where there is no survey fit |

For the other files in this table, the run stops if no row is valid in the year. The columns of each file are
explained in [`params/README.md`](params/README.md).

To check a raw file again after changing the layouts, or with the layouts of another year (`layout_year`):

```r
cfg <- load_config(2024)
file <- file.path(cfg$input_root, "Echantillonnage/data/raw/petflq24.dat")
check_layout(file, "taille", 2024)                      # "taille" = at-sea file, "poids" = port file
check_layout(file, "taille", 2024, layout_year = 2025)
```

**3. Type the corrections** in `years/2024/corrections.csv`: errors in individual records, from the SAS programs of
the year or from the layout check. Lengths, muscle weights or whole tows that must not be used (e.g. they belong to another tow)
go in `years/2024/exclusions.csv`. Leave only the header line if there are none.

**4. Import the landings** (needs `PEQ_ZIFF` in `.Renviron`)

```r
import_landings(cfg)
```

It reads `<PEQ_ZIFF>/2024_R/ziff_petoncle.csv`. For a year without this file, type the rows of
`years/2024/landings.csv` by hand, with their `source`.

**5. Choose the length-weight relations** (needs `PEQ_SURVEY_FITS` in `.Renviron`)

```r
select_length_weight(cfg)
```

For each zone and species it takes the survey fit of the year, else of the closest year (at most 2 years away; the
mean if two years are equally close), else the SAS value. It prints the choice and writes it in
`params/length_weight.csv`. If this step is skipped, `main.R` uses the SAS values, and warns when a fit is available.

**6. Run `main.R`** with `year <- 2024` in section 1. A stop is normal the first times: the message says what to fix.
In particular, section 13 lists the landings of months without samples: for each one, add a row to
`years/2024/pooling.csv` (`pool` = count it with another sample, `exclude` = leave it out), then run again.

**7. Check and commit**: read the warnings, compare the results with the SAS outputs of the year if they exist
(ideally in a parity test, as `tests/testthat/test-parity-2025.R`), run the tests, then commit `years/2024/`,
`params/` and `layouts/`.

The columns of the files in `years/<year>/` are explained in [`years/README.md`](years/README.md).

### Settings in `config.yml`

These apply to **all years**: changing one also changes the results of the years already done when they are run again.

| Setting | What |
|---|---|
| `input_root`, `ziff_dir`, `survey_fits` | default folders. Do not change them for one machine: set `PEQ_INPUT_ROOT`, `PEQ_ZIFF`, `PEQ_SURVEY_FITS` in `.Renviron` |
| `output_dir`, `input_encoding` | results folder, encoding of the raw files |
| `shell_to_muscle` | shell weight / muscle weight factor (8.3) |
| `distance_tolerance` | when the distance between positions is kept (0.75–1.25 × the distance from the speed) |
| `ci_multiplier` | confidence intervals (1.96) |
| `length_weight` | choice of the survey fits: `max_gap` (years), and what makes a fit plausible: `min_r2`, `min_n`, `slope_min`, `slope_max` |

## Folders

| Folder / file | What | Details |
|---|---|---|
| `main.R` | the script to run: numbered sections, one or two calls each | |
| `R/` | the functions (logic) | [`R/README.md`](R/README.md) |
| `params/` | rules and parameters, versioned over the years | [`params/README.md`](params/README.md) |
| `layouts/` | positions of the fields in the raw files, versioned over the years | `params/README.md` |
| `years/<year>/` | what is specific to one year: raw file list, corrections, exclusions, landings, pooling | [`years/README.md`](years/README.md) |
| `outputs/<year>/` | results (git-ignored, rewritten at each run) | [`outputs/README.md`](outputs/README.md) |
| `tests/testthat/` | unit tests and comparison with the legacy SAS outputs (parity) | |
| `config.yml` | global settings: default folders, constants (shell → muscle factor 8.3, …) | |
| `DESIGN.md` | design, decisions, differences with SAS, open questions | |

## Principles

- **The year is a parameter, never an edit**: no year-specific code. Anything that changed over time has
  `valid_from` / `valid_to` columns, so older years can be rebuilt with the rules of their time.
- **Fail loudly**: bad data, a missing rule or a changed raw file stops the run with what and where.
- **Every raw file is fingerprinted** (`years/<year>/sources.yml`, sha256): a changed input stops the run until
  the change is reviewed and accepted (`accept_source()`).
- **Same results as SAS**, except for known SAS bugs, which are fixed and listed (`DESIGN.md`, parity tests).
- Base R for tables (no dplyr); the code uses the SAS field names (`quad`, `esp`, `no_ech`…), and the outputs
  use descriptive names (`params/field_names.csv`).

## Tests

```r
pkgload::load_all("."); testthat::test_dir("tests/testthat")
```

`tests/testthat/test-parity-2025.R` compares the 2025 results with the legacy SAS outputs; each accepted
difference is explained there.
