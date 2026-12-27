*==============================================================================*
* proccm_11_random_slopes.do
* Sensitivity analysis added after internal methodological review:
*   allow every district its own pre-intervention slope (random coefficients)
*   and test for a change in slope at the start of the intervention.
*
* Models, per outcome (all menbreg, offset = log denominator):
*   M0  primary model as published: district random intercept
*   M1  + district random slope on calendar time (unstructured covariance);
*       Madinani keeps its own fixed slope (tr_t)
*   M2  random slope, NO tr_t: Madinani's pre-intervention slope is partially
*       pooled with the comparison districts' slopes (shrunk towards them), so
*       its counterfactual lies between the primary and common-slope models
* Change in slope at launch = tr_tsince (RRR per month); step = tr_post.
* Also reports, from the matched panel itself, Madinani's post:pre rank among
* Madinani + its 20 matched districts.
*
* Self-contained: needs only analysis_panel_full.dta (no other do-file).
* M0 is the benchmark: it is fitted to this single dataset, so it can differ
* slightly from the published estimates pooled over 20 imputations. Compare
* M1 and M2 with M0 from this run.
* Version 2026-10-06
*==============================================================================*
version 19
set varabbrev off

*------------------------------- settings ------------------------------------*
* Run from the analysis folder (where analysis_panel_full.dta is).
local panel   "analysis_panel_full.dta"   // 102 districts x 71 months
local idvar   "did"
local resfile "results_random_slopes.dta"
local H 24                                // months after launch, combined effect
* pairs: outcome count, denominator (offset = ln(denominator); any constant
* rescaling of a denominator, e.g. /12 or /1000, leaves every RRR unchanged).
* Primary outcome first. Maternal denominators: check against pc_outcome in
* proccm_tools.do and edit if file 02 uses a different one.
local outcomes ///
    total_under_5y_consultations   Population_under_5years ///
    consultations_general_pop      Total_population ///
    malaria_posit_ACT              Population_under_5years ///
    symp_trea_ORS_Zinc             Population_under_5years ///
    pneumo_antibio_prescr          Population_under_5years ///
    malaria_posit_ACT_fac_com      Population_under_5years ///
    symp_trea_ORS_Zinc_fac_com     Population_under_5years ///
    pneumo_antibio_prescr_fac_com  Population_under_5years ///
    ind_1_cpn1_1st_trimester       Total_expected_pregnancies ///
    pregnant_women_3rd_dose_IPT    Total_expected_pregnancies ///
    total_number_new_FP_users      Women_15_49_years
*------------------------------------------------------------------------------*

capture confirm file "`panel'"
if _rc {
    di as error "`panel' not found in " c(pwd) " - cd to the analysis folder first"
    exit 601
}
use "`panel'", clear
foreach v in `idvar' month tr t postd tsince tr_t tr_post tr_tsince matched {
    capture confirm variable `v', exact
    if _rc {
        di as error "variable `v' not found in `panel'"
        exit 111
    }
}

* keep Madinani and its 20 matched comparison districts
keep if tr == 1 | matched == 1
quietly tab `idvar'
local nd = r(r)
quietly tab `idvar' if tr == 1
local ni = r(r)
di as txt "Districts kept: `nd' (intervention: `ni'), observations: " _N
if `nd' != 21 | `ni' != 1 {
    di as error "expected Madinani + 20 matched districts; check the matched flag:"
    tab matched tr, missing
    exit 459
}

local RHS "i.month i.tr t postd tsince tr_t tr_post tr_tsince"
local NOX "i.month i.tr t postd tsince tr_post tr_tsince"

* random-slope variable: calendar time in years, centred on the pre-period mean
* (a linear rescaling of t; it only helps convergence)
capture drop t_rs
quietly summarize t if postd == 0, meanonly
generate double t_rs = (t - r(mean)) / 12

tempname pf
postfile `pf' str32 outcome str4 model double(step step_lb step_ub step_p ///
    slope slope_lb slope_ub slope_p comb comb_lb comb_ub ///
    sd_slope_month madi_z lr_p rank_m n_m) using "`resfile'", replace

local z = invnormal(0.975)
tokenize `outcomes'
local k = 1
while "``k''" != "" {
    local y   "``k''"
    local den "``=`k'+1''"
    local k = `k' + 2
    local ok = 1
    foreach v in `y' `den' {
        capture confirm variable `v', exact
        if _rc local ok = 0
    }
    if !`ok' {
        di as error "outcome `y' or denominator `den' not found - skipped"
        continue
    }
    capture drop lnoff
    quietly generate double lnoff = ln(`den') if `den' > 0 & !missing(`den')
    local off "lnoff"
    di as txt _n "{hline 78}" _n "Outcome: `y'   denominator: `den'" _n "{hline 78}"

    *--- rank among Madinani + matched districts (model-free) --------------*
    preserve
    quietly {
        keep if !missing(`y', `off')
        generate double rate = `y' / exp(`off')
        collapse (mean) rate (max) tr, by(`idvar' postd)
        reshape wide rate, i(`idvar') j(postd)
        generate double ratio = rate1 / rate0
        drop if missing(ratio)
        gsort -ratio
        generate rank = _n
        summarize rank if tr == 1, meanonly
        local rank_m = r(mean)
        local n_m = _N
    }
    di as txt "Post:pre rank among matched panel: `rank_m' of `n_m'  (one-sided p = " ///
        %5.3f `rank_m'/`n_m' ")"
    restore

    foreach m in M0 M1 M2 {
        if "`m'" == "M0" local spec "`RHS', offset(`off') || `idvar':, "
        if "`m'" == "M1" local spec "`RHS', offset(`off') || `idvar': t_rs, covariance(unstructured)"
        if "`m'" == "M2" local spec "`NOX', offset(`off') || `idvar': t_rs, covariance(unstructured)"

        capture noisily menbreg `y' `spec' irr
        if _rc | !e(converged) {
            di as txt "`m' did not converge at default settings; retrying with difficult"
            capture noisily menbreg `y' `spec' irr difficult
        }
        if _rc | !e(converged) {
            di as error "`m' failed for `y' (rc=" _rc ")"
            post `pf' ("`y'") ("`m'") (.) (.) (.) (.) (.) (.) (.) (.) (.) (.) (.) (.) (.) (.) (`rank_m') (`n_m')
            continue
        }
        estimates store `m'

        quietly lincom tr_post
        local s = r(estimate)
        local sse = r(se)
        local sp = r(p)
        quietly lincom tr_tsince
        local g = r(estimate)
        local gse = r(se)
        local gp = r(p)
        quietly lincom tr_post + `H'*tr_tsince
        local c = r(estimate)
        local cse = r(se)

        * SD of district slopes, per month on the log scale, and how far
        * Madinani's own pre-intervention slope deviation (tr_t) lies from 0
        local sd = .
        local zm = .
        local lrp = .
        if "`m'" != "M0" {
            capture local sd = sqrt(_b[/var(t_rs[`idvar'])]) / 12
            if "`m'" == "M1" & !missing(`sd') local zm = _b[tr_t] / `sd'
            if "`m'" == "M1" {
                capture quietly lrtest M0 M1, force
                if !_rc local lrp = r(p)
            }
            di as txt "SD of district slopes = " %6.4f `sd' " per month (log scale)" ///
                "   LR test M1 vs M0 p = " %6.4f `lrp' " (variance on boundary: conservative)"
            if "`m'" == "M1" di as txt "Madinani slope deviation / SD of slopes = " %5.2f `zm'
        }

        post `pf' ("`y'") ("`m'") ///
            (exp(`s')) (exp(`s'-`z'*`sse')) (exp(`s'+`z'*`sse')) (`sp') ///
            (exp(`g')) (exp(`g'-`z'*`gse')) (exp(`g'+`z'*`gse')) (`gp') ///
            (exp(`c')) (exp(`c'-`z'*`cse')) (exp(`c'+`z'*`cse')) ///
            (`sd') (`zm') (`lrp') (`rank_m') (`n_m')

        * M2: Madinani's partially pooled pre-intervention slope and its
        * position among all district slopes (empirical Bayes predictions)
        if "`m'" == "M2" {
            capture drop re_t re_c
            quietly predict double re_t re_c, reffects
            preserve
            quietly {
                collapse (mean) re_t (max) tr, by(`idvar')
                generate double slope_pm = 100*(exp(_b[t] + re_t/12) - 1)
                gsort slope_pm
                generate srank = _n
            }
            list `idvar' tr slope_pm srank if tr == 1, noobs
            di as txt "(slope_pm = % change per month in the pre-period; srank 1 = steepest decline)"
            restore
            drop re_t re_c
        }
    }
}
postclose `pf'

use "`resfile'", clear
format step* slope* comb* %6.3f
list outcome model step step_lb step_ub slope slope_lb slope_ub comb comb_lb comb_ub, ///
    sepby(outcome) noobs abbreviate(10)
list outcome model sd_slope_month madi_z lr_p rank_m n_m, sepby(outcome) noobs
di as txt _n "Saved: `resfile'"
*==============================================================================*
