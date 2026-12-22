# params: rules and parameters

Everything here applies to every year, **as long as the row is valid**: the columns `valid_from` and `valid_to`
(years, inclusive; blank = open) say which years a row is used for. To change a rule from a given year, close
the old row (`valid_to`) and add a new one (`valid_from`); never edit a row that older years rely on. A run for
year Y uses only the rows valid in Y.

The files are plain CSV (UTF-8, comma separator). Edit them in a text editor or in Excel (saved as CSV UTF-8),
then run the tests and review the change (git diff) before committing it.

## Rule files (`*_rules.csv`)

A rule file gives a value to each record from conditions on its fields. One rule per row:

| Column | Meaning |
|---|---|
| `valid_from`, `valid_to` | years the rule is valid |
| `order` | rules are checked in this order; **the first rule that matches wins** (as the SAS `if / else if` chains) |
| condition columns | named after the field tested, see below; blank = no condition |
| `result` | the value given, or |
| `result_field` | the name of a field whose value is given (e.g. `quad`: "the gisement is the quad") |
| `note` | why the rule exists, SAS origin |

Condition columns:

- `<field>`: the value is one of the space-separated values of the cell (e.g. `quad` = `GX03 GX04`);
  `(blank)` matches a missing value;
- `<field>_not`: the value is none of them;
- `<field>_gt`, `_ge`, `_lt`, `_le`: the value is >, >=, <, <= the number of the cell (a missing value never
  matches).

All the conditions of a row must hold; an "or" is written as two rows with the same result. The last row is
usually a fallback with no condition. A record that matches no rule stops the run. The output tables keep the
`order` of the rule used (columns `regle_*`), to trace each value back to its rule.

| File | Gives | Used by |
|---|---|---|
| `zone_rules.csv` | the zone of a tow, from its zone and quad (e.g. 16A on GX03/GX04 → 16A1) | step 1, landings |
| `gisement_rules.csv` | the gisement (scallop bed), from the quad and start position | steps 1–3, landings |
| `esp_rules.csv` | the species of a tow when it is not recorded | step 1 |
| `estimate_use_rules.csv` | the CPUE tables a tow is used in: `all`, `species` (tables by species only), `none` | step 1 |
| `zone_journ_rules.csv` | the zone expected from the quad (SAS `z_journ`), for the zone check | step 3 |
| `prerecruit_rules.csv` | the commercial size (mm) by zone and species; below it a scallop is a pre-recruit | step 3 |
| `lw_zone_rules.csv` | the survey zone whose length-weight fits a commercial zone takes (20F → 20A, 16D → 16E; otherwise its own) | `select_length_weight()` |
| `port_species_rules.csv` | how a zone's landings are split between the species for the port weighting: `at_sea` (species share of the at-sea samples) or `port_sample` (all to the species sampled at port, as SAS) | step 4 |

## Other files

### `length_weight.csv`: length-weight relations
Muscle weight (g) = exp(`slope` × log(length in mm) + `intercept`). Keeps **every relation ever used**, one row
each: the values of the SAS programs (`legacy_sas`, never deleted) and the survey fits chosen for each year
(`survey_fit`, written by `select_length_weight()`).

**Which relation a year uses**, for each zone and species (decision 2026-12-21):
1. the survey fit of the zone (whole zone, `s_zone` = `global`) of the same year;
2. else the fit of the closest year at most 2 years away (`max_gap` in `config.yml`); when two years are as
   close (e.g. 2019 and 2021 for 2020), the mean of the two;
3. else the SAS value of the year (`legacy_sas` row).

A commercial zone may take the fits of another survey zone (`lw_zone_rules.csv`). One relation serves both steps.
The fits must be plausible (`r2`, `n`, slope range in `config.yml`), otherwise the run stops: fix the fit in the
survey program.

Once per year, after the survey exports of the years around it exist (`PEQ_SURVEY_FITS`):

```r
select_length_weight(cfg)
```

It prints what each zone and species uses and writes the chosen fits as `survey_fit` rows valid in that year only
(replacing the earlier ones of that year); review and commit the file. Each run checks these rows against the
export, and warns if the fits now available would give another choice (e.g. the fit of the year was exported
later): run `select_length_weight(cfg)` again to accept it.

| Column | Meaning |
|---|---|
| `zone`, `esp` | zone and species (1 giant, 2 Iceland) |
| `step` | SAS step that uses it: 2 (species proportions), 3 (weighting), blank = both (always blank for `survey_fit`) |
| `s_zone` | part of the survey zone the relation comes from (global, Centre, Ext…), for information |
| `slope`, `intercept` | coefficients (natural log) |
| `status` | `in_use` or `archived` (never used, kept as a record) |
| `origin` | `legacy_sas` (copied from the SAS programs) or `survey_fit` (fit exported by the survey programs) |
| `fit_id` | for a `survey_fit`: its identifier in the survey export (`lw_fits_*.csv`); two joined by ` + ` for a mean |
| `source` | where the values come from (program, line, SAS comment) |
| `updated` | date, reason and author of the last change of the row |

A zone and species may have only one `in_use` SAS relation per step and year, and one `survey_fit` row per year;
the `survey_fit` row takes precedence. To replace a SAS relation: set the old row to `archived` (with the reason
in `updated`) and add the new one. After a reviewed refit of a survey year, `update_length_weight()` copies the
new values into every row that uses that fit (all years).

### `species_zones.csv`
Zones of the species proportions (SAS step 2, `if zone in(...)`): `zone`, `note`. 2025: 19A, 20A, 20F.

### `gisement_weighting.csv`
Zones whose size frequencies are also weighted **by gisement** (SAS `data gisem`): `zone`, `note`.

### `code_lists.csv`
Allowed codes of the coded fields of the raw files (`field`, `code`, `label`), used by `check_layout()`. The
`port` codes give the port names of the port samples (from the SAS format of step 4): a port code missing here
stops the run, so add new ports to this list.

### `field_names.csv`
Dictionary of every field: the SAS name used in the code (`field`), the descriptive name used in the output
files (`name`), a French label (`label`) and the unit. Not versioned. Every new output column must be added here
and get a unit (`nombre`, `code`, … when it is not a measure). Tests check the raw file fields, that every field
has a unit, and that the table at the end of `outputs/README.md` is a copy of this file (copy the rows after a
change).

## Layouts (`../layouts/`)

Positions of the fields in the raw fixed-width files, one file per dataset and record type
(`taille_header.csv`, `taille_detail.csv`, `poids_header.csv`, `poids_detail.csv`), versioned the same way:

| Column | Meaning |
|---|---|
| `field` | SAS field name |
| `start`, `end` | first and last column (character positions) |
| `type`, `decimals` | integer / double / character; implied decimals (SAS `w.d`: only when the value has no decimal point) |
| `sas_read` | FALSE for a field present in the file but never read by SAS (kept for checks) |
| `note` | meaning, spec reference |

`check_layout(path, dataset, year)` checks a raw file against the layouts of a year (used to build the layouts
of older years).
