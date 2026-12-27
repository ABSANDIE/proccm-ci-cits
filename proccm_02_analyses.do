*==============================================================================*
* ProCCM Côte d'Ivoire — 02. PRIMARY, SECONDARY AND SENSITIVITY ANALYSES
*
* One pass over all $n_out outcomes. For each one:
*
*   PRIMARY      CITS against the fixed matched control set
*   FIGURES      factual and counterfactual, both arms
*   SECONDARY    rank of Madinani's post:pre ratio among all eligible districts
*   SENSITIVITY  size of the matched set (k), matching rule, and completeness
*
* Writes results_primary.dta, results_rank.dta, results_ksens.dta,
* results_sens.dta and the figures.
*
* Prerequisites:  do proccm_00_setup.do
*                 do proccm_01_prepare_match.do
*==============================================================================*

version 19
clear
set more off

if "$k" == "" {
    di as err "Settings not loaded. Run:  do proccm_00_setup.do"
    exit 198
}
run proccm_tools.do

use "analysis_panel.dta", clear

tempname P R S K
postfile `P' int j str32 cname str32 dvar str80 olab str8 method               ///
    int ndist long nobs double(lvl lvl_lo lvl_hi lvl_p trd trd_lo trd_hi trd_p  ///
    cum cum_lo cum_hi cum_p)                                                    ///
    using "results_primary.dta", replace

postfile `R' int j str32 cname str32 dvar str80 olab                           ///
    double(pre_rate post_rate ratio) int(rank ndist) double(p_emp)             ///
    using "results_rank.dta", replace

postfile `S' int j str32 cname str80 olab str16 analysis str8 method           ///
    double(lvl lvl_lo lvl_hi lvl_p cum cum_lo cum_hi cum_p)                    ///
    using "results_sens.dta", replace

postfile `K' int j str4 rule int kk str8 method double(lvl lvl_lo lvl_hi lvl_p) ///
    using "results_ksens.dta", replace


forvalues j = 1/$n_out {

    local spec "${out`j'}"
    gettoken cvar spec : spec
    gettoken pvar spec : spec
    local olab = strtrim("`spec'")

    di as res _n(2) "{hline 78}"
    di as res "OUTCOME `j' of $n_out: `olab'"
    di as res "  numerator `cvar'   denominator `pvar'"
    di as res "{hline 78}"

    capture confirm variable `cvar'
    if _rc {
        di as err "  `cvar' not found — outcome skipped"
        continue
    }
    capture confirm variable `pvar'
    if _rc {
        di as err "  `pvar' not found — outcome skipped"
        continue
    }
    if "`pvar'" == "total_under_5y_consultations" {
        di as txt "  NOTE: the denominator is itself affected by the"
        di as txt "  intervention. This estimates a share of consultations"
        di as txt "  (case mix), not utilisation."
    }

    pc_outcome, count(`cvar') denom(`pvar')

    qui su elig_j if tr, meanonly
    if r(mean) == 0 {
        di as err "  Madinani has fewer than $min_pre usable pre-intervention"
        di as err "  months for this outcome — skipped"
        continue
    }
    egen byte _tag = tag(did)
    qui count if _tag & elig_j
    local n_elig = r(N)
    drop _tag
    di as txt "  districts with >= $min_pre usable pre-intervention months: `n_elig'"

    * Is the control arm actually present for this outcome? For the community
    * outcomes it may not be, and a controlled estimate then means something
    * quite different from what the table heading will say.
    pc_zeros, count(`cvar') ifcond("elig_j")
    local zshare = r(zshare)


    *==========================================================================*
    * PRIMARY — CITS on the fixed matched control set
    *==========================================================================*
    di as txt _n "  PRIMARY: CITS, Madinani versus the $k matched districts"
    pc_fit `cvar' lcnt "$CITS_RHS" "if insample & elig_j" tr_post tr_tsince

    local m    "`r(method)'"
    local b1   = r(b1)
    local s1   = r(se1)
    local b2   = r(b2)
    local s2   = r(se2)
    local nd   = r(ndist)
    local no   = r(nobs)

    if "`m'" != "none" {
        di as res "    level change (IRR)           " %6.2f exp(`b1')          ///
            "  (" %5.2f exp(`b1'-1.96*`s1') " to " %5.2f exp(`b1'+1.96*`s1')   ///
            "),  p = " %5.3f 2*normal(-abs(`b1'/`s1'))
        di as res "    trend change (IRR per month) " %6.3f exp(`b2')          ///
            "  (" %5.3f exp(`b2'-1.96*`s2') " to " %5.3f exp(`b2'+1.96*`s2')   ///
            "),  p = " %5.3f 2*normal(-abs(`b2'/`s2'))
    }

    *--------------------------------------------------------------------------
    * COMBINED EFFECT at $cum_h months since launch
    *
    * The level change and the trend change are not two separate findings; the
    * effect at any month is their sum on the log scale. Multiplying the two
    * rate ratios and pretending the result has no uncertainty would be wrong,
    * and adding their variances would be wrong too, because the two
    * coefficients are correlated — strongly, since both are identified from the
    * same 24 post-intervention months of one district. lincom uses the actual
    * covariance, so this is a proper estimate with a proper interval.
    *
    * Computed WITHOUT eform and exponentiated here, so that what is stored is
    * unambiguous: r(estimate) from lincom is then always on the log scale.
    *--------------------------------------------------------------------------
    local cb = .
    local cs = .
    if "`m'" != "none" {
        capture estimates restore pc_last
        if _rc == 0 {
            capture lincom tr_post + $cum_h * tr_tsince
            if _rc == 0 {
                local cb = r(estimate)
                local cs = r(se)
                di as res "    combined effect at $cum_h months  " %6.2f exp(`cb') ///
                    "  (" %5.2f exp(`cb'-1.96*`cs') " to "                      ///
                    %5.2f exp(`cb'+1.96*`cs') "),  p = "                        ///
                    %5.3f 2*normal(-abs(`cb'/`cs'))
            }
            else di as err "    lincom failed — combined effect not available"
        }
    }

    post `P' (`j') ("`cvar'") ("`pvar'") ("`olab'") ("`m'") (`nd') (`no')       ///
        (exp(`b1')) (exp(`b1'-1.96*`s1')) (exp(`b1'+1.96*`s1'))                ///
        (2*normal(-abs(`b1'/`s1')))                                            ///
        (exp(`b2')) (exp(`b2'-1.96*`s2')) (exp(`b2'+1.96*`s2'))                ///
        (2*normal(-abs(`b2'/`s2')))                                            ///
        (exp(`cb')) (exp(`cb'-1.96*`cs')) (exp(`cb'+1.96*`cs'))                ///
        (2*normal(-abs(`cb'/`cs')))

    * the same estimate again, in the sensitivity file, so that the
    * specification comparison below is a single table read top to bottom
    post `S' (`j') ("`cvar'") ("`olab'") ("primary") ("`m'")                    ///
        (exp(`b1')) (exp(`b1'-1.96*`s1')) (exp(`b1'+1.96*`s1'))                ///
        (2*normal(-abs(`b1'/`s1')))                                            ///
        (exp(`cb')) (exp(`cb'-1.96*`cs')) (exp(`cb'+1.96*`cs'))                ///
        (2*normal(-abs(`cb'/`cs')))



    *==========================================================================*
    * FIGURE — factual and counterfactual, both arms
    *
    * The model is log-linear, so the counterfactual differs from the factual
    * fitted value only through the two intervention terms and can be formed
    * exactly by dividing them out. No re-prediction, and no ambiguity about
    * whether the offset or the random intercepts are carried along.
    *==========================================================================*
    if $do_cf_figs & "`m'" != "none" {
        capture drop mu_fac
        capture drop mu_cf
        capture drop insmp

        capture noisily estimates restore pc_last
        if _rc == 0 {
            gen byte insmp = e(sample)
            if "`m'" == "menbreg" {
                predict double mu_fac if insmp, mu conditional(ebmeans)
            }
            else {
                predict double _xb if insmp, fitted          // fitted log rate
                gen double mu_fac = exp(_xb) * den
                drop _xb
            }
            gen double mu_cf = mu_fac /                                        ///
                exp(`b1'*tr_post + `b2'*tr_tsince)

            preserve
                keep if insmp
                collapse (sum) obs = `cvar' mu_fac mu_cf den, by(tr ym)
                foreach v in obs mu_fac mu_cf {
                    gen double r_`v' = 1000 * `v' / den
                }
                replace r_mu_cf = . if !inrange(ym, $post_lo, $post_hi)

                local ttl = substr("`olab'", 1, 60)
                twoway (rarea r_mu_fac r_mu_cf ym                               ///
                            if tr == 1 & inrange(ym, $post_lo, $post_hi),       ///
                            color(cranberry%15) lwidth(none))                   ///
                       (scatter r_obs ym if tr == 1,                            ///
                            mcolor(cranberry%50) msymbol(oh) msize(small))      ///
                       (scatter r_obs ym if tr == 0,                            ///
                            mcolor(navy%50) msymbol(th) msize(small))           ///
                       (line r_mu_fac ym if tr == 1,                            ///
                            lcolor(cranberry) lwidth(medthick))                 ///
                       (line r_mu_fac ym if tr == 0,                            ///
                            lcolor(navy) lwidth(medthick))                      ///
                       (line r_mu_cf ym if tr == 1                              ///
                            & inrange(ym, $post_lo, $post_hi),                  ///
                            lcolor(cranberry) lpattern(dash) lwidth(medthick))  ///
                       (line r_mu_cf ym if tr == 0                              ///
                            & inrange(ym, $post_lo, $post_hi),                  ///
                            lcolor(navy) lpattern(dash) lwidth(medthick)),      ///
                    xline($launch, lcolor(gs8) lpattern(dot)) $xlab             ///
                    xtitle("") ytitle("Rate per 1,000 per month")               ///
                    legend(order(2 "Madinani, observed" 4 "Madinani, factual"   ///
                                 6 "Madinani, counterfactual"                   ///
                                 3 "Controls, observed" 5 "Controls, factual"   ///
                                 7 "Controls, counterfactual")                  ///
                           cols(3) size(vsmall))                                ///
                    title("`ttl'", size(medsmall))                              ///
                    note("Shaded: the difference attributed to ProCCM. In the control arm the" ///
                         "counterfactual coincides with the factual by construction.",  ///
                         size(vsmall))                                          ///
                    name(cf_`j', replace)
                graph export "$outdir/fig_cf_o`j'_`cvar'.png", replace width(2600)
            restore
            * one at a time: capture drop is atomic, so a list in which the
            * first name does not exist leaves the rest in place, and the next
            * outcome then fails with "variable already defined"
            foreach v in mu_fac mu_cf insmp {
                capture drop `v'
            }
        }
    }


    *==========================================================================*
    * SPECIFICATION CHECK — no extrapolation of the pre-intervention trend
    *
    * The primary model gives each arm its own pre-intervention slope and
    * projects Madinani's through the post-intervention period. Madinani's
    * pre-intervention decline is among the steepest in the country, and the
    * matching narrows but does not close the gap, so that projection makes the
    * counterfactual fall faster than the controls do and the estimated effect
    * larger. Dropping tr_t forces the two arms to share one pre-intervention
    * slope: the counterfactual then tracks the control arm and the estimate
    * cannot inherit a pre-intervention divergence.
    *
    * This is reported for every outcome, beside the primary estimate, not
    * buried in a supplement. Where the two agree, the parallel-trends violation
    * is immaterial and the paper can say so. Where the no-extrapolation
    * estimate is markedly smaller, that difference IS the limitation and
    * belongs in the Results.
    *
    * It comes after the figure deliberately: pc_fit overwrites the stored
    * estimates, and the counterfactual figure is drawn from the primary model.
    *==========================================================================*
    di as txt _n "  SPECIFICATION: shared pre-intervention trend (tr_t dropped)"
    pc_fit `cvar' lcnt "$CITS_NOX" "if insample & elig_j" tr_post tr_tsince quiet

    if "`r(method)'" != "none" {
        local xm  "`r(method)'"
        local xb1 = r(b1)
        local xs1 = r(se1)

        local xcb = .
        local xcs = .
        capture estimates restore pc_last
        if _rc == 0 {
            capture lincom tr_post + $cum_h * tr_tsince
            if _rc == 0 {
                local xcb = r(estimate)
                local xcs = r(se)
            }
        }

        di as res "    level change (IRR)           " %6.2f exp(`xb1')          ///
            "  (" %5.2f exp(`xb1'-1.96*`xs1') " to "                            ///
            %5.2f exp(`xb1'+1.96*`xs1') "),  p = "                              ///
            %5.3f 2*normal(-abs(`xb1'/`xs1'))
        if !missing(`xcb') {
            di as res "    combined at $cum_h months     " %6.2f exp(`xcb')     ///
                "  (" %5.2f exp(`xcb'-1.96*`xcs') " to "                        ///
                %5.2f exp(`xcb'+1.96*`xcs') ")"
        }
        if !missing(`b1') {
            di as txt "    ratio to the primary level change: "                 ///
                %5.2f exp(`xb1' - `b1')
        }

        post `S' (`j') ("`cvar'") ("`olab'") ("no_extrap") ("`xm'")             ///
            (exp(`xb1')) (exp(`xb1'-1.96*`xs1')) (exp(`xb1'+1.96*`xs1'))        ///
            (2*normal(-abs(`xb1'/`xs1')))                                       ///
            (exp(`xcb')) (exp(`xcb'-1.96*`xcs')) (exp(`xcb'+1.96*`xcs'))        ///
            (2*normal(-abs(`xcb'/`xcs')))
    }
    else {
        di as err "    the shared-trend model did not fit for this outcome"
    }


    *==========================================================================*
    * SECONDARY — rank of Madinani's post:pre ratio among ALL eligible districts
    *
    * No model, no matching, no trend specification. Under the null that
    * Madinani is exchangeable with the other districts its rank is uniform on
    * 1..N, so rank/N is a one-sided empirical p-value.
    *==========================================================================*
    preserve
        keep if elig_j & (pre | post)
        collapse (mean) rate1000, by(did dname tr post)
        reshape wide rate1000, i(did dname tr) j(post)
        drop if missing(rate10000, rate10001) | rate10000 == 0
        gen double ratio = rate10001 / rate10000

        gsort -ratio
        gen int rank = _n
        count
        local N = r(N)
        qui su rank if tr, meanonly
        local mr = r(mean)
        qui su ratio if tr, meanonly
        local mratio = r(mean)
        qui su rate10000 if tr, meanonly
        local mpre = r(mean)
        qui su rate10001 if tr, meanonly
        local mpost = r(mean)

        di as res _n "  SECONDARY: post:pre ratio = " %5.2f `mratio'            ///
            ", rank " `mr' " of " `N'                                          ///
            "  (one-sided empirical p = " %5.3f `mr'/`N' ")"
        di as txt "  top 5 districts"
        list rank dname rate10000 rate10001 ratio in 1/`=min(5, _N)',           ///
            noobs abbrev(24) sep(0)

        post `R' (`j') ("`cvar'") ("`pvar'") ("`olab'")                         ///
            (`mpre') (`mpost') (`mratio') (`mr') (`N') (`mr'/`N')

        gen double lratio = ln(ratio)
        qui su lratio if tr, meanonly
        local mline = r(mean)
        local ttl = substr("`olab'", 1, 55)
        histogram lratio, width(0.1) frequency fcolor(gs12) lcolor(gs6)         ///
            xline(`mline', lcolor(cranberry) lwidth(medthick))                  ///
            xlabel(`=ln(0.5)' "0.5" `=ln(1)' "1" `=ln(2)' "2"                  ///
                   `=ln(4)' "4" `=ln(8)' "8")                                    ///
            xtitle("Post- : pre-intervention ratio (log scale)")                ///
            ytitle("Number of districts")                                       ///
            title("`ttl'", size(medsmall))                                       ///
            note("Red line: Madinani, rank `mr' of `N'.", size(vsmall))          ///
            name(rk_`j', replace)
        graph export "$outdir/fig_rank_o`j'_`cvar'.png", replace width(2000)
    restore


    *==========================================================================*
    * COMPLETENESS
    *
    * There used to be a within-panel completeness filter here — refit on the
    * districts with every pre-intervention month present. On an imputed panel it
    * is vacuous: after imputation every district has all 47 months, the filter
    * removes nothing, and the "sensitivity analysis" reproduces the primary
    * estimate to the last decimal for every outcome. Reporting that as evidence
    * of robustness would be misleading.
    *
    * The completeness sensitivity is the comparison between the two panels
    * instead: the full panel, where gaps and extreme values are imputed, against
    * the nearly-complete panel, which keeps only facilities that reported at
    * least $nc_minpct% of their months with no gap longer than $nc_maxgap and so
    * is imputed almost nowhere. That comparison is a different question asked of
    * different data, and file 09 assembles it once both passes have run.
    *==========================================================================*


    *==========================================================================*
    * SENSITIVITY — size of the matched set, and matching rule
    *==========================================================================*
    if $do_ksens {
        local klist "$k_list_alt"
        if `j' == 1 local klist "$k_list"

        foreach rule in rmse ls {
            foreach kk of local klist {
                capture drop insamp_k
                gen byte insamp_k = tr | inrange(mrank_`rule', 2, `kk' + 1)
                pc_fit `cvar' lcnt "$CITS_RHS"                                  ///
                    "if insamp_k & elig_j" tr_post "" quiet
                if "`r(method)'" != "none" {
                    local bb = r(b1)
                    local ss = r(se1)
                    post `K' (`j') ("`rule'") (`kk') ("`r(method)'")            ///
                        (exp(`bb')) (exp(`bb'-1.96*`ss'))                       ///
                        (exp(`bb'+1.96*`ss')) (2*normal(-abs(`bb'/`ss')))
                }
                capture drop insamp_k
            }
        }
        di as txt "  k-sensitivity done (`klist', both matching rules)"
    }
}

postclose `P'
postclose `R'
postclose `S'
postclose `K'


*==============================================================================*
* TABLE 2 — primary results, all outcomes
*==============================================================================*

use "results_primary.dta", clear
gen int y = _n
format lvl lvl_lo lvl_hi cum cum_lo cum_hi %6.2f
format trd trd_lo trd_hi %6.3f
format lvl_p trd_p cum_p %6.3f

di as res _n(2) "{hline 78}"
di as res "TABLE 2. Level and trend change, Madinani versus $k matched districts"
di as res "{hline 78}"
list j olab lvl lvl_lo lvl_hi lvl_p trd trd_lo trd_hi trd_p method,            ///
    noobs abbrev(30) sep(0)
di as txt _n "Combined effect at $cum_h months since launch"
list j cum cum_lo cum_hi cum_p, noobs abbrev(30) sep(0)
export excel using "$outdir/table2_primary.xlsx", firstrow(variables) replace

* ---- forest plot of the level changes ---------------------------------------
levelsof y, local(ys)
local ylb ""
foreach i of local ys {
    local L = substr(olab[`i'], 1, 40)
    local ylb `ylb' `i' "`L'"
}

twoway (rcap lvl_lo lvl_hi y, horizontal lcolor(gs8))                          ///
       (scatter y lvl, mcolor(navy) msymbol(O) msize(medsmall)),               ///
    xline(1, lcolor(cranberry) lpattern(dash)) xscale(log)                     ///
    ylabel(`ylb', angle(0) labsize(vsmall)) yscale(reverse) ytitle("")         ///
    xtitle("Level change, IRR (95% CI)")                                       ///
    title("Effect of ProCCM by outcome", size(medium))                         ///
    note("Controlled interrupted time series against the $k matched control districts.", ///
         size(vsmall))                                                         ///
    legend(off) name(forest_primary, replace)
graph export "$outdir/fig5_forest_primary.png", replace width(2400)


*==============================================================================*
* SECONDARY — ranks across outcomes, on one figure
*==============================================================================*

use "results_rank.dta", clear
gen int y = _n
gen double pct = 100 * rank / ndist
format ratio p_emp %6.3f

di as res _n(2) "{hline 78}"
di as res "TABLE 3. Madinani's post:pre ratio and its rank among all districts"
di as res "{hline 78}"
list j olab pre_rate post_rate ratio rank ndist p_emp, noobs abbrev(30) sep(0)
export excel using "$outdir/table3_rank.xlsx", firstrow(variables) replace

levelsof y, local(ys)
local ylb ""
foreach i of local ys {
    local L = substr(olab[`i'], 1, 40)
    local ylb `ylb' `i' "`L'"
}

twoway (scatter y pct, mcolor(navy) msymbol(O) msize(medsmall)),               ///
    xline(5, lcolor(cranberry) lpattern(dash))                                 ///
    xlabel(0(10)100) xtitle("Madinani's rank as a percentile (1 = highest ratio)") ///
    ylabel(`ylb', angle(0) labsize(vsmall)) yscale(reverse) ytitle("")         ///
    title("Secondary analysis: where Madinani ranks, by outcome", size(medium)) ///
    note("Rank of the post- to pre-intervention ratio among all eligible districts." ///
         "Dashed line: the 5th percentile, a one-sided empirical p of 0.05.",   ///
         size(vsmall))                                                         ///
    legend(off) name(rank_all, replace)
graph export "$outdir/fig6_rank_by_outcome.png", replace width(2400)


*==============================================================================*
* SENSITIVITY — k, for the primary outcome
*==============================================================================*

use "results_ksens.dta", clear
format lvl lvl_lo lvl_hi %6.2f
format lvl_p %6.3f
di as res _n(2) "{hline 78}"
di as res "TABLE S. Level change by matching rule and size of the control set"
di as res "{hline 78}"
sort j rule kk
list j rule kk lvl lvl_lo lvl_hi lvl_p method, noobs sepby(j rule)
export excel using "$outdir/tableS_ksensitivity.xlsx", firstrow(variables) replace

preserve
    keep if j == 1 & rule == "rmse"
    twoway (rcap lvl_lo lvl_hi kk, lcolor(gs8))                                ///
           (scatter lvl kk, mcolor(navy) msymbol(O)),                          ///
        yline(1, lpattern(dash) lcolor(gs10))                                  ///
        xtitle("Number of matched control districts (k)")                      ///
        ytitle("Level change, IRR (95% CI)")                                   ///
        title("Sensitivity of the primary estimate to k", size(medium))        ///
        legend(off) name(k_sens, replace)
    graph export "$outdir/figS_k_sensitivity.png", replace width(2000)
restore

*==============================================================================*
* SPECIFICATION — the primary model beside the one that does not extrapolate
*
* Two rows per outcome, side by side, with the ratio between them. That ratio is
* the whole question: 1.0 means the arm-specific pre-intervention trend is doing
* nothing and the parallel-trends violation is immaterial; well below 1 means
* the primary estimate is carrying Madinani's steeper pre-intervention decline
* into the counterfactual, and the honest headline is somewhere between the two.
*==============================================================================*

* Built by two renames and a merge rather than by reshape. reshape is the
* natural command here, but it refuses outright on anything still carrying mi
* metadata and it is fussy about string i() variables; a merge has neither
* problem and the result is identical.
use "results_sens.dta", clear
if _N > 0 {
    keep j olab analysis method lvl lvl_lo lvl_hi lvl_p cum cum_lo cum_hi cum_p

    tempfile nx
    local havenx = 0
    preserve
        keep if analysis == "no_extrap"
        if _N > 0 {
            drop analysis olab
            rename (method lvl lvl_lo lvl_hi lvl_p cum cum_lo cum_hi cum_p)     ///
                   (methodno_extrap lvlno_extrap lvl_lono_extrap                ///
                    lvl_hino_extrap lvl_pno_extrap cumno_extrap                 ///
                    cum_lono_extrap cum_hino_extrap cum_pno_extrap)
            save `nx'
            local havenx = 1
        }
    restore

    keep if analysis == "primary"
    drop analysis
    rename (method lvl lvl_lo lvl_hi lvl_p cum cum_lo cum_hi cum_p)             ///
           (methodprimary lvlprimary lvl_loprimary lvl_hiprimary lvl_pprimary   ///
            cumprimary cum_loprimary cum_hiprimary cum_pprimary)
    if `havenx' merge 1:1 j using `nx', keep(match master using) nogen
    sort j

    capture confirm variable lvlno_extrap
    if _rc == 0 {
        gen double lvl_ratio = lvlno_extrap / lvlprimary
        gen double cum_ratio = cumno_extrap / cumprimary
        format lvl* cum* %6.2f
        format lvl_pprimary lvl_pno_extrap cum_pprimary cum_pno_extrap %6.3f

        di as res _n(2) "{hline 78}"
        di as res "TABLE S. Level change with and without extrapolation of the"
        di as res "         arm-specific pre-intervention trend"
        di as res "{hline 78}"
        di as txt "primary   : the reported model, each arm with its own pre-trend"
        di as txt "no_extrap : tr_t dropped, both arms sharing one pre-trend"
        di as txt "lvl_ratio : no_extrap / primary. Near 1 means the assumption"
        di as txt "            is not carrying the estimate."
        list j olab lvlprimary lvl_pprimary lvlno_extrap lvl_pno_extrap         ///
            lvl_ratio, noobs abbrev(28) sep(0)
        di as txt _n "Combined effect at $cum_h months, both specifications"
        list j cumprimary cumno_extrap cum_ratio, noobs abbrev(28) sep(0)

        * ---- the same thing as a figure, which is how a referee will read it --
        gen int y = _n
        levelsof y, local(ys)
        local ylb ""
        foreach i of local ys {
            local L = substr(olab[`i'], 1, 40)
            local ylb `ylb' `i' "`L'"
        }
        gen double yb = y + 0.18
        twoway (rcap lvl_loprimary lvl_hiprimary y, horizontal lcolor(navy%50)) ///
               (scatter y lvlprimary, mcolor(navy) msymbol(O) msize(small))     ///
               (rcap lvl_lono_extrap lvl_hino_extrap yb,                        ///
                    horizontal lcolor(cranberry%50))                            ///
               (scatter yb lvlno_extrap, mcolor(cranberry) msymbol(T)           ///
                    msize(small)),                                              ///
            xline(1, lcolor(gs8) lpattern(dash)) xscale(log)                    ///
            ylabel(`ylb', angle(0) labsize(vsmall)) yscale(reverse) ytitle("")  ///
            xtitle("Level change, IRR (95% CI)")                                ///
            legend(order(2 "Primary (arm-specific pre-trend)"                   ///
                         4 "Shared pre-trend (no extrapolation)")               ///
                   rows(2) size(vsmall))                                        ///
            title("Does the pre-intervention trend carry the estimate?",        ///
                  size(medium))                                                 ///
            name(spec_cmp, replace)
        graph export "$outdir/figS_specification.png", replace width(2400)
        drop y yb
    }
    export excel using "$outdir/tableS_specification.xlsx",                     ///
        firstrow(variables) replace
    save "results_spec_wide.dta", replace
}
else di as err _n "results_sens.dta is empty — no specification comparison."

di as res _n(2) "Done. Results in $outdir and in results_*.dta"
di as res "Next:  do proccm_03_supplementary.do"
