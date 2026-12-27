*==============================================================================*
* ProCCM Côte d'Ivoire — 08. THE TWO TABLES THAT GO IN THE MANUSCRIPT
*
* The results files hold far more than a journal will print. This file selects
* from them and formats the cells as text, ready to paste.
*
*   TABLE 1  District characteristics: Madinani, the matched controls, and all
*            eligible districts. The balance table — for a design that rests on
*            the control group, this is the argument for the matching.
*
*   TABLE 2  One row per outcome: the mean rate before and after in each arm,
*            beside the adjusted estimate. Descriptives and effect together, so
*            a reader does not have to turn pages.
*
* Everything else — medians, percentiles, district-month counts, the crude
* ratio of ratios — stays in the supplementary workbook.
*
* Prerequisites:  files 01, 02 and 07 must have run.
*
*     do proccm_00_setup.do
*     do proccm_08_manuscript_tables.do
*==============================================================================*

version 19
clear
set more off

if "$k" == "" {
    di as err "Settings not loaded. Run:  do proccm_00_setup.do"
    exit 198
}

foreach f in matched_controls results_descriptive_wide {
    capture confirm file "`f'.dta"
    if _rc {
        di as err "`f'.dta not found."
        di as err "Run files 01, 02 and 07 first."
        exit 601
    }
}

*------------------------------------------------------------------------------
* Which estimates go in Table 2
*
* If F3 has run, results_primary_mi.dta holds estimates pooled over the
* imputations by Rubin's rules, and those are the ones to report: their
* intervals include the uncertainty created by filling the gaps. Otherwise fall
* back to the single-panel estimates from file 02. Set use_mi to 0 to force the
* single-panel version.
*------------------------------------------------------------------------------
local presfile "results_primary.dta"
if "$use_mi" != "0" {
    capture confirm file "results_primary_mi.dta"
    if _rc == 0 local presfile "results_primary_mi.dta"
}
capture confirm file "`presfile'"
if _rc {
    di as err "Neither results_primary.dta nor results_primary_mi.dta found."
    di as err "Run file 02 (and F3, if you are using the imputed panels)."
    exit 601
}
di as res _n `"Table 2 estimates taken from: `presfile'"'
if "`presfile'" == "results_primary_mi.dta" {
    di as txt "  pooled over imputations (Rubin's rules)"
}
else {
    di as txt "  single panel; run F3 for imputation-adjusted intervals"
}


*==============================================================================*
* TABLE 1 — district characteristics
*
* pre_level is the fitted log rate at the midpoint of the pre-intervention
* period and pre_slope its monthly change, both from the seasonally adjusted
* district regressions in file 01. They are reported on the natural scale here:
* exp(pre_level) is a rate per 1,000 and 100*(exp(pre_slope)-1) is the monthly
* percentage change, which is what a reader can actually interpret.
*==============================================================================*

use "matched_controls.dta", clear

gen double lvl  = exp(pre_level)
gen double slp  = 100 * (exp(pre_slope) - 1)

tempname T1
postfile `T1' str28 group int ndist str24 level str24 slope str24 trajdist      ///
    using "_t1.dta", replace

* --- Madinani ------------------------------------------------------------------
qui su lvl if ismad, meanonly
local l = r(mean)
qui su slp if ismad, meanonly
local s = r(mean)
post `T1' ("Madinani") (1) (string(`l', "%9.1f")) (string(`s', "%9.2f")) ("—")

* --- matched controls, and all eligible districts -------------------------------
foreach grp in matched all {
    if "`grp'" == "matched" {
        local cond "matched == 1"
        local gl "Matched controls (k = $k)"
    }
    else {
        local cond "ismad == 0"
        local gl "All eligible districts"
    }

    qui count if `cond'
    local n = r(N)
    qui su lvl if `cond', detail
    local lm = r(p50)
    local l1 = r(p25)
    local l3 = r(p75)
    qui su slp if `cond', detail
    local sm = r(p50)
    local s1 = r(p25)
    local s3 = r(p75)
    qui su rmse if `cond', detail
    local rm = r(p50)
    local r1 = r(p25)
    local r3 = r(p75)

    post `T1' ("`gl'") (`n')                                                    ///
        (string(`lm',"%9.1f") + " (" + string(`l1',"%9.1f") + "-"               ///
            + string(`l3',"%9.1f") + ")")                                        ///
        (string(`sm',"%9.2f") + " (" + string(`s1',"%9.2f") + "-"               ///
            + string(`s3',"%9.2f") + ")")                                        ///
        (string(`rm',"%9.3f") + " (" + string(`r1',"%9.3f") + "-"               ///
            + string(`r3',"%9.3f") + ")")
}
postclose `T1'

use "_t1.dta", clear
label var group    "District group"
label var ndist    "Districts (n)"
label var level    "Under-five consultations per 1,000 per month, pre-intervention"
label var slope    "Monthly change, pre-intervention (%)"
label var trajdist "Trajectory distance from Madinani (RMSE)"

di as res _n(2) "{hline 78}"
di as res "TABLE 1. Characteristics of the intervention and comparison districts"
di as res "{hline 78}"
di as txt "Median (IQR) except for Madinani, which is a single district."
list, noobs abbrev(26) sep(0)
export excel using "$outdir/MS_table1_districts.xlsx", firstrow(varlabels) replace
save "ms_table1.dta", replace
erase "_t1.dta"


*==============================================================================*
* TABLE 2 — outcomes: levels before and after, and the adjusted estimate
*
* The control SD is the spread of the district means (between-district), not of
* the district-months. Madinani is one district, so its SD is across months.
* The two therefore answer the same question in each arm — how much the thing
* being compared varies — which the district-month SD does not.
*==============================================================================*

use "results_descriptive_wide.dta", clear
keep j olab i_pre_mean i_pre_sd i_post_mean i_post_sd                           ///
     c_pre_mean c_pre_sdb c_post_mean c_post_sdb
tempfile desc
save `desc'

* The shared-pre-trend estimate, for the column beside the primary one. It comes
* from the averaged panel in every case, because the specification comparison is
* about the model rather than about the imputation; the footnote says so.
tempfile spec
local havespec = 0
capture confirm file "results_spec_wide.dta"
if _rc == 0 {
    preserve
        use "results_spec_wide.dta", clear
        capture confirm variable lvlno_extrap
        if _rc == 0 {
            keep j lvlno_extrap lvl_lono_extrap lvl_hino_extrap lvl_pno_extrap
            save `spec'
            local havespec = 1
        }
    restore
}

use "`presfile'", clear

* If F3 pooled the shared-pre-trend model too, those columns are already here
* and are the ones to use: they are on the same footing as the primary estimate.
* Otherwise take the comparison from the averaged panel.
local nxvars ""
capture confirm variable nxl
if _rc == 0 {
    qui count if !missing(nxl)
    if r(N) > 0 {
        local nxvars "nxl nxl_lo nxl_hi nxl_p"
        local havespec = 0
        di as txt "  shared-pre-trend column: pooled over imputations"
    }
}

keep j lvl lvl_lo lvl_hi lvl_p trd trd_lo trd_hi trd_p                          ///
     cum cum_lo cum_hi cum_p method `nxvars'
if "`nxvars'" != "" {
    rename (nxl nxl_lo nxl_hi nxl_p)                                            ///
           (lvlno_extrap lvl_lono_extrap lvl_hino_extrap lvl_pno_extrap)
}

merge 1:1 j using `desc', keep(match master using) nogen
if `havespec' {
    merge 1:1 j using `spec', keep(match master) nogen
    di as txt "  shared-pre-trend column: averaged panel (file 02)"
}
sort j

gen str24 mad_pre  = string(i_pre_mean,  "%9.1f") + " (" + string(i_pre_sd,  "%9.1f") + ")"
gen str24 mad_post = string(i_post_mean, "%9.1f") + " (" + string(i_post_sd, "%9.1f") + ")"
gen str24 ctl_pre  = string(c_pre_mean,  "%9.1f") + " (" + string(c_pre_sdb, "%9.1f") + ")"
gen str24 ctl_post = string(c_post_mean, "%9.1f") + " (" + string(c_post_sdb, "%9.1f") + ")"

* LEVEL change: the step at launch, in the whole post-intervention period
gen str30 irr = string(lvl, "%9.2f") + " (" + string(lvl_lo, "%9.2f") + " to "  ///
                + string(lvl_hi, "%9.2f") + ")"
gen str10 pval = cond(lvl_p < 0.001, "<0.001", string(lvl_p, "%9.3f"))
replace irr  = "—" if missing(lvl)
replace pval = "—" if missing(lvl_p)

* TREND change: the additional change in slope AFTER launch, per month. Three
* decimals, because these ratios sit very close to 1 and %9.2f would print 1.00
* for anything between 0.995 and 1.005 — which over 24 months is the difference
* between nothing and a 13% drift.
gen str30 irr_tr = string(trd, "%9.3f") + " (" + string(trd_lo, "%9.3f") + " to " ///
                   + string(trd_hi, "%9.3f") + ")"
gen str10 pval_tr = cond(trd_p < 0.001, "<0.001", string(trd_p, "%9.3f"))
replace irr_tr  = "—" if missing(trd)
replace pval_tr = "—" if missing(trd_p)

* COMBINED effect at $cum_h months since launch: the level change compounded
* by that many months of trend change. File 02 obtains it with lincom, so the
* interval accounts for the covariance between the two coefficients and this is
* a proper estimate rather than an illustration.
gen str30 irr_cum = string(cum, "%9.2f") + " (" + string(cum_lo, "%9.2f") + " to " ///
                    + string(cum_hi, "%9.2f") + ")"
gen str10 pval_cum = cond(cum_p < 0.001, "<0.001", string(cum_p, "%9.3f"))
replace irr_cum  = "—" if missing(cum)
replace pval_cum = "—" if missing(cum_p)

* NO-EXTRAPOLATION level change: the same step, from a model in which the two
* arms share one pre-intervention slope. It sits next to the primary estimate
* rather than in a supplement because the parallel-trends test fails for several
* outcomes, and where it does, this column is what a reader needs in order to
* judge how much of the effect is the intervention and how much is Madinani's
* pre-existing decline being projected forward.
gen str30 irr_nx = "—"
gen str10 pval_nx = "—"
capture confirm variable lvlno_extrap
if _rc == 0 {
    replace irr_nx = string(lvlno_extrap, "%9.2f") + " ("                       ///
                   + string(lvl_lono_extrap, "%9.2f") + " to "                  ///
                   + string(lvl_hino_extrap, "%9.2f") + ")" if !missing(lvlno_extrap)
    replace pval_nx = cond(lvl_pno_extrap < 0.001, "<0.001",                    ///
                           string(lvl_pno_extrap, "%9.3f")) if !missing(lvl_pno_extrap)
}

keep j olab mad_pre mad_post ctl_pre ctl_post irr pval irr_tr pval_tr          ///
     irr_cum pval_cum irr_nx pval_nx method
order j olab mad_pre mad_post ctl_pre ctl_post irr pval irr_tr pval_tr         ///
      irr_cum pval_cum irr_nx pval_nx method

label var olab     "Outcome"
label var mad_pre  "Madinani, before"
label var mad_post "Madinani, after"
label var ctl_pre  "Controls, before"
label var ctl_post "Controls, after"
label var irr      "Level change, IRR (95% CI)"
label var pval     "p (level)"
label var irr_tr   "Trend change, IRR per month (95% CI)"
label var pval_tr  "p (trend)"
label var irr_cum  "Combined effect at $cum_h months, IRR (95% CI)"
label var pval_cum "p (combined)"
label var irr_nx   "Level change, shared pre-trend, IRR (95% CI)"
label var pval_nx  "p (shared pre-trend)"
label var method   "Model"

di as res _n(2) "{hline 78}"
di as res "TABLE 2. Monthly rate per 1,000 before and after launch, by arm,"
di as res "         with the adjusted level and trend changes"
di as res "{hline 78}"
di as txt "Descriptives:"
list j olab mad_pre mad_post ctl_pre ctl_post, noobs abbrev(24) sep(0)
di as txt _n "Estimates:"
list j irr pval irr_tr pval_tr irr_cum pval_cum method, noobs abbrev(30) sep(0)
di as txt _n "Primary model beside the one that does not extrapolate the"
di as txt "arm-specific pre-intervention trend:"
list j irr pval irr_nx pval_nx, noobs abbrev(30) sep(0)
export excel using "$outdir/MS_table2_outcomes.xlsx", firstrow(varlabels) replace
save "ms_table2.dta", replace

di as res _n(2) "Done."
di as txt "  $outdir/MS_table1_districts.xlsx"
di as txt "  $outdir/MS_table2_outcomes.xlsx"

*==============================================================================*
* FOOTNOTES TO CARRY INTO THE MANUSCRIPT
*
* Table 1. "Values are median (interquartile range) across districts, except
* Madinani, which is a single district. Pre-intervention level and monthly
* change are from seasonally adjusted district-level regressions of the log
* rate over the 47 pre-intervention months. Trajectory distance is the root mean
* square difference between a district's deseasonalised pre-intervention
* trajectory and Madinani's; the k districts with the smallest distance form the
* matched control group."
*
* Table 2. "Values are the mean monthly rate per 1,000 of the relevant
* denominator, with the standard deviation in parentheses: across the 47
* pre-intervention and 24 post-intervention months for Madinani, and across the
* k control district means for the control arm. December 2022, the month of
* launch, is excluded from both periods. The incidence rate ratio is the
* estimated step change in Madinani relative to the matched controls, from a
* multilevel negative binomial model with a district random intercept, calendar
* month effects, and arm-specific linear terms for time and for time since
* launch. The level change is the step at launch; the trend change is the
* additional monthly change thereafter, so a value of 1.02 means the rate rose
* by a further 2% per month relative to the controls. The two must be read
* together: a level change above 1 with a trend change below 1 describes an
* effect that appeared at launch and then faded. The final column repeats the
* level change from a model in which both arms share a single pre-intervention
* slope, so that the counterfactual does not extrapolate the intervention
* district's own pre-intervention trend. It is estimated on the same data and
* pooled the same way as the primary column, so the two are directly
* comparable."
*==============================================================================*
