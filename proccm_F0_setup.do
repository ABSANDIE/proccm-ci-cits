*==============================================================================*
* ProCCM Côte d'Ivoire — F0. FACILITY-LEVEL SETTINGS
*
* Run AFTER proccm_00_setup.do. Adds the settings the facility-level files need
* and leaves everything else as it was.
*
*     do proccm_00_setup.do
*     do proccm_F0_setup.do
*     do proccm_F1_facility_diagnostics.do
*     do proccm_F2_impute_aggregate.do      <- writes the two district panels
*     do proccm_F3_mi_cits.do               <- CITS with Rubin's rules
*==============================================================================*

version 19
set more off

if "$k" == "" {
    di as err "Run proccm_00_setup.do first."
    exit 198
}

*------------------------------------------------------------------------------
* Data
*------------------------------------------------------------------------------
global fdata "facility_month.dta"      // <-- the disaggregated file
global popdata "population_data.dta" // district-YEAR denominators: the
                                       // facility file carries none, and these
                                       // are annual projections, so they merge
                                       // on district and year, not on month
global cdata "community_district.dta"  // community case management, already at
                                       // district-month level ("" if absent)

*------------------------------------------------------------------------------
* Community outcomes
*
* One line per condition:  <facility variable>  <community variable>  <combined>
* The facility variable is the name the aggregated panel uses; the combined
* variable is created by F4 as the sum of the two.
*------------------------------------------------------------------------------
global n_com = 3
global cm1 "malaria_posit_ACT      malaria_posit_ACT_com      malaria_posit_ACT_fac_com"
global cm2 "symp_trea_ORS_Zinc     symp_trea_ORS_Zinc_com     symp_trea_ORS_Zinc_fac_com"
global cm3 "pneumo_antibio_prescr  pneumo_antibio_prescr_com  pneumo_antibio_prescr_fac_com"

* What a missing community value means. "missing" is the safe default: the
* combined outcome is then missing for that district-month too, and the model
* drops it. "zero" asserts that no record means no community activity, which is
* true for districts with no programme and false for a district whose report
* simply did not arrive — the two are indistinguishable in the file, so this is
* a judgement, not a fact. F4 prints what each choice would cost.
global com_missing "missing"

*------------------------------------------------------------------------------
* Duplicate facility-months
*
* The facility file is expected to have one row per facility per month. If it
* has more, run proccm_F1a_check_duplicates.do to see which kind they are, then
* set this:
*
*   "drop"  exact duplicate rows, an export artefact — keep one of each
*   "sum"   sub-rows of the same facility (by service, unit or source) — add
*           them into the facility-month total
*   "first" keep the first row and discard the rest (use only if you know why)
*   "stop"  refuse to continue, which is the old behaviour
*
* "sum" is the right default for a district-level analysis: whatever the rows
* represent, their total is what the district receives. It is only the
* facility-level completeness and outlier rules that treat the merged rows as
* one site, which matters if the duplicated names are genuinely different
* facilities rather than sub-rows.
*------------------------------------------------------------------------------
global dup_rule "sum"

*------------------------------------------------------------------------------
* Outlier detection
*
* Robust within-facility rule on the log scale: deseasonalise, then compare each
* facility-month with that facility's own median, scaled by its median absolute
* deviation. Counts are skewed and facilities differ enormously in size, so a
* rule based on means and standard deviations would flag the large facilities
* and miss the small ones.
*------------------------------------------------------------------------------
global out_thresh  = 6      // robust z beyond this is an extreme outlier
global out_minobs  = 12     // months needed in a facility-period to apply the rule
global out_minval  = 10     // never flag a month whose count is below this:
                            // 0 -> 3 is not an outlier worth imputing

* A value must ALSO be this many times the facility's own median, or this
* fraction of it, before it is called an outlier. Two rules rather than one,
* because facility counts are heavy-tailed: in a small facility reporting 0, 1,
* 0, 2 the median absolute deviation is near zero, so the robust z explodes on
* ordinary variation and the z rule alone flags far too much. Requiring the
* value to be extreme on a scale anyone can interpret — five times the usual
* month, or a fifth of it — removes almost all of those while keeping the
* genuine errors.
*
* Set to 1 to switch this second condition off and use the z rule alone.
global out_ratio   = 5

* Period-specific detection: "all" computes the median and MAD separately in the
* pre- and post-intervention periods for EVERY facility; "intervention" does so
* only in Madinani.
*
* The default is "all", which goes beyond the intervention arm, deliberately. If
* the rule were period-specific only in the intervention arm, the two arms would
* be screened differently and a referee could argue that the screening itself
* produced the effect. Applying it symmetrically removes that objection and
* still does what matters: in Madinani the post-intervention surge is judged
* against the post-intervention period, so a genuine increase is not flagged as
* an outlier and imputed away.
global outlier_byperiod "all"

*------------------------------------------------------------------------------
* Completeness — defines the second, "nearly complete" dataset
*------------------------------------------------------------------------------
global nc_minpct   = 90     // % of months in the facility's active window
global nc_maxgap   = 3      // longest run of consecutive missing months allowed

*------------------------------------------------------------------------------
* Imputation
*------------------------------------------------------------------------------
global M      = 20          // number of imputations
global knn    = 5           // PMM donor pool
global miseed = 20260919

*------------------------------------------------------------------------------
* Facility-file variables, and what they are called in the district panel.
* Edit the right-hand names only if your district panel uses different ones.
*------------------------------------------------------------------------------
global n_fvar = 11

global fv1  "ind_1_cpn1_1st_trimester        ind_1_cpn1_1st_trimester"
global fv2  "pregnant_women_3rd_dose_IPT     pregnant_women_3rd_dose_IPT"
global fv3  "institutional_deliveries        institutional_deliveries"
global fv4  "total_number_new_FP_users       total_number_new_FP_users"
global fv5  "total_number_FP_users_old_new   total_number_FP_users_old_new"
global fv6  "cpon_72_hours_after_delivery    cpon_72_hours_after_delivery"
global fv7  "Total_consultations_general_pop consultations_general_pop"
global fv8  "total_under_5y_consultations    total_under_5y_consultations"
global fv9  "malaria_posit_under_5y_treat_ACT malaria_posit_ACT"
global fv10 "under_5y_diar_symp_trea_ORS_Zinc symp_trea_ORS_Zinc"
global fv11 "under_5y_pneumo_antibio_prescr  pneumo_antibio_prescr"

* The facility-size auxiliary used in every imputation model. It should be the
* variable most widely reported, so that it is available for facilities whose
* other columns are sparse.
global fsize "total_under_5y_consultations"

di as res _n "Facility settings loaded. M = $M, outlier threshold = $out_thresh MAD,"
di as res "nearly-complete rule = $nc_minpct% of months, no gap over $nc_maxgap."
