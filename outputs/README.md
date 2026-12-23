# peq outputs

What `main.R` writes, one folder per year: `outputs/<year>/`. Every file is rewritten at each run of that year.
The design and the choices behind each table are in `DESIGN.md`.

## Format

- Plain CSV: comma separator, decimal point, text in double quotes, **empty cell = missing value**.
- Numbers are written at full precision (not rounded); round when presenting.
- Column names are the **descriptive names** of `params/field_names.csv`; the French label and **unit** of
  every column are in the table at the end (**Columns and units**). The check files keep the SAS names:
  `corrections_applied.csv`, `exclusions_applied.csv`, `controle_zones.csv` and `check_layout_*.csv`.
- Positions in decimal degrees, longitudes **negative** (west).
- Species (`code_esp`): 1 = pétoncle géant (giant scallop), 2 = pétoncle d'Islande (Iceland scallop).
- Each table has one row per group of its grouping columns. A group with no data has no row.
- Columns grouped as zone, gisement, etc. hold the values **after** the rules of `params/` (e.g. 16A → 16A1).

## Files by step

| File | One row per | SAS equivalent |
|---|---|---|
| **Checks** | | |
| `manifest.yml` | the run (not a table): raw files, code version, parameters, outputs, see below | none |
| `corrections_applied.csv` | raw record changed by `years/<year>/corrections.csv` | none (SAS `if … then` lines) |
| `exclusions_applied.csv` | length or muscle weight line, tow or port sample left out by `years/<year>/exclusions.csv` | none |
| `check_layout_*.csv` | problem, or field, of a raw file; written once by `start_year()`, not by `main.R` | none |
| `controle_zones.csv` | tow whose zone differs from the zone of its quad (empty = all agree) | step 3 part A print |
| **Step 1: catch per unit effort (CPUE), at-sea sampling** | | |
| `cpue_tows.csv` | tow (every header of the at-sea file) | `Peq<year>s__u_SE.trait.dbf` |
| `cpue_zone.csv` | zone | step 1 listing |
| `cpue_zone_esp.csv` | zone × species | step 1 listing |
| `cpue_zone_nbpc_esp.csv` | zone × boat × species | step 1 listing |
| `cpue_zone_nbpc_mois_esp.csv` | zone × boat × month × species | step 1 listing |
| `cpue_zone_gisement_esp.csv` | zone × gisement × species | step 1 listing |
| `carte_jour.csv` | boat × zone × day | `_m_SE_.tot.out` (AXUM) |
| `carte_zone.csv` | zone | `_m_u_SE_.zon.out` |
| `carte_mois.csv` | boat × zone × month × species | `_m_u_SE_.mois.out` |
| **Step 2: proportion of the two species in the samples** | | |
| `especes_mois.csv` | zone × month × species | step 2 listing |
| `especes_quad.csv` | zone × month × quad × species | step 2 listing |
| `especes_gisement.csv` | zone × gisement × month × species | step 2 listing |
| **Step 3: sizes, dead and pre-recruits (not weighted by the landings)** | | |
| `tailles_zone.csv` | species × zone | step 3 listing |
| `tailles_zone_mois.csv` | species × zone × month | step 3 listing |
| `tailles_zone_nbpc_mois.csv` | species × zone × boat × month | step 3 listing |
| `tailles_gisement.csv` | species × gisement | step 3 listing |
| `tailles_gisement_mois.csv` | species × gisement × month | step 3 listing |
| `tailles_freq.csv` | species × zone × month × size class | SAS `frq` (before weighting) |
| `mortalite_zone.csv` | species × zone | step 3 listing |
| `mortalite_zone_nbpc_mois.csv` | species × zone × boat × month | step 3 listing |
| `mortalite_gisement.csv` | species × gisement | step 3 listing |
| `mortalite_trait.csv` | species × tow | step 3 listing |
| **Step 3: landings used for the weighting** | | |
| `debarquements.csv` | landing (zone × month, and zone × gisement × month) with the sample it weights | `deb_mois` typed in `data pond2` / `pondgis` |
| `ponderation_zone.csv` | species × zone × size class | `Peq<year>__t.out` |
| `ponderation_gisement.csv` | species × zone × gisement × size class | `Freq_gis_<year>(t).xlsx` |
| `ponderation_facteurs.csv` | sample (zone × month, or zone × gisement × month) × species | none (typed in SAS) |
| **Step 4: port sampling (muscle weights)** | | |
| `poids_echantillon.csv` | port sample (header fields, muscles, mean weight, muscles per 500 g) | step 4 header print + per-sample table |
| `poids_esp.csv`, `poids_zone.csv`, `poids_zone_mois.csv`, `poids_zone_quad_echantillon.csv` | species (× zone × month, or × zone × quad × sample) | step 4 `proc means` |
| `poids_port_zone.csv` | species × port × zone | step 4 `proc freq` port × zone |
| `poids_freq.csv` | zone × species × weight class | `Freq_poids_<year>.out` |
| `poids_debarquements.csv` | landing (zone × gisement × month) with the port sample it weights | `deb_mois` typed in step 4 `data deb` |
| `poids_ponderation_facteurs.csv` | zone × sample month × species | step 4 "nombre" by zone, species, month |
| `poids_ponderation_zone.csv` | zone × species | step 4 mean weight, muscles per 454 g / 500 g |
| `poids_ponderation_classe.csv` | zone × species × weight class | `Data_N_m_pds(p).xls` |

Every step of the SAS processing is produced.

## Checks

### `manifest.yml`
Written last (section 16 of `main.R`): what produced the files of the folder, to trace them later or compare two
machines. Not a table (YAML, readable as text). `run` (year, start and end time, user, machine, R version);
`git` (commit and branch of the code; `uncommitted` lists files changed since that commit: then the commit alone
does not say which code ran); `config` (data folders, encoding, constants); `sources` (each file of
`sources.yml`, its status and the sha256 of the file read); `project_files` (sha256 of every file of `layouts/`,
`params/`, `years/<year>/`); `packages` (`renv.lock` sha256, package and geodesic library versions); `outputs`
(each file of the folder: sha256, size, `written_by_this_run`). A file not written by the run (left by an older
run) gives a warning: delete it if it is no longer produced.

### `corrections_applied.csv`
One row per raw record changed by a correction. Empty file: no correction that year.
`correction` (line of `years/<year>/corrections.csv`), `dataset` (`taille` = at-sea file, `poids` = port file),
`line` (line in the raw file), `nbpc`, `no_ech`, `trait` (record key), `field` (field corrected), `old_value`,
`new_value`, `reason`, `author`.

### `exclusions_applied.csv`
One row per detail line (length class or muscle weight class), or per tow or port sample, left out of the run. Empty
file: nothing left out.
`exclusion` (line of `years/<year>/exclusions.csv`), `dataset`, `record` (`detail` = one line; `header` = a tow or sample
with all its lines), `file` and `line` (raw file and line in it), `nbpc`, `no_ech`, `trait`, `date_header` (from the
header), `n_detail` (`header`: number of detail lines left out with it), then the fields of the line
itself (`detail`: `date`, `esp`, `taille`, `nb_vif`, `nb_mort`… or `poids`…), `reason`, `author`.

### `check_layout_<dataset>_problems.csv` and `_summary.csv`
Check of a raw file against the layouts, written by `start_year()`. `file` = name of the raw file.
- `_problems.csv`, one row per type of problem: `check`, `record` (header or detail), `field`, `n` (number of lines),
  `examples` (first 3 lines). Only the column names: no problem (the file name is then in `_summary.csv`).
- `_summary.csv`, one row per field, to judge whether the values make sense: `cols` (positions), `type`, `n` (number of
  records), `n_missing`, `values` (range, or most frequent values).

### `controle_zones.csv`
Tows whose `zone` is not the zone expected from their quad (`z_journ`, `params/zone_journ_rules.csv`).
The run only warns: check the tow (wrong zone or wrong quad) and fix it with a correction if needed.
Columns: `line` (raw file), `nbpc`, `no_ech`, `jour`, `mois`, `an`, `trait`, `zone`, `quad`, `z_journ`,
`z_journ_rule` (rule used).

## Step 1: CPUE

### `cpue_tows.csv`
Every tow of the at-sea file, including those left out of the tables: see `utilisation_estimation`
(`all` = every table; `species` = tables by species only, not the zone total; `none` = no table, e.g. the
second species sample of a tow already counted). Gives the tow's date, zone, quad (`fond`), gisement, species,
positions, depth, duration, dredge width, speed, retained `distance` (`validation_positions`: `OK` = from the
positions, `Pos?` = positions inconsistent with the speed, distance from speed × duration), catch weight
(`pds_cap`, `type_pds_cap` C/M), catch in shell (`pds_cap_coquille`), muscle (`pds_muscle` = shell / 8.3),
`effort` (h × m) and `pue` (kg muscle / h m). `regle_*` columns give the rule of `params/` used.

### `cpue_zone*.csv` (5 tables)
Same columns in all five, after the grouping columns:

| Column | Meaning | Unit |
|---|---|---|
| `n_traits` | tows in the group | |
| `pds_muscle` | total muscle weight caught | kg |
| `duree_totale` | total tow duration | h |
| `larg_engin_moy` | mean dredge width | m |
| `distance_totale` | total distance towed | m |
| `pue1` | old CPUE: `pds_muscle / (duree_totale × larg_engin_moy)` | kg / h m |
| `biomasse` | muscle weight per area dredged | g / m² |
| `effort` | total effort (h × m) | h m |
| `capt_h` | muscle caught per hour | kg / h |
| `pue` | **CPUE**: mean muscle / mean effort (ratio estimator) | kg / h m |
| `var_pue`, `et_pue` | variance and standard error of `pue` | |
| `ic_inf`, `ic_sup` | 95 % confidence interval of `pue` (± 1.96 `et_pue`) | kg / h m |
| `n_pue` | tows with a CPUE | |

A group of one tow has no variance (empty cells). `cpue_zone.csv` mixes the species and leaves out the
tows marked `species`.

### `carte_*.csv` (map positions)
Mean **start** position of the tows (`lon_moy`, `lat_moy`), tows marked `none` left out.
- `carte_jour.csv`: by boat, zone and day.
- `carte_zone.csv`: by zone, with the `pue` of `cpue_zone.csv`.
- `carte_mois.csv`: by boat, zone and month, one row per species with the `pue` of `cpue_zone_nbpc_mois_esp.csv`.

## Step 2: species proportions (`especes_*.csv`)
Only the zones that have a step 2 length-weight relation in `params/length_weight.csv` (2025: 19A, 20A, 20F).
The muscle weight of each measured scallop is estimated from its length, then summed.

| Column | Meaning | Unit |
|---|---|---|
| `n_enregistrements` | length records (size classes) | |
| `nb_vivants` | live scallops | |
| `pds_muscle_total` | estimated muscle weight of the live scallops | g |
| `prop_nombre` | share of the species in number, within the group (other columns equal) | 0–1 |
| `prop_poids` | share of the species in muscle weight, within the group | 0–1 |

## Step 3: sizes and mortality (`tailles_*.csv`, `mortalite_*.csv`)
All measured scallops of the at-sea samples, not weighted by the landings.

### `tailles_<grouping>.csv` (5 tables)
| Column | Meaning | Unit |
|---|---|---|
| `n_enregistrements` | length records | |
| `nb_vivants_mesures` | live scallops measured | |
| `taille_moy`, `taille_med` | mean and median length (weighted by the number of scallops) | mm |
| `taille_min`, `taille_max` | smallest and largest live scallop | mm |

### `tailles_freq.csv`
Number of live scallops (`nb_vivants`) of each length (`taille`, mm) by species, zone and month: the input of
the weighting by the landings.

### `mortalite_<grouping>.csv` (4 tables)
| Column | Meaning | Unit |
|---|---|---|
| `nb_vivants_total`, `nb_morts_total` | live and dead scallops (claquettes) | |
| `pourc_morts` | dead / (live + dead) × 100 | % |
| `nb_prerecrues` | live scallops under the commercial size (`params/prerecruit_rules.csv`) | |
| `nb_commerciaux` | live scallops of commercial size | |
| `pourc_prerecrues` | pre-recruits / (pre-recruits + commercial) × 100; empty when the zone has no commercial size | % |

`mortalite_trait.csv` is by tow (`no_trait`, with boat, day and month).

## Step 3: landings (`debarquements.csv`)
Monthly landings of `years/<year>/landings.csv` (from ZIFF: muscle weight by month of capture, zone and gisement
from the peq rules), and the sample each one weights. Two levels: `niveau = zone` (all zones) and
`niveau = gisement` (zones of `params/gisement_weighting.csv`, e.g. 19A, 20A).

| Column | Meaning | Unit |
|---|---|---|
| `niveau` | zone or gisement | |
| `zone`, `gisement`, `mois` | the landing (`gisement` empty at zone level) | |
| `pds_muscle_debarque` | muscle landed | kg |
| `statut` | `sampled` (that month has samples), `pooled` (counted with another sample), `excluded` (not weighted), `zone not sampled` (no sample in the zone this year) | |
| `gisement_echantillon`, `mois_echantillon` | sample the landing is counted with | |
| `note` | why (from `years/<year>/pooling.csv`) | |

Pooling and exclusions are chosen in `years/<year>/pooling.csv`. Landings of a zone with samples must be sampled,
pooled or excluded (the run stops otherwise); zones without samples are only listed in a warning.

## Step 3: size frequencies weighted by the landings (`ponderation_*.csv`)
Number of scallops **landed** by size class: the live scallops measured in each sample are raised to the landings
assigned to that sample (`debarquements.csv`). The muscle weight of each measured scallop comes from the step 3
length-weight relation of its zone and species (`params/length_weight.csv`). The landings (both species together in
ZIFF) are split between the species as the sample is, by muscle weight; landings declared as Iceland scallop in ZIFF
(code 617) go to that species only.

- `ponderation_zone.csv`, `ponderation_gisement.csv`: `n_annee`, number of scallops landed in the size class
  (`taille`, mm), summed over the months. The gisement table covers the zones of `params/gisement_weighting.csv`.
- `ponderation_facteurs.csv`, one row per sample and species:

| Column | Meaning | Unit |
|---|---|---|
| `niveau`, `zone`, `gisement`, `mois` | the sample (month of the sample, after pooling) | |
| `nb_vivants` | live scallops measured | |
| `pds_muscle_echantillon` | their muscle weight (length-weight relation) | kg |
| `pds_muscle_echantillon_total` | muscle weight of the whole sample (both species) | kg |
| `prop_poids` | share of the species in the sample, by muscle weight | 0–1 |
| `deb_mois` | landings assigned to the sample (both species) | kg |
| `deb_esp` | landings of the species: `deb_mois × prop_poids` (+ ZIFF 617 for Iceland scallop) | kg |
| `facteur` | number landed per scallop measured: `deb_mois / pds_muscle_echantillon_total` (+ 617 part) | |

## Step 4: port sampling (`poids_*.csv`)
Muscle weights measured at the port, one species per sample. Zones from `params/zone_rules.csv` (as the at-sea
samples), port names from `params/code_lists.csv`. Muscle weights are in g.

- `poids_echantillon.csv`: one row per sample with its header fields (boat, date, port and `port_nom`, district,
  zone, quad, species, landed weight `pds_debarque` (kg, shell or muscle as `type_pds_debarque`), categories) and `nb_muscles`,
  `pds_muscle_moy`, `pds_muscle_min`, `pds_muscle_max`, `nb_par_500g`. Replaces the SAS header listing.
- `poids_<grouping>.csv`: `nb_muscles` (measured), `pds_muscle_moy`, `pds_muscle_min`, `pds_muscle_max`,
  `pds_muscles_mesures` (total, g).
- `poids_port_zone.csv`: muscles measured (`nb_indiv`) by species, port and zone.
- `poids_freq.csv`: muscles (`nb_indiv`) of each weight class (`pds`, g) by zone and species, and `pourcentage`
  within the zone and species.
- `poids_debarquements.csv`: as `debarquements.csv`, for the port samples (`port` rows of `pooling.csv`).

Weighted by the landings (`poids_ponderation_*.csv`): the landings of each zone and sample month are split between
the species (`methode_especes`, from `params/port_species_rules.csv`: `at_sea` = species share of the at-sea
samples, `port_sample` = all to the species sampled at port), then the number landed is the landings of the
species divided by the mean muscle weight of the port sample.

| Column | Meaning | Unit |
|---|---|---|
| `deb_esp` | landings of the species | kg |
| `nb_muscles`, `pds_muscle_moy` | muscles measured in the port sample, their mean weight | g |
| `n_debarques` | scallops landed: `deb_esp × 1000 / pds_muscle_moy` | |
| `facteur` | scallops landed per muscle measured | |
| `nb_par_454g`, `nb_par_500g` | muscles per 454 g (1 lb) and per 500 g, from the mean weight landed | |
| `n_annee` | (`poids_ponderation_classe.csv`) scallops landed in the weight class, summed over the months | |

Landings of a species with no port sample in its zone and month are not weighted (warning; empty
`n_debarques` in `poids_ponderation_facteurs.csv`).

## Columns and units
Every column of the output files, with its French label and unit, copied from `params/field_names.csv` (a test
checks that this table and the CSV agree: after a change to the CSV, copy its rows here). The table also lists
the fields of the raw files, which may not all be in an output. The two check files keep the SAS names (see
**Checks**).

Units that are not measures: `nombre` = a count; `code` = a code (zone, species, port, …; see the label);
`n° de …` = an identifier; `texte` = free text; `proportion (0–1)` = a share, not a percentage.
**`non précisé`** = the unit is not given in the official file spec (`Format des fichiers.doc`) and could not be
deduced from the values: `prof` only. The port weights (`pds_debarque`, `pds_cat`, `pds_ech`) are not in the spec
either; their unit (kg) was deduced from the data (see `DESIGN.md`, Glossary).

| Column | Label | Unit |
|---|---|---|
| `id_entete` | Numéro séquentiel de l'en-tête dans le fichier brut (ajouté par peq) | n° séquentiel |
| `ligne` | Numéro de ligne dans le fichier brut (ajouté par peq) | n° de ligne |
| `type_enregistrement` | Type de ligne (1 = en-tête; 2 = fréquence) | code |
| `nbpc` | Code de bateau | code |
| `district` | District de débarquement | code |
| `jour` | Jour d'échantillonnage | jour du mois (1–31) |
| `mois` | Mois d'échantillonnage | mois (1–12) |
| `annee` | Année d'échantillonnage (2 chiffres dans le fichier) | année |
| `date` | Date d'échantillonnage (jj/mm/aa) | date (aaaa-mm-jj) |
| `zone` | Zone de pêche | code |
| `fond` | Fond de pêche | code |
| `frac_ech` | Fraction échantillonnée | fraction (0–1) |
| `nb_traits` | Nombre total de traits | nombre |
| `lat_deb_deg` | Latitude début - degrés | degré |
| `lat_deb_min` | Latitude début - minutes | minute |
| `lon_deb_deg` | Longitude début - degrés (ouest) | degré |
| `lon_deb_min` | Longitude début - minutes | minute |
| `lat_fin_deg` | Latitude finale - degrés | degré |
| `lat_fin_min` | Latitude finale - minutes | minute |
| `lon_fin_deg` | Longitude finale - degrés (ouest) | degré |
| `lon_fin_min` | Longitude finale - minutes | minute |
| `duree` | Durée du trait | minute (présumé) |
| `comment` | Commentaires | texte |
| `code_esp` | Code de l'espèce (1 = pétoncle géant; 2 = pétoncle d'Islande) | code |
| `no_drp` | No échantillonnage DRP | n° d'échantillon |
| `larg_engin` | Largeur de l'engin | m |
| `pds_debarque` | Poids total débarqué | kg |
| `type_pds_debarque` | Type de poids débarqué (C = coquille; M = muscle) | code |
| `no_trait` | Numéro de trait | n° de trait |
| `pds_cap` | Poids de capture du trait | kg |
| `type_pds_cap` | Type de poids de capture (C = coquille; M = muscle) | code |
| `prof` | Profondeur | non précisé |
| `vitesse` | Vitesse | noeud |
| `taille` | Classe de taille | mm |
| `nb_vivants` | Nombre de pétoncles vivants | nombre |
| `nb_morts` | Nombre de pétoncles morts | nombre |
| `port` | Localité de débarquement | code |
| `engin` | Engin | code |
| `nb_cat` | Nombre de catégories | nombre |
| `cat_ech` | Catégorie échantillonnée | n° de catégorie |
| `pds_cat` | Poids de la catégorie | kg |
| `type_pds_cat` | Type de poids de la catégorie (C = coquille; M = muscle) | code |
| `pds_ech` | Poids échantillonné (en coquille selon les valeurs) | kg |
| `type_ech` | Type de mesure (P = poids; T = taille) | code |
| `pds` | Classe de poids du muscle | g |
| `nb_indiv` | Nombre d'individus | nombre |
| `lat_deb` | Latitude début (degrés décimaux; SAS latd) | degré |
| `lon_deb` | Longitude début (degrés décimaux; négative = ouest; SAS longd) | degré |
| `lat_fin` | Latitude finale (degrés décimaux) | degré |
| `lon_fin` | Longitude finale (degrés décimaux; négative = ouest) | degré |
| `regle_zone` | Règle de params/zone_rules.csv appliquée (order) | n° de règle |
| `gisement` | Gisement | code |
| `regle_gisement` | Règle de params/gisement_rules.csv appliquée (order) | n° de règle |
| `dist_vitesse` | Distance du trait selon vitesse et durée | m |
| `dist_positions` | Distance du trait entre les positions début et fin (ellipsoïde WGS84) | m |
| `distance` | Distance du trait retenue (positions si cohérentes avec la vitesse; sinon vitesse) | m |
| `validation_positions` | Positions utilisées (OK) ou rejetées (Pos?) | code |
| `regle_esp` | Règle de params/esp_rules.csv appliquée (order) | n° de règle |
| `utilisation_estimation` | Tableaux où le trait est utilisé (all = tous; species = par espèce seulement; none = aucun) | code |
| `regle_utilisation` | Règle de params/estimate_use_rules.csv appliquée (order) | n° de règle |
| `pds_cap_coquille` | Poids de capture du trait en coquille | kg |
| `pds_muscle` | Poids de muscle (capture) | kg |
| `duree_h` | Durée du trait | heure |
| `effort` | Effort de pêche (durée x largeur de l'engin) | h m |
| `pue` | PUE: poids de muscle par heure et mètre d'engin (ratio des moyennes pour un groupe) | kg / h m |
| `n_traits` | Nombre de traits | nombre |
| `duree_totale` | Durée totale des traits | heure |
| `larg_engin_moy` | Largeur moyenne des engins | m |
| `distance_totale` | Distance totale des traits | m |
| `pue1` | PUE (ancien calcul: pds_muscle / (duree_totale x larg_engin_moy)) | kg / h m |
| `biomasse` | Biomasse: poids de muscle par surface draguée | g / m2 |
| `capt_h` | Capture de muscle par heure | kg / h |
| `var_pue` | Variance de la PUE (variance d'un ratio) | (kg / h m)² |
| `et_pue` | Erreur-type de la PUE | kg / h m |
| `ic_inf` | Limite inférieure de l'intervalle de confiance de la PUE | kg / h m |
| `ic_sup` | Limite supérieure de l'intervalle de confiance de la PUE | kg / h m |
| `n_pue` | Nombre de traits avec une PUE | nombre |
| `lon_moy` | Longitude moyenne du début des traits (négative = ouest) | degré |
| `lat_moy` | Latitude moyenne du début des traits | degré |
| `pds_muscle_estime` | Poids de muscle d'un pétoncle selon la relation taille-poids (SAS poids; étape 2) | g |
| `pds_muscle_total` | Poids de muscle des pétoncles vivants (poids_est x nb_vif) | g |
| `n_enregistrements` | Nombre d'enregistrements de taille | nombre |
| `prop_nombre` | Proportion de l'espèce en nombre de pétoncles vivants dans le groupe | proportion (0–1) |
| `prop_poids` | Proportion de l'espèce en poids de muscle dans le groupe | proportion (0–1) |
| `zone_selon_fond` | Zone attendue selon le fond de pêche (SAS z_journ; étape 3) | code |
| `regle_zone_selon_fond` | Règle de params/zone_journ_rules.csv appliquée (order) | n° de règle |
| `taille_commerciale` | Taille commerciale (params/prerecruit_rules.csv) | mm |
| `regle_taille_commerciale` | Règle de params/prerecruit_rules.csv appliquée (order) | n° de règle |
| `classe_taille` | Classe de taille: pre = prérecrue (sous la taille commerciale); comm = commerciale (SAS gross) | code |
| `nb_vivants_mesures` | Nombre de pétoncles vivants mesurés | nombre |
| `taille_moy` | Taille moyenne des pétoncles vivants (pondérée par le nombre) | mm |
| `taille_med` | Taille médiane des pétoncles vivants (pondérée par le nombre) | mm |
| `taille_min` | Taille minimale des pétoncles vivants | mm |
| `taille_max` | Taille maximale des pétoncles vivants | mm |
| `nb_vivants_total` | Nombre de pétoncles vivants | nombre |
| `nb_morts_total` | Nombre de pétoncles morts (claquettes) | nombre |
| `pourc_morts` | Pourcentage de morts: morts / (vivants + morts) x 100 | % |
| `nb_prerecrues` | Nombre de prérecrues vivantes (sous la taille commerciale) | nombre |
| `nb_commerciaux` | Nombre de pétoncles vivants de taille commerciale | nombre |
| `pourc_prerecrues` | Pourcentage de prérecrues: prérecrues / (prérecrues + commerciaux) x 100 | % |
| `code_esp_ziff` | Code d'espèce ZIFF (612 = pétoncles; 617 = pétoncle d'Islande) | code |
| `pds_muscle_debarque` | Poids de muscle débarqué (ZIFF; date de capture) | kg |
| `n_enreg_ziff` | Nombre d'enregistrements ZIFF | nombre |
| `source` | Source des débarquements | texte |
| `niveau` | Niveau de pondération (zone; gisement) | code |
| `statut` | Utilisation du débarquement: sampled = mois échantillonné; pooled = regroupé avec un autre échantillon; excluded = exclu; zone not sampled = zone sans échantillon | code |
| `gisement_echantillon` | Gisement de l'échantillon qui représente le débarquement | code |
| `mois_echantillon` | Mois de l'échantillon qui représente le débarquement | mois (1–12) |
| `note` | Note (years/<année>/pooling.csv) | texte |
| `pds_muscle_echantillon` | Poids de muscle des pétoncles vivants mesurés de l'espèce (relation taille-poids de l'étape 3) | kg |
| `pds_muscle_echantillon_total` | Poids de muscle des pétoncles vivants mesurés (les deux espèces) | kg |
| `deb_mois` | Débarquements attribués à l'échantillon (toutes espèces) | kg |
| `deb_esp` | Débarquements attribués à l'espèce (deb_mois x prop_pds; + ZIFF 617 pour l'Islande) | kg |
| `facteur` | Facteur d'extrapolation: nombre débarqué par pétoncle mesuré | nombre débarqué / pétoncle mesuré |
| `n_annee` | Nombre de pétoncles débarqués dans la classe (de taille ou de poids du muscle; somme des mois) | nombre |
| `port_nom` | Nom de la localité de débarquement (params/code_lists.csv) | texte |
| `nb_muscles` | Nombre de muscles mesurés | nombre |
| `pds_muscle_moy` | Poids moyen du muscle | g |
| `pds_muscle_min` | Poids minimal du muscle | g |
| `pds_muscle_max` | Poids maximal du muscle | g |
| `pds_muscles_mesures` | Poids total des muscles mesurés | g |
| `nb_par_454g` | Nombre de muscles par 454 g (1 lb) | nombre / 454 g |
| `nb_par_500g` | Nombre de muscles par 500 g | nombre / 500 g |
| `methode_especes` | Répartition des débarquements entre les espèces (at_sea = part des échantillons en mer; port_sample = tout à l'espèce échantillonnée au quai) | code |
| `n_debarques` | Nombre de pétoncles débarqués (débarquements / poids moyen du muscle) | nombre |
| `pourcentage` | Pourcentage des muscles de la zone et de l'espèce | % |
