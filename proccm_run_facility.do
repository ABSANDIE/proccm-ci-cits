*==============================================================================*
* ProCCM Côte d'Ivoire — MASTER FOR THE FACILITY-LEVEL ROUTE
*
* Builds the district panels from the disaggregated facility data, adds the
* community data, then runs the whole analysis on each of the two panels.
*
*     do proccm_run_facility.do
*
* STOP AND READ after the F1 block the first time you run this. If the outlier
* rule is flagging much more than 1-2% of facility-months, or if missingness
* steps at the launch line in one arm only, change the settings in F0 before
* letting F2 replace anything.
*==============================================================================*

version 19
clear all
set more off

capture log close _all
log using "proccm_facility_log.smcl", replace name(pfac)

di as res _n(2) "Started " c(current_date) " " c(current_time)

*------------------------------------------------------------------------------
* Build once
*------------------------------------------------------------------------------
do proccm_00_setup.do
do proccm_F0_setup.do

* Report the estimates pooled over imputations wherever F3 has produced them.
* Set explicitly, because a run_all in the same session would have turned it off.
global use_mi 1

do proccm_F1_facility_diagnostics.do
do proccm_F2_impute_aggregate.do
do proccm_F4_add_community.do

*------------------------------------------------------------------------------
* Analyse each panel in turn
*
* "full" is the primary analysis: every facility, gaps and extreme values
* imputed. "nc" is the sensitivity analysis: only facilities that reported at
* least $nc_minpct% of their months with no gap over $nc_maxgap, so almost
* nothing is imputed. Agreement between them is the argument that the
* imputation is not driving the result.
*------------------------------------------------------------------------------
foreach samp in full nc {

    di as res _n(2) "{hline 78}"
    di as res "ANALYSING THE `=upper("`samp'")' PANEL"
    di as res "{hline 78}"

    global data    "all_outcomes_panel_`samp'.dta"
    global data2   ""                      // community is inside the panel now
    global mi_samp "`samp'"                // which stacked panel F3 pools
    global outdir "output_`samp'"
    capture mkdir "$outdir"

    * File 08 prefers results_primary_mi.dta when it exists. Left in place from
    * the previous pass it would be silently reused here, and the nearly-complete
    * table would carry the full panel's pooled estimates. Removed rather than
    * trusted.
    capture erase "results_primary_mi.dta"

    do proccm_01_prepare_match.do
    do proccm_07_descriptives.do
    do proccm_02_analyses.do
    if $do_ksens == 0  do proccm_05_ksensitivity.do
    do proccm_03_supplementary.do
    do proccm_06_community.do

    * Pooled estimates. Needs the matched set file 01 has just fixed, and must
    * come BEFORE file 08, which picks up the pooled numbers when they exist.
    do proccm_F3_mi_cits.do

    do proccm_08_manuscript_tables.do
    do proccm_04_export_tables.do

    * Keep the per-panel results from being overwritten by the next pass. File 09
    * reads these copies, so a missing one there means the pass above failed
    * rather than that the comparison is unavailable.
    foreach f in results_primary results_primary_mi results_rank              ///
                 results_descriptive_wide results_supp results_community      ///
                 results_sens results_spec_wide results_ksens                 ///
                 ms_table1 ms_table2 matched_controls analysis_panel {
        capture copy "`f'.dta" "`f'_`samp'.dta", replace
    }
}

*------------------------------------------------------------------------------
* The comparisons that need both passes
*
* The completeness sensitivity is the full panel against the nearly-complete
* one, and it can only be assembled once both have run. So can the comparison
* between the averaged-panel intervals and the intervals pooled over
* imputations.
*------------------------------------------------------------------------------
do proccm_09_compare_panels.do

di as res _n(2) "Finished " c(current_date) " " c(current_time)
log close pfac
capture translate "proccm_facility_log.smcl" "proccm_facility_log.txt", replace
