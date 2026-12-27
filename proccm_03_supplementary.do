*==============================================================================*
* ProCCM Côte d'Ivoire — 03. SUPPLEMENTARY CHECKS ON THE MATCHED CONTROL SET
*
*   PART H  Per-outcome test of the parallel-trends assumption, using the ONE
*           matched control set selected on the primary outcome.
*
*   PART I  Per-outcome re-matching, as a SENSITIVITY analysis only. Each
*           outcome gets its own k nearest districts, the model is refitted on
*           that set, and the estimate is put beside the one from the fixed set.
*           Also reports how far the sets overlap.
*
* The estimate reported in the paper is always the fixed-set one, decided in
* advance. The re-matched column shows what a different, equally defensible
* rule would have given. Choosing between them after seeing both is exactly
* what the design exists to prevent.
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

gen byte nsel = 0                       // how many outcomes select each district

tempname P
tempfile mset
postfile `P' int j str32 cname str80 olab                                      ///
    str8 method_pt double(pt pt_lo pt_hi pt_p)                                 ///
    str8 method_fx double(fx fx_lo fx_hi fx_p)                                 ///
    str8 method_ow double(ow ow_lo ow_hi ow_p)                                 ///
    int(n_overlap n_own) using "results_supp.dta", replace


forvalues j = 1/$n_out {

    local spec "${out`j'}"
    gettoken cvar spec : spec
    gettoken pvar spec : spec
    local olab = strtrim("`spec'")

    di as res _n(2) "{hline 78}"
    di as res "OUTCOME `j' of $n_out: `olab'"
    di as res "{hline 78}"

    capture confirm variable `cvar'
    if _rc continue
    capture confirm variable `pvar'
    if _rc continue

    pc_outcome, count(`cvar') denom(`pvar')

    qui su elig_j if tr, meanonly
    if r(mean) == 0 {
        di as err "  Madinani not eligible for this outcome — skipped"
        continue
    }


    *==========================================================================*
    * PART H — does the FIXED matched set satisfy parallel trends here?
    *
    * Pre-intervention period only. exp(tr_tc) is the ratio of Madinani's
    * monthly pre-intervention trend to the matched controls'. Near 1 with a CI
    * spanning it is what the design requires; anything else is a warning that
    * must be reported for that outcome, not buried.
    *==========================================================================*
    di as txt _n "  PART H: differential pre-intervention trend, fixed control set"
    pc_fit `cvar' lcnt "$PRET_RHS" "if pre & insample & elig_j" tr_tc "" quiet

    local mpt "`r(method)'"
    local pb  = r(b1)
    local ps  = r(se1)
    if "`mpt'" != "none" {
        di as res "    trend ratio = " %6.4f exp(`pb')                          ///
            "  (" %6.4f exp(`pb'-1.96*`ps') " to " %6.4f exp(`pb'+1.96*`ps')   ///
            "),  p = " %5.3f 2*normal(-abs(`pb'/`ps')) "   [`mpt']"
    }
    else di as err "    pre-trend model failed"


    *==========================================================================*
    * PART I(a) — re-match on THIS outcome
    *
    * Exactly the algorithm of Part C of file 01, applied to this outcome's own
    * pre-intervention series.
    *==========================================================================*
    foreach v in mrank_j rmse_j own_j insample_own {
        capture drop `v'
    }

    preserve
        keep if pre & !missing(lrate) & matchok
        qui regress lrate i.month
        predict double ds, resid
        if $keeplevel == 0 {
            bysort did (ym): egen double dmean = mean(ds)
            gen double shape = ds - dmean
        }
        else {
            gen double shape = ds
        }
        bysort ym: egen double shape_mad = max(cond(tr, shape, .))
        gen double sqdiff = (shape - shape_mad)^2
        collapse (mean) msd = sqdiff (count) n_match = sqdiff, by(did)
        gen double rmse_j = sqrt(msd)
        drop if n_match < $min_pre
        gsort rmse_j
        gen int mrank_j = _n
        keep did mrank_j rmse_j
        save `mset', replace
    restore
    merge m:1 did using `mset', keep(master match) nogen

    gen byte own_j = inrange(mrank_j, 2, $k + 1)
    gen byte insample_own = tr | own_j
    replace nsel = nsel + own_j if tr == 0

    egen byte _tag = tag(did)
    qui count if _tag & own_j
    local n_own = r(N)
    qui count if _tag & own_j & matched
    local n_ovl = r(N)
    drop _tag
    di as res "  PART I: own matched set `n_own' districts, "                   ///
        "`n_ovl' of them also in the fixed set"

    preserve
        keep if own_j | tr
        contract dname mrank_j rmse_j matched
        gsort mrank_j
        di as txt "  nearest districts on this outcome (matched = in the fixed set)"
        list mrank_j dname rmse_j matched, noobs abbrev(26) sep(0)
    restore


    *==========================================================================*
    * PART I(b) — the CITS on each control set, same eligibility filter
    *==========================================================================*
    pc_fit `cvar' lcnt "$CITS_RHS" "if insample & elig_j" tr_post "" quiet
    local mfx "`r(method)'"
    local fb  = r(b1)
    local fs  = r(se1)

    pc_fit `cvar' lcnt "$CITS_RHS" "if insample_own & elig_j" tr_post "" quiet
    local mow "`r(method)'"
    local ob  = r(b1)
    local os  = r(se1)

    di as res "    level change, fixed set      " %6.2f exp(`fb')
    di as res "    level change, re-matched set " %6.2f exp(`ob')

    post `P' (`j') ("`cvar'") ("`olab'")                                        ///
        ("`mpt'") (exp(`pb')) (exp(`pb'-1.96*`ps')) (exp(`pb'+1.96*`ps'))       ///
                  (2*normal(-abs(`pb'/`ps')))                                   ///
        ("`mfx'") (exp(`fb')) (exp(`fb'-1.96*`fs')) (exp(`fb'+1.96*`fs'))       ///
                  (2*normal(-abs(`fb'/`fs')))                                   ///
        ("`mow'") (exp(`ob')) (exp(`ob'-1.96*`os')) (exp(`ob'+1.96*`os'))       ///
                  (2*normal(-abs(`ob'/`os')))                                   ///
        (`n_ovl') (`n_own')
}
postclose `P'


*==============================================================================*
* How stable is the matched set across outcomes?
*
* Heavy overlap means per-outcome matching is a distinction without a
* difference and the fixed set is easy to defend. Little overlap means the
* opposite, and the rank analysis — which needs no control group — carries more
* of the argument.
*==============================================================================*

preserve
    egen byte _tag = tag(did)
    keep if _tag & tr == 0

    qui count if nsel > 0
    di as res _n "Distinct control districts used by at least one outcome: " r(N)
    di as txt "(a single fixed set uses exactly $k)"

    di as txt _n "Number of outcomes selecting each district"
    tabulate nsel

    gsort -nsel
    di as txt _n "Districts selected for the most outcomes"
    list dname nsel matched in 1/`=min(15, _N)', noobs abbrev(26) sep(0)

    twoway (histogram nsel if nsel > 0, discrete frequency                      ///
                fcolor(navy%40) lcolor(navy)),                                  ///
        xtitle("Number of outcomes for which the district is selected")         ///
        ytitle("Number of districts")                                           ///
        title("Stability of the matched set across outcomes", size(medium))     ///
        note("Districts selected for no outcome are omitted.", size(vsmall))    ///
        legend(off) name(sel_freq, replace)
    graph export "$outdir/figS_matchset_stability.png", replace width(2000)
restore


*==============================================================================*
* TABLES AND FIGURES
*==============================================================================*

use "results_supp.dta", clear
gen int y = _n
gen byte pt_flag = (pt_lo > 1 | pt_hi < 1) & !missing(pt_lo)
gen double shift = ow / fx

format pt pt_lo pt_hi fx fx_lo fx_hi ow ow_lo ow_hi shift %6.2f
format pt_p fx_p ow_p %6.3f

di as res _n(2) "{hline 78}"
di as res "TABLE S(H). Pre-intervention trend ratio, Madinani versus the fixed"
di as res "matched control set, by outcome. 1.00 = parallel."
di as res "{hline 78}"
list j olab pt pt_lo pt_hi pt_p method_pt, noobs abbrev(34) sep(0)
export excel j olab pt pt_lo pt_hi pt_p method_pt                              ///
    using "$outdir/tableS_pretrend_by_outcome.xlsx",                           ///
    firstrow(variables) replace

qui count if pt_flag
local nflag = r(N)
di as txt _n "Outcomes whose pre-intervention trend ratio excludes 1: `nflag'"
if `nflag' > 0 {
    di as txt "For these, the fixed control set does not satisfy parallel"
    di as txt "trends. Say so in the Results and give the re-matched estimate."
    list j olab pt pt_lo pt_hi if pt_flag, noobs abbrev(34) sep(0)
}

di as res _n(2) "{hline 78}"
di as res "TABLE S(I). Level change from the fixed matched set and from a"
di as res "control set re-matched on each outcome."
di as res "{hline 78}"
list j olab fx fx_lo fx_hi fx_p ow ow_lo ow_hi ow_p n_overlap,                 ///
    noobs abbrev(30) sep(0)
export excel j olab fx fx_lo fx_hi fx_p ow ow_lo ow_hi ow_p n_overlap          ///
    using "$outdir/tableS_matching_sensitivity.xlsx",                          ///
    firstrow(variables) replace

qui su shift
di as txt _n "Re-matched estimate divided by fixed-set estimate:"
di as txt "  median " %5.2f r(p50) "   min " %5.2f r(min) "   max " %5.2f r(max)
qui su n_overlap
di as txt "Overlap with the fixed set: median " %4.1f r(p50) " of $k districts"

* ---- forest plot of the pre-trend ratios ------------------------------------
levelsof y, local(ys)
local ylb ""
foreach i of local ys {
    local L = substr(olab[`i'], 1, 36)
    local ylb `ylb' `i' "`L'"
}

twoway (rcap pt_lo pt_hi y, horizontal lcolor(gs8))                            ///
       (scatter y pt, mcolor(navy) msymbol(O) msize(medsmall)),                ///
    xline(1, lcolor(cranberry) lpattern(dash)) xscale(log)                     ///
    ylabel(`ylb', angle(0) labsize(vsmall)) yscale(reverse) ytitle("")         ///
    xtitle("Pre-intervention trend ratio, Madinani : matched controls")        ///
    title("Parallel trends by outcome, fixed matched control set", size(medium)) ///
    note("To the right of the dashed line: Madinani rising faster than its controls" ///
         "before ProCCM began.", size(vsmall))                                 ///
    legend(off) name(pretrend_forest, replace)
graph export "$outdir/figS_pretrend_by_outcome.png", replace width(2400)

* ---- does the matching choice move the estimate? ----------------------------
qui su fx
local lo = min(r(min), 0.8)
qui su ow
local hi = max(r(max), 1.2)

twoway (function y = x, range(`lo' `hi') lcolor(gs10) lpattern(dash))          ///
       (scatter ow fx, mcolor(navy) msymbol(O)                                 ///
            mlabel(j) mlabsize(vsmall) mlabposition(3) mlabcolor(gs6)),        ///
    xtitle("Level change (IRR), fixed matched control set")                    ///
    ytitle("Level change (IRR), control set re-matched on the outcome")        ///
    title("Sensitivity to outcome-specific matching", size(medium))            ///
    note("On the dashed line: the matching choice makes no difference."        ///
         "Numbers index the outcomes in Table S(I).", size(vsmall))            ///
    legend(off) name(match_sens, replace)
graph export "$outdir/figS_matching_sensitivity.png", replace width(2200)

di as res _n(2) "Done. results_supp.dta and three figures in $outdir"
