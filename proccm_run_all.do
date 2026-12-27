*==============================================================================*
* ProCCM Côte d'Ivoire — MASTER
*
* Runs the whole analysis from the panel to the tables and figures.
*
*   cd to the folder holding all_outcomes_panel.dta and these files, then:
*       do proccm_run_all.do
*
* Expect this to take a while: thirteen outcomes, and the k-sensitivity fits a
* multilevel negative binomial once per (outcome, matching rule, k). Set
* do_ksens = 0 in file 00 for a fast first pass.
*==============================================================================*

version 19
clear all
set more off

capture log close _all
log using "proccm_full_log.smcl", replace name(proccm)

di as res _n(2) "ProCCM analysis started " c(current_date) " " c(current_time)

do proccm_00_setup.do

* F0 sets no data path this route uses; it is loaded for the community variable
* names, so that file 01 can check that <x>_fac_com really is <x> + <x>_com.
do proccm_F0_setup.do

* There are no imputations on this route, so file 08 must not go looking for
* pooled estimates left behind by a facility-route run.
global use_mi 0

do proccm_01_prepare_match.do
do proccm_07_descriptives.do
do proccm_02_analyses.do
do proccm_03_supplementary.do
do proccm_06_community.do
do proccm_08_manuscript_tables.do
do proccm_04_export_tables.do

di as res _n(2) "ProCCM analysis finished " c(current_date) " " c(current_time)

log close proccm

* A plain-text copy of the log, easier to search and to send round.
capture translate "proccm_full_log.smcl" "proccm_full_log.txt", replace
