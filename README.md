# ProCCM Côte d'Ivoire: controlled interrupted time series (Stata code)

Stata code for the analysis in:

> Sandie AB, Togola B, Mamadou S, Guindo L, Ouattara AF, Keita Y, Yapi R, Spears T, Koffi-Kouakou JdA, Cisse AB, Rusangwa C, Beckerman J, Treleaven E, Cousens S, Amon Akissi Tanoh M, Johnson A. *Improving health service utilization through proactive community case management in Côte d'Ivoire: a controlled interrupted time series analysis.* Submitted to BMJ Global Health, 2026. Preprint (medRxiv): [https://doi.org/10.64898/2026.11.26.26369076](https://doi.org/10.64898/2026.11.26.26369076)

The study compares Madinani, the district where Proactive Community Case Management (ProCCM) was launched in December 2022, with 20 comparison districts matched on their pre-intervention trajectory. It uses monthly DHIS-2 data from January 2019 to December 2024. Effects are estimated with multilevel negative binomial models (`menbreg`, district random intercept, log denominator as offset) and reported as ratios of rate ratios.

## Data

**No data are included in this repository.** The analysis uses aggregated, anonymised routine data from the District Health Information System (DHIS-2) of the Ministry of Health, Public Hygiene and Universal Health Coverage of Côte d'Ivoire. The data can be obtained from the corresponding author with the approval of the Director of the Health Information System of the Ministry of Health.

The code expects these input files in the working folder:

| File | Content |
| --- | --- |
| `facility_month.dta` | Facility-month counts for each outcome (facility route) |
| `population_data.dta` | District-year denominators |
| `community_district.dta` | Community case management counts, district-month |
| `all_outcomes_panel.dta` | District-month panel, if starting from an existing panel (panel route) |

## Requirements

Stata 19 (the manuscript reports version 19.5). Only built-in commands are used, including `menbreg` and `mi`; no user-written packages are needed.

## How to run

Put the do-files and the input data in one folder, then either `cd` to that folder or set `global proccm_dir "/path/to/folder"`. Run `proccm_preflight.do` first: it checks that the folder, code version and data are consistent, and stops with an explanation if not.

| Route | Master file | What it does |
| --- | --- | --- |
| Facility route (as in the paper) | `proccm_run_facility.do` | Builds the district panels from facility data (diagnostics, imputation, community data), then runs every analysis on the full panel and on the consistently reporting facilities |
| Re-run the analysis | `proccm_run_analysis_only.do` | Skips panel building and repeats the analyses on panels that already exist |
| Panel route | `proccm_run_all.do` | Runs the analyses from an existing district panel, without imputation |

The k-sensitivity analysis fits many models and is slow; set `do_ksens = 0` in `proccm_00_setup.do` for a fast first pass.

## Files

| File | Purpose |
| --- | --- |
| `proccm_00_setup.do` | Settings and outcome table, read by every other file |
| `proccm_tools.do` | Shared programs for denominators and model fitting |
| `proccm_preflight.do` | Checks folder, code version and data before a run |
| `proccm_F0_setup.do` | Facility-level settings |
| `proccm_F1_facility_diagnostics.do` | Facility-level missingness and outlier flags |
| `proccm_F1a_check_duplicates.do` | Diagnostic for duplicate facility records |
| `proccm_F2_impute_aggregate.do` | Multiple imputation (predictive mean matching, 20 imputations) and aggregation to district-month |
| `proccm_F3_mi_cits.do` | Controlled interrupted time series across imputations, pooled with Rubin's rules |
| `proccm_F4_add_community.do` | Adds community data and builds the combined facility and community outcomes |
| `proccm_01_prepare_match.do` | Panel preparation and selection of the 20 matched comparison districts |
| `proccm_02_analyses.do` | Primary, secondary and sensitivity analyses; district ranking |
| `proccm_03_supplementary.do` | Supplementary checks, including the per-outcome pre-intervention trend test |
| `proccm_04_export_tables.do` | Collects all results tables into one workbook |
| `proccm_05_ksensitivity.do` | Sensitivity to the number of comparison districts (k = 5 to 101) |
| `proccm_06_community.do` | Community-only outcomes |
| `proccm_07_descriptives.do` | Descriptive table and distributions |
| `proccm_08_manuscript_tables.do` | Formats the manuscript tables |
| `proccm_09_compare_panels.do` | Completeness sensitivity: full panel against consistently reporting facilities |
| `proccm_11_random_slopes.do` | Sensitivity analysis with district-specific random slopes |
| `proccm_13_pretrend_madinani_vs_all.do` | Pre-intervention trend, Madinani against all eligible districts |
| `proccm_14_pretrend_madinani_vs_matched.do` | Pre-intervention trend, Madinani against the matched districts |
| `proccm_15_boxplots_S2_S6.do` | Box plots of rates before and after launch |
| `proccm_16_sensitivity_figures.do` | Sensitivity figures (number of comparison districts; specifications; completeness) |

## Manuscript outputs

| Output | Produced by |
| --- | --- |
| Table 1 | `proccm_07_descriptives.do`, formatted by `proccm_08_manuscript_tables.do` |
| Table 2 | `proccm_F3_mi_cits.do` (pooled estimates), formatted by `proccm_08_manuscript_tables.do` |
| Table 3 | `proccm_02_analyses.do` (district ranking) |
| Figure 1 | `proccm_14_pretrend_madinani_vs_matched.do` |
| Figure 2 | `proccm_05_ksensitivity.do` and `proccm_16_sensitivity_figures.do` |
| Supplementary Figure S1 | `proccm_13_pretrend_madinani_vs_all.do` |
| Supplementary Figures S2–S6 | `proccm_15_boxplots_S2_S6.do` |
| Supplementary Figures S15–S16 | `proccm_16_sensitivity_figures.do` |
| Supplementary Table S17 | `proccm_11_random_slopes.do` |
| Supplementary Table S18 | `proccm_03_supplementary.do` (pre-intervention trend test) |

## Licence

Code released under the MIT licence (see `LICENSE`).

## Contact

Arsène Brunelle Sandie, Muso Health, Abidjan, Côte d'Ivoire.
