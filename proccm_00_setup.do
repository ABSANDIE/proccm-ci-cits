*==============================================================================*
* ProCCM Côte d'Ivoire — 00. SETTINGS AND OUTCOME TABLE
*
* Every other file reads its settings from here. Nothing in this file touches
* the data, so it is safe to run it again at any point in a session.
*
* Run order:
*     do proccm_00_setup.do
*     do proccm_01_prepare_match.do      <- builds the panel, picks the controls
*     do proccm_02_analyses.do           <- primary, secondary, sensitivity
*     do proccm_03_supplementary.do      <- per-outcome matching checks
*     do proccm_04_export_tables.do      <- one .xlsx with every results table
*
* or simply:  do proccm_run_all.do
*==============================================================================*

version 19
set more off

* Working folder: the folder that holds these do-files and the data panels.
* Either cd there before running, or set it once with
*     global proccm_dir "/path/to/proccm-ci-cits"
if `"$proccm_dir"' != "" cd `"$proccm_dir"'


*------------------------------------------------------------------------------
* Version stamp
*
* There are several folders on the Desktop with near-identical copies of this
* pipeline in them. Stata runs whichever proccm_00_setup.do its working
* directory happens to contain, and an old copy sets $n_out to 13, leaves
* variable abbreviation on, and never defines $cum_h — so the run either dies
* looking for a file that folder does not have, or, worse, half succeeds.
*
* The masters check this string before doing anything else and refuse to run if
* it is absent or wrong. Change it whenever the settings in this file change
* in a way the rest of the pipeline depends on.
*------------------------------------------------------------------------------
global pipeline_version "2026-09-21"

*------------------------------------------------------------------------------
* Variable-name abbreviation OFF — this is not cosmetic
*
* Stata expands an abbreviated name in a varlist whenever the expansion is
* unique. That silently destroyed an outcome in the first full run: file 01
* clears its derived columns with a list that includes "pre", no variable called
* pre existed yet, and "pre" was a unique abbreviation of
* pregnant_women_3rd_dose_IPT — so "drop pre" dropped the IPTp-SP numerator.
* Outcome 7 then reported "not found" in files 02 and 07 while F3, which does not
* run that loop, estimated it perfectly well. Nothing errored.
*
* With abbreviation off, a name that does not exist raises r(111) instead of
* matching something else. Every file here uses full names, so nothing is lost.
*------------------------------------------------------------------------------
set varabbrev off

*------------------------------------------------------------------------------
* Data and folders
*------------------------------------------------------------------------------
global data     "all_outcomes_panel.dta"   // your main panel
global data2    "u5_fac_com.dta"           // community / community+facility panel
                                           //   (set to "" if you do not have it)
global outdir   "output"                   // figures and tables are written here

capture mkdir "$outdir"

*------------------------------------------------------------------------------
* Design
*------------------------------------------------------------------------------
global intv   "MADINANI"                   // intervention district (upper case)
global excl_region   "ABIDJAN"             // excluded region(s), substring match
global excl_district "ADZOP"               // excluded district(s), substring match

global launch  = tm(2022m12)               // launch month, excluded as transition
global pre_lo  = tm(2019m1)
global pre_hi  = tm(2022m11)
global post_lo = tm(2023m1)
global post_hi = tm(2024m12)

*------------------------------------------------------------------------------
* Matching
*------------------------------------------------------------------------------
global k         = 20        // size of the matched control set — FIX BEFORE LOOKING
global matchon   "rmse"      // "rmse" (whole trajectory) or "ls" (level + slope)
global keeplevel = 0         // 1 = match on level as well as on shape
global w_slope   = 2         // slope weight, used only when matchon == "ls"
global min_pre   = 36        // minimum usable pre-intervention months per district
global smoothpop = 0         // 1 = interpolate the annual denominator across months

*------------------------------------------------------------------------------
* What to run
*------------------------------------------------------------------------------
global do_cf_figs = 1                      // factual/counterfactual figure per outcome
global do_ksens   = 1                      // sensitivity across k
global k_list     "5 10 15 20 30 50 101"   // k values for the PRIMARY outcome
global k_list_alt "10 20 50 101"           // k values for the other outcomes

* min_pre_sens is retired. It used to drive a completeness sensitivity inside
* file 02 — refit on the districts with every pre-intervention month present —
* which is vacuous on an imputed panel: imputation gives every district every
* month, so the filter removed nothing and the "sensitivity analysis" reproduced
* the primary estimate for all 19 outcomes. The completeness sensitivity is now
* the full panel against the nearly-complete panel, assembled by file 09.
global min_pre_sens = 47                   // kept only so old code still runs

* Horizon for the combined (level + trend) effect, in months since launch.
* Derived from the study window, so it follows if you change the dates: at the
* last post-intervention month tsince equals this, and the combined effect is
* the level change compounded by that many months of trend change.
global cum_h = $post_hi - $launch

*------------------------------------------------------------------------------
* Denominators that are ANNUAL FLOWS rather than population stocks
*
* Total_expected_pregnancies and livebirths are expected counts for a whole
* year, while the numerators are monthly. They are divided by 12 so that the
* descriptive rates are interpretable as monthly. This is a constant rescaling
* of the offset, so it shifts the model intercept and changes NO rate ratio,
* confidence interval or p-value.
*------------------------------------------------------------------------------
global flowdenom "Total_expected_pregnancies livebirths"

*------------------------------------------------------------------------------
* THE OUTCOME TABLE
*
*   <count variable>  <denominator variable>  <label>
*
* The label is everything after the second word and may contain spaces and
* commas. Outcome 1 must be the primary outcome: the matched control set is
* selected on it and applied to all the others.
*
* NOTE ON OUTCOMES 3-5. Their denominator, total_under_5y_consultations, is
* itself an outcome of the intervention: ProCCM is expected to raise it. These
* three therefore estimate a CASE MIX — the share of under-five consultations
* that were malaria, diarrhoea or pneumonia — and not utilisation. If ProCCM
* brings in children with a wider range of complaints, the share can fall while
* the absolute number treated rises. Outcomes 11-13 are the same three
* numerators over the under-five population, which is the utilisation question
* and is not affected by this. Report both, and say in the text which question
* each answers. Set n_out to 10 if you want only the case-mix versions.
*------------------------------------------------------------------------------
global n_out = 19

global out1  "total_under_5y_consultations Population_under_5years Under-five consultations, all causes"
global out2  "consultations_general_pop Total_population Curative consultations, general population"
global out3  "malaria_posit_ACT total_under_5y_consultations Confirmed malaria treated with ACT (per under-five consultation)"
global out4  "symp_trea_ORS_Zinc total_under_5y_consultations Diarrhoea treated with ORS and zinc (per under-five consultation)"
global out5  "pneumo_antibio_prescr total_under_5y_consultations Pneumonia treated with antibiotics (per under-five consultation)"
global out6  "ind_1_cpn1_1st_trimester Total_expected_pregnancies First antenatal visit in the first trimester"
global out7  "pregnant_women_3rd_dose_IPT Total_expected_pregnancies Third dose of IPTp-SP"
global out8  "institutional_deliveries livebirths Institutional deliveries"
global out9  "cpon_72_hours_after_delivery livebirths Postnatal consultation within 72 hours"
global out10 "total_number_new_FP_users Women_15_49_years New users of family planning"
global out11 "malaria_posit_ACT Population_under_5years Confirmed malaria treated with ACT (per under-five population)"
global out12 "symp_trea_ORS_Zinc Population_under_5years Diarrhoea treated with ORS and zinc (per under-five population)"
global out13 "pneumo_antibio_prescr Population_under_5years Pneumonia treated with antibiotics (per under-five population)"

* ---- from u5_fac_com.dta ------------------------------------------------------
* 14-16: facility AND community combined. These are the outcomes that answer
* "did more children get treated", and they are comparable across districts
* because every district has facility care.
global out14 "malaria_posit_ACT_fac_com Population_under_5years Malaria treated with ACT, facility and community"
global out15 "symp_trea_ORS_Zinc_fac_com Population_under_5years Diarrhoea treated with ORS and zinc, facility and community"
global out16 "pneumo_antibio_prescr_fac_com Population_under_5years Pneumonia treated with antibiotics, facility and community"

* 17-19: community health workers ONLY. READ THE WARNING BELOW before reporting
* a controlled estimate for these.
global out17 "malaria_posit_ACT_com Population_under_5years Malaria treated with ACT, community only"
global out18 "symp_trea_ORS_Zinc_com Population_under_5years Diarrhoea treated with ORS and zinc, community only"
global out19 "pneumo_antibio_prescr_com Population_under_5years Pneumonia treated with antibiotics, community only"

*------------------------------------------------------------------------------
* WARNING ON THE COMMUNITY-ONLY OUTCOMES (17-19)
*
* ProCCM is a community case management intervention. In districts without it,
* community treatment of these conditions may be absent or barely recorded —
* the sample row you sent has malaria_posit_ACT_com = 0 for every month in
* ABENGOUROU. Where the control arm is structurally zero, a controlled
* interrupted time series has no counterfactual to estimate: the comparison is
* not "Madinani improved more than its controls" but "Madinani has a programme
* and its controls do not", which is the design, not a finding.
*
* The code runs these outcomes anyway and prints, for each one, the proportion
* of control district-months with a zero count. Read that number before you
* report anything. If it is high, the defensible presentations are:
*   - describe Madinani's own community series before and after launch;
*   - report the community share of all treatment (file 06);
*   - report the COMBINED outcome (14-16) as the comparative estimate.
* File 06 produces the first two.
*------------------------------------------------------------------------------
global zero_warn = 0.30       // flag an outcome if this share of control
                              // district-months in the pre-period are zero

*------------------------------------------------------------------------------
* Common time axis: one tick per calendar year
*------------------------------------------------------------------------------
global yr_lo = 2019
global yr_hi = 2025
local xl ""
forvalues y = $yr_lo/$yr_hi {
    local xl `xl' `=tm(`y'm1)' "`y'"
}
global xlab xlabel(`xl', labsize(small))                                       ///
            xscale(range(`=tm(${yr_lo}m1)' `=tm(${yr_hi}m1)'))

di as res _n "Settings loaded. $n_out outcomes, k = $k, rule = $matchon."
di as txt "Pipeline version: $pipeline_version"
di as txt `"Working directory: `c(pwd)'"'
di as txt "Output folder: $outdir"
