# years: what is specific to one year

One folder per year (`years/<year>/`), holding only what cannot be a rule: which raw files to read, fixes of
individual records, and the landings with the choices made to weight them. Everything else is in `params/`
(rules valid over several years). These files are reviewed and committed; git keeps their history.

## `sources.yml`: raw files and their checksums

Which files of the legacy archive are used, with paths relative to the data folder (`PEQ_INPUT_ROOT`, or
`input_root` in `config.yml`), in three groups:

- `inputs`: the raw files processed (`taille` = at-sea sampling `petflq<yy>.dat`, `poids` = port sampling
  `petfpq<yy>.dat`), **always from `Echantillonnage/data/raw`** (the year folders of the archive hold copies
  of some of them; an input elsewhere stops the run);
- `reference`: files used only to explain legacy results (e.g. `GEO_SAS.SUB`);
- `legacy_outputs`: SAS outputs of that year, for the parity tests.

Each entry has the `sha256` of the file, its `size`, and for text files `sha256_text` (without line endings, so
a Windows/Linux copy is not a change). `check_sources()` checks them before every run: a changed or missing
**input stops the run**; reference files and legacy outputs only warn. Letter case in file names is ignored.

If a raw file changed on purpose (e.g. corrected at the source), check the change, then record it:

```r
accept_source(cfg, "taille", reason = "why it changed")
```

This adds the date, previous checksum, reason and author to the entry's `changes`, then commit the file.

## `corrections.csv`: fixes of individual records

One correction per row; applied before any processing, and listed in `outputs/<year>/corrections_applied.csv`.

| Column | Meaning |
|---|---|
| `dataset` | `taille` (at-sea file) or `poids` (port file) |
| `nbpc`, `no_ech`, `trait` | key of the records to fix (boat, sample, tow); **blank = any** |
| `field` | field to change (SAS name) |
| `old_value` | value expected now (blank = expected missing) |
| `new_value` | new value |
| `n_expected` | number of records the key must match |
| `reason`, `author` | why, who |

The run stops if the key matches another number of records than `n_expected`, or if the current value is not
`old_value`: the raw data changed since the correction was written, and someone must review it. A rule that
applies to every record meeting a condition belongs in a `params/*_rules.csv` file instead.

## `exclusions.csv`: lines, tows or samples left out

`corrections.csv` changes headers; this file leaves records out: **detail lines** (e.g. lengths that belong to another
tow) or **whole tows and port samples**. The raw file is not changed. One exclusion per row, applied after the
corrections. What is left out is listed in `outputs/<year>/exclusions_applied.csv` (raw file, line number, reason).

| Column | Meaning |
|---|---|
| `dataset` | `taille` (at-sea file) or `poids` (port file) |
| `record` | `detail`: only the length or muscle weight lines selected; `header`: the tow or port sample itself, with all its lines |
| `nbpc`, `no_ech`, `trait` | boat, sample, tow **of the header**; blank = any (no `trait` in the port file) |
| `field`, `value` | only the records with this value in this field, of the detail line (`detail`; e.g. `date`, `16/04/24`, written as in the raw file) or of the header (`header`; e.g. `mois`, `10`); both blank = no other condition |
| `n_expected` | number of detail lines (`detail`) or of tows / samples (`header`) this must select |
| `reason`, `author` | why (required), who |

Examples (2024): the 42 lengths dated 16/04/24 under the header of sample 38, dated 26/03/24; the 12 October tows of
boat 17098:

```
taille,detail,176708,38,17,date,16/04/24,42,"Dated 16/04/24 under a tow of 26/03/24: other tow, not identified",name
taille,header,17098,,,mois,10,12,"No fishing in October 2024 for this boat in ZIFF, VMS or purchase slips",name
```

The run stops if a row selects another number of records than `n_expected`, or a line already left out by another row.
With `detail` the tow itself stays: its CPUE does not change. With `header` the tow or sample is used nowhere. Edit this file in a text editor: Excel rewrites the dates.

## `landings.csv`: monthly landings (step 3 weighting)

Muscle weight landed by zone, gisement and month of capture, from the ZIFF (logbook) data. **Do not type it**:
create or update it with `import_landings(cfg)` once the ZIFF data of the year are corrected (or after a ZIFF
correction), then review the changes it lists and commit it. Zone and gisement are given by the peq rules
(`params/zone_rules.csv`, `params/gisement_rules.csv`) from the quad and position of each ZIFF record.

| Column | Meaning |
|---|---|
| `zone`, `gisement`, `mois` | where and when (month of the capture date) |
| `cod_esp` | ZIFF species code: 612 = scallops (both species), 617 = Iceland scallop |
| `kg_muscle` | muscle weight landed (kg) |
| `n_records` | number of ZIFF records summed |
| `source` | ZIFF file and its date (or another source for years typed by hand) |

Each run compares the file with the ZIFF file when it can be reached (`PEQ_ZIFF`) and warns if they differ.
For years before ZIFF, the rows can be typed by hand, with their `source`.

## `pooling.csv`: which landings weight which sample

A landing is weighted by the samples of its month (and gisement). When that month has no sample, this file says
what to do with it, as the sums typed into the SAS programs did:

| Column | Meaning |
|---|---|
| `level` | `zone` (zone × month) or `gisement` (zone × gisement × month; zones of `params/gisement_weighting.csv`): at-sea samples (step 3); `port` (zone × month): port samples (step 4) |
| `zone`, `gisement`, `mois` | the landing (`gisement` blank at zone level; at port level, only on an `exclude` row, to leave out part of a zone, e.g. the zone 15 quads outside Blanc-Sablon) |
| `action` | `pool`: counted with another sample; `exclude`: not weighted |
| `sample_gisement`, `sample_mois` | the sample it is counted with (`pool` only; may be another gisement) |
| `note` | why (e.g. "no Ouest sample: weighted by the Est sample") |

One row per landing month. In a zone with samples, a landing whose month has no sample and no row here stops the
run; zones without any sample are only listed in a warning. A file with only the header line means nothing is
pooled. The result is in `outputs/<year>/debarquements.csv` (at-sea samples) and
`outputs/<year>/poids_debarquements.csv` (port samples).

## Adding a year

From the RStudio console, after `pkgload::load_all(".")`:

```r
start_year(2024)
```

It creates `years/2024/` and never overwrites it (delete the folder to start again):

- `sources.yml` with the raw files of the year in `Echantillonnage/data/raw` (`petflq24.dat`, `petfpq24.dat`,
  letter case ignored) and their checksums. Other files of the year (e.g. `Petflq01_IDM.DAT`) are listed, not
  used; to use one, give it: `start_year(2001, files = c(taille = "Petflq01_IDM.DAT"))`. A year without port
  file gets only `taille`;
- `corrections.csv`, `exclusions.csv`, `pooling.csv`, `landings.csv` with their header line only.

It then checks the raw files with `check_layout()`, with the layouts valid in the year or, when there are none
yet, those of the closest year that has some, writes the problems and field summaries to
`outputs/<year>/check_layout_<dataset>_problems.csv` / `_summary.csv`, and lists what is left to do by hand:
validity of the layouts and of the rules in `params/`, the corrections and pooling from that year's SAS
programs, the landings, the legacy outputs of the parity test (the SAS files of the year are listed), then a
run of `main.R` with that year.
