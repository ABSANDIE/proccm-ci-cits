*==============================================================================*
* ProCCM Côte d'Ivoire — RE-RUN THE ANALYSIS ON PANELS THAT ALREADY EXIST
*
* Use this when the panels are sound but the analysis files have changed. It
* skips F1, F2 and F4 — the slow part, and the part that was correct in the last
* run — and repeats everything downstream of them.
*
* It needs these four files in the working directory, exactly as F2 and F4 left
* them:
*     all_outcomes_panel_full.dta    all_outcomes_panel_nc.dta
*     district_mi_full.dta           district_mi_nc.dta
*
* If any of them is missing, or if you have changed anything in F0 that affects
* how they are built — the outlier rule, the completeness rule, M, the duplicate
* rule, com_missing — run proccm_run_facility.do instead. This file cannot
* rebuild them and will refuse to pretend otherwise.
*
*     do proccm_run_analysis_only.do
*==============================================================================*

version 19
clear all
set more off

capture log close _all
log using "proccm_analysis_log.smcl", replace name(pana)

di as res _n(2) "Started " c(current_date) " " c(current_time)

do proccm_00_setup.do
do proccm_F0_setup.do
global use_mi 1

*------------------------------------------------------------------------------
* The panels must already be there
*------------------------------------------------------------------------------
local missing ""
foreach f in all_outcomes_panel_full all_outcomes_panel_nc                      ///
             district_mi_full district_mi_nc {
    capture confirm file "`f'.dta"
    if _rc local missing "`missing' `f'.dta"
}
if "`missing'" != "" {
    di as err _n "{hline 78}"
    di as err "These panels are not in the working directory:"
    di as err " `missing'"
    di as err ""
    di as err "This file only re-runs the analysis. To build the panels run"
    di as err "    do proccm_run_facility.do"
    di as err "{hline 78}"
    log close pana
    exit 601
}

*------------------------------------------------------------------------------
* Both passes
*------------------------------------------------------------------------------
foreach samp in full nc {

    di as res _n(2) "{hline 78}"
    di as res "ANALYSING THE `=upper("`samp'")' PANEL"
    di as res "{hline 78}"

    global data    "all_outcomes_panel_`samp'.dta"
    global data2   ""
    global mi_samp "`samp'"
    global outdir  "output_`samp'"
    capture mkdir "$outdir"

    capture erase "results_primary_mi.dta"

    do proccm_01_prepare_match.do
    do proccm_07_descriptives.do
    do proccm_02_analyses.do
    if $do_ksens == 0  do proccm_05_ksensitivity.do
    do proccm_03_supplementary.do
    do proccm_06_community.do
    do proccm_F3_mi_cits.do
    do proccm_08_manuscript_tables.do
    do proccm_04_export_tables.do

    foreach f in results_primary results_primary_mi results_rank              ///
                 results_descriptive_wide results_supp results_community      ///
                 results_sens results_spec_wide results_ksens                 ///
                 ms_table1 ms_table2 matched_controls analysis_panel {
        capture copy "`f'.dta" "`f'_`samp'.dta", replace
    }
}

do proccm_09_compare_panels.do

di as res _n(2) "Finished " c(current_date) " " c(current_time)
log close pana
capture translate "proccm_analysis_log.smcl" "proccm_analysis_log.txt", replace
