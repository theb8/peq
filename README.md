# peq: commercial scallop sampling

R rewrite of the legacy SAS processing of the commercial scallop (pétoncle) sampling of the Quebec region:

- **at-sea sampling** (`petflq<yy>.dat`): tows and shell lengths (*taille*);
- **port sampling** (`petfpq<yy>.dat`): muscle weights (*poids*).

One run processes one year. The raw data stay in the legacy archive (read-only); everything that defines how a
year is processed (layouts, rules, parameters, corrections, landings) is here, under git.

## Running a year

1. **Once per machine**
   - Open `peq.Rproj` in RStudio (double-click it, so R starts in the project folder). At start, R tries to
     download and install renv itself; the packages are not in the clone (`renv/library` is not in git).
     If R says renv is not installed (no internet, proxy), type in the console `install.packages("renv")`,
     then restart R (Session > Restart R).
   - Then type `renv::restore()` and answer `y`: it installs the packages of `renv.lock` in `renv/library`.
   - Copy `.Renviron.example` to `.Renviron` and set the folders of this machine: `PEQ_INPUT_ROOT` (legacy
     archive, the folder that contains `Echantillonnage/`), `PEQ_ZIFF` (ZIFF Data folder), and `PEQ_SURVEY_FITS`
     when needed. Restart R.
2. **Each run**: open `main.R`, set `year` in section 1, click **Source** (or run one section at a time).
3. Results are written to `outputs/<year>/` (CSV, described in [`outputs/README.md`](outputs/README.md)).

If something is wrong in the data or the parameters, the run stops and says what and where (file, line).
Nothing is corrected silently.

## What `main.R` does

| Sections | Legacy SAS program | What |
|---|---|---|
| 1–5 | | settings, check of the raw files (checksums), reading, corrections |
| 6–10 | step 1 `1-Peq<year>_u_se.sas` | tows: zones, gisements, distances, catch per unit effort (CPUE), map positions |
| 11 | step 2 `2-Pei<year>___.sas` | proportion of giant and Iceland scallop in the samples |
| 12 | step 3 `3-Peq<year>__t.sas` | zone check, sizes, dead and pre-recruit percentages |
| 13–14 | step 3 | monthly landings (ZIFF), pooling, size frequencies weighted by the landings |
| 15 | step 4 `4-Peq<year>__p.SAS` | port sampling: muscle weights, weighted by the landings |
| 16 | | record of the run: `manifest.yml` (raw files, code version, parameters, outputs) |

## Folders

| Folder / file | What | Details |
|---|---|---|
| `main.R` | the script to run, for non-programmers: numbered sections, one or two calls each | |
| `R/` | the functions (logic) | [`R/README.md`](R/README.md) |
| `params/` | rules and parameters, versioned over the years | [`params/README.md`](params/README.md) |
| `layouts/` | positions of the fields in the raw files, versioned over the years | `params/README.md` |
| `years/<year>/` | what is specific to one year: raw file list, corrections, landings, pooling | [`years/README.md`](years/README.md) |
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
