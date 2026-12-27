*==============================================================================*
* ProCCM Côte d'Ivoire — 05. HOW DOES THE ESTIMATE DEPEND ON k?
*
* The sensitivity analysis that asks whether the effect estimate is an artefact
* of choosing 20 matched control districts. It refits the primary CITS with
* control sets of increasing size, from the 5 districts closest to Madinani's
* pre-intervention trajectory out to all eligible districts, under both
* matching rules, and plots the level change against k.
*
* This runs on its own: it needs only analysis_panel.dta from file 01. Use it
* when file 02 was run with do_ksens = 0, or to re-run this piece alone.
*
*     do proccm_00_setup.do
*     do proccm_05_ksensitivity.do
*
* Report the resulting table whatever it shows. Choosing k after seeing the
* estimates would invalidate the analysis; fixing k in advance and showing the
* estimate is stable across k is what makes it credible.
*==============================================================================*

version 19
clear
set more off

if "$k" == "" {
    di as err "Settings not loaded. Run:  do proccm_00_setup.do"
    exit 198
}
run proccm_tools.do

*------------------------------------------------------------------------------
* Which outcomes, and which k values
*------------------------------------------------------------------------------
* "1" = the primary outcome only (fast, and the one the paper reports)
* "all" = every outcome in the setup table
local which "1"
local klist "$k_list"

use "analysis_panel.dta", clear


*==============================================================================*
* Guard: are the matching ranks actually in the panel?
*
* This is the failure that produces an empty table. If mrank_rmse did not come
* through the merge in file 01, inrange(mrank_rmse, 2, k+1) is always false,
* every sensitivity sample is Madinani on its own, and every fit returns
* nothing — with no error message anywhere.
*==============================================================================*

foreach v in mrank_rmse mrank_ls insample tr {
    capture confirm variable `v'
    if _rc {
        di as err "`v' is not in analysis_panel.dta."
        di as err "Re-run file 01 — the merge that adds the matching ranks did"
        di as err "not happen, and no sensitivity analysis can run without it."
        exit 111
    }
}

di as res _n "{hline 78}"
di as res "How many districts does each k actually select?"
di as res "{hline 78}"
egen byte _tag = tag(did)
foreach rule in rmse ls {
    foreach kk of local klist {
        qui count if _tag & inrange(mrank_`rule', 2, `kk' + 1)
        di as txt "  rule `rule', k = " %3.0f `kk' ":  " %3.0f r(N) " control districts"
        if r(N) == 0 {
            di as err "  -> zero districts selected. mrank_`rule' is present but"
            di as err "     empty or out of range; check file 01's Part D."
        }
    }
}
qui count if _tag
di as txt "  all eligible districts in the panel: " r(N)
drop _tag


*==============================================================================*
* Refit across k
*==============================================================================*

tempname K
postfile `K' int j str4 rule int kk int ncontrol str8 method                    ///
    double(lvl lvl_lo lvl_hi lvl_p trd trd_lo trd_hi trd_p)                     ///
    using "results_ksens.dta", replace

local outlist "`which'"
if "`which'" == "all" {
    local outlist ""
    forvalues i = 1/$n_out {
        local outlist "`outlist' `i'"
    }
}

foreach j of local outlist {

    local spec "${out`j'}"
    gettoken cvar spec : spec
    gettoken pvar spec : spec
    local olab = strtrim("`spec'")

    di as res _n(2) "{hline 78}"
    di as res "OUTCOME `j': `olab'"
    di as res "{hline 78}"

    capture confirm variable `cvar'
    if _rc {
        di as err "  `cvar' not found — skipped"
        continue
    }

    pc_outcome, count(`cvar') denom(`pvar')

    qui su elig_j if tr, meanonly
    if r(mean) == 0 {
        di as err "  Madinani not eligible for this outcome — skipped"
        continue
    }

    foreach rule in rmse ls {
        foreach kk of local klist {

            capture drop insamp_k
            gen byte insamp_k = tr | inrange(mrank_`rule', 2, `kk' + 1)

            egen byte _tag = tag(did)
            qui count if _tag & insamp_k & !tr & elig_j
            local nc = r(N)
            drop _tag

            if `nc' < 2 {
                di as err "  rule `rule', k = `kk': only `nc' usable control" ///
                    " districts — not fitted"
                capture drop insamp_k
                continue
            }

            pc_fit `cvar' lcnt "$CITS_RHS" "if insamp_k & elig_j"               ///
                tr_post tr_tsince quiet

            local mm "`r(method)'"
            local b1 = r(b1)
            local s1 = r(se1)
            local b2 = r(b2)
            local s2 = r(se2)

            if "`mm'" == "none" {
                di as err "  rule `rule', k = `kk' (`nc' controls): model failed"
            }
            else {
                di as txt "  rule `rule', k = " %3.0f `kk' " (" %3.0f `nc'      ///
                    " controls):  IRR " %5.2f exp(`b1') "  ("                   ///
                    %5.2f exp(`b1'-1.96*`s1') " to " %5.2f exp(`b1'+1.96*`s1')  ///
                    ")  [`mm']"
                post `K' (`j') ("`rule'") (`kk') (`nc') ("`mm'")                ///
                    (exp(`b1')) (exp(`b1'-1.96*`s1')) (exp(`b1'+1.96*`s1'))     ///
                    (2*normal(-abs(`b1'/`s1')))                                 ///
                    (exp(`b2')) (exp(`b2'-1.96*`s2')) (exp(`b2'+1.96*`s2'))     ///
                    (2*normal(-abs(`b2'/`s2')))
            }
            capture drop insamp_k
        }
    }
}
postclose `K'


*==============================================================================*
* Table and figure
*==============================================================================*

use "results_ksens.dta", clear
if _N == 0 {
    di as err _n "No rows. Read the district counts printed above: if every k"
    di as err "selected zero controls the matching ranks are the problem; if"
    di as err "they selected districts but every model failed, the problem is"
    di as err "the model, and the log will say which."
    exit 2000
}

sort j rule kk
format lvl lvl_lo lvl_hi trd trd_lo trd_hi %6.2f
format lvl_p trd_p %6.3f

di as res _n(2) "{hline 78}"
di as res "TABLE S. Level change by size of the matched control set"
di as res "{hline 78}"
list j rule kk ncontrol lvl lvl_lo lvl_hi lvl_p method, noobs sepby(j rule)
export excel using "$outdir/tableS_ksensitivity.xlsx", firstrow(variables) replace

* ---- the figure: both matching rules on one panel ---------------------------
preserve
    keep if j == 1
    qui count
    if r(N) > 0 {
        * offset the two rules slightly so the intervals do not overlie
        gen double kpos = kk + cond(rule == "ls", 0.8, -0.8)

        * reference line at the pre-specified analysis
        qui su lvl if kk == $k & rule == "$matchon", meanonly
        local kref = r(mean)

        * x-axis ticks taken from the k values actually used
        local xlb ""
        foreach kk of local klist {
            local xlb `xlb' `kk'
        }

        twoway (rcap lvl_lo lvl_hi kpos if rule == "rmse", lcolor(navy%60))     ///
               (scatter lvl kpos if rule == "rmse",                             ///
                    mcolor(navy) msymbol(O) msize(medsmall))                     ///
               (rcap lvl_lo lvl_hi kpos if rule == "ls", lcolor(cranberry%60))  ///
               (scatter lvl kpos if rule == "ls",                               ///
                    mcolor(cranberry) msymbol(T) msize(medsmall)),               ///
            yline(1, lpattern(dash) lcolor(gs10))                               ///
            yline(`kref', lpattern(shortdash) lcolor(gs13))                     ///
            xscale(log) xlabel(`xlb', labsize(small))                           ///
            xtitle("Number of matched control districts (k)")                   ///
            ytitle("Level change, IRR (95% CI)")                                ///
            legend(order(2 "Matched on trajectory" 4 "Matched on level and slope") ///
                   rows(1) size(small))                                          ///
            title("Sensitivity of the estimated effect to k", size(medium))     ///
            note("k = 101 uses every eligible district, i.e. no matching at all." ///
                 "The pre-specified analysis uses k = $k.", size(vsmall))        ///
            name(k_sens, replace)
        graph export "$outdir/figS_k_sensitivity.png", replace width(2400)

        * the same thing for the trend change
        twoway (rcap trd_lo trd_hi kpos if rule == "rmse", lcolor(navy%60))     ///
               (scatter trd kpos if rule == "rmse",                             ///
                    mcolor(navy) msymbol(O) msize(medsmall))                     ///
               (rcap trd_lo trd_hi kpos if rule == "ls", lcolor(cranberry%60))  ///
               (scatter trd kpos if rule == "ls",                               ///
                    mcolor(cranberry) msymbol(T) msize(medsmall)),               ///
            yline(1, lpattern(dash) lcolor(gs10))                               ///
            xscale(log) xlabel(`xlb', labsize(small))                           ///
            xtitle("Number of matched control districts (k)")                   ///
            ytitle("Trend change, IRR per month (95% CI)")                      ///
            legend(order(2 "Matched on trajectory" 4 "Matched on level and slope") ///
                   rows(1) size(small))                                          ///
            title("Sensitivity of the trend change to k", size(medium))         ///
            name(k_sens_trend, replace)
        graph export "$outdir/figS_k_sensitivity_trend.png", replace width(2400)
    }
restore

*------------------------------------------------------------------------------
* What to look for
*
* A flat line means the estimate is a property of the data, not of k, and the
* choice of 20 can be defended in one sentence.
*
* A line that rises as k falls means the estimate depends on keeping only the
* districts most similar to Madinani. That is not fatal — it is what matching is
* for — but it must be shown, and the k = 101 point (no matching at all) should
* be reported in the text as the most conservative estimate.
*
* Intervals that widen sharply at small k are expected: fewer control districts,
* less information about the counterfactual.
*
* If the two rules diverge, say so. Agreement between two matching criteria
* chosen on different grounds is worth more than either on its own.
*------------------------------------------------------------------------------

di as res _n(2) "Done."
di as txt "  $outdir/tableS_ksensitivity.xlsx"
di as txt "  $outdir/figS_k_sensitivity.png"
di as txt "  $outdir/figS_k_sensitivity_trend.png"
