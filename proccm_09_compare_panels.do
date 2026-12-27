*==============================================================================*
* ProCCM Côte d'Ivoire — 09. THE COMPLETENESS SENSITIVITY, AND WHAT THE
*                            IMPUTATION COSTS
*
* Run ONCE, after both passes of the master have finished. It reads the per-panel
* copies of the results and assembles the two comparisons that cannot be made
* inside a single pass:
*
*   PART A  Full panel against nearly-complete panel.
*           This is the completeness sensitivity. The full panel imputes every
*           gap and every extreme value; the nearly-complete panel keeps only
*           facilities that reported at least $nc_minpct% of their months with no
*           gap longer than $nc_maxgap, so almost nothing in it is imputed. If
*           the two agree, the imputation is not making the result. The old
*           within-panel completeness filter could not show this: after
*           imputation every district has every month, so it removed nothing and
*           reproduced the primary estimate exactly.
*
*   PART B  Averaged panel against the estimates pooled over imputations.
*           Same data, same model; the difference is whether the interval
*           includes the uncertainty created by filling the gaps. The ratio of
*           the two interval widths is the honest answer to "how much is the
*           imputation carrying?", alongside the fmi F3 reports.
*
*   PART C  Do the two panels pick the same control districts?
*
* Prerequisites: proccm_run_facility.do has completed both passes, so that
*                results_primary_full.dta, results_primary_nc.dta and, where F3
*                ran, results_primary_mi_full.dta / _nc.dta all exist.
*
*     do proccm_00_setup.do
*     do proccm_F0_setup.do
*     do proccm_09_compare_panels.do
*==============================================================================*

version 19
clear
set more off

if "$k" == "" {
    di as err "Settings not loaded. Run:  do proccm_00_setup.do"
    exit 198
}

global outdir "output_compare"
capture mkdir "$outdir"


*==============================================================================*
* PART A — full panel against nearly-complete panel
*==============================================================================*

local havea = 1
foreach s in full nc {
    capture confirm file "results_primary_`s'.dta"
    if _rc {
        di as err "results_primary_`s'.dta not found — run the `s' pass first."
        local havea = 0
    }
}

if `havea' {

    use "results_primary_full.dta", clear
    keep j olab lvl lvl_lo lvl_hi lvl_p cum cum_lo cum_hi cum_p ndist nobs method
    rename (lvl lvl_lo lvl_hi lvl_p cum cum_lo cum_hi cum_p ndist nobs method)  ///
           (f_lvl f_lo f_hi f_p f_cum f_clo f_chi f_cp f_nd f_no f_meth)
    tempfile pfull
    save `pfull'

    use "results_primary_nc.dta", clear
    keep j olab lvl lvl_lo lvl_hi lvl_p cum cum_lo cum_hi cum_p ndist nobs method
    rename (lvl lvl_lo lvl_hi lvl_p cum cum_lo cum_hi cum_p ndist nobs method)  ///
           (n_lvl n_lo n_hi n_p n_cum n_clo n_chi n_cp n_nd n_no n_meth)
    drop olab

    merge 1:1 j using `pfull', keep(match master using) nogen
    sort j

    * How far apart are they, relative to how precisely either is estimated?
    * A ratio of 1.3 means little when the interval spans a factor of three, and
    * a great deal when it spans 10%. Scaling the log difference by the primary
    * standard error says which case this is.
    gen double ratio = n_lvl / f_lvl
    gen double f_se  = (ln(f_hi) - ln(f_lo)) / (2*1.96)
    gen double zdiff = (ln(n_lvl) - ln(f_lvl)) / f_se

    format f_lvl f_lo f_hi n_lvl n_lo n_hi ratio %6.2f
    format f_p n_p %6.3f
    format zdiff %6.2f

    di as res _n(2) "{hline 78}"
    di as res "TABLE S. Completeness sensitivity: every facility (imputed) against"
    di as res "         facilities reporting >= $nc_minpct% of months (barely imputed)"
    di as res "{hline 78}"
    di as txt "ratio : nearly-complete / full. zdiff : the same difference in"
    di as txt "        standard errors of the full-panel estimate. Beyond about"
    di as txt "        0.5 the two panels are telling different stories."
    list j olab f_lvl f_lo f_hi n_lvl n_lo n_hi ratio zdiff,                    ///
        noobs abbrev(26) sep(0)

    qui count if abs(zdiff) > 0.5 & !missing(zdiff)
    di as txt _n "  outcomes where the panels differ by more than 0.5 SE: " r(N)
    qui su n_nd, meanonly
    local ndnc = r(mean)
    qui su f_nd, meanonly
    di as txt "  districts in the model, mean: full " %5.1f r(mean)             ///
        ", nearly-complete " %5.1f `ndnc'

    export excel using "$outdir/tableS_completeness_panels.xlsx",               ///
        firstrow(variables) replace
    save "results_panelcomp.dta", replace

    * ---- the figure ----------------------------------------------------------
    gen int y = _n
    levelsof y, local(ys)
    local ylb ""
    foreach i of local ys {
        local L = substr(olab[`i'], 1, 40)
        local ylb `ylb' `i' "`L'"
    }
    gen double yb = y + 0.18

    twoway (rcap f_lo f_hi y, horizontal lcolor(navy%50))                       ///
           (scatter y f_lvl, mcolor(navy) msymbol(O) msize(small))              ///
           (rcap n_lo n_hi yb, horizontal lcolor(forest_green%50))              ///
           (scatter yb n_lvl, mcolor(forest_green) msymbol(S) msize(small)),    ///
        xline(1, lcolor(gs8) lpattern(dash)) xscale(log)                        ///
        ylabel(`ylb', angle(0) labsize(vsmall)) yscale(reverse) ytitle("")      ///
        xtitle("Level change, IRR (95% CI)")                                    ///
        legend(order(2 "All facilities, imputed"                                ///
                     4 "Nearly complete facilities only") rows(2) size(vsmall)) ///
        title("Completeness sensitivity", size(medium))                         ///
        note("The nearly-complete panel keeps facilities reporting at least $nc_minpct% of" ///
             "their months with no gap longer than $nc_maxgap, so it is imputed almost nowhere.", ///
             size(vsmall))                                                      ///
        name(panel_cmp, replace)
    graph export "$outdir/figS_completeness_panels.png", replace width(2400)
}


*==============================================================================*
* PART B — what the imputation adds to the interval
*==============================================================================*

foreach s in full nc {

    capture confirm file "results_primary_mi_`s'.dta"
    if _rc {
        di as err _n "results_primary_mi_`s'.dta not found — F3 did not run on"
        di as err "the `s' panel, so the `s' intervals exclude imputation"
        di as err "uncertainty and are too narrow."
        continue
    }
    capture confirm file "results_primary_`s'.dta"
    if _rc continue

    use "results_primary_`s'.dta", clear
    keep j olab lvl lvl_lo lvl_hi lvl_p
    rename (lvl lvl_lo lvl_hi lvl_p) (a_lvl a_lo a_hi a_p)
    tempfile avg
    save `avg'

    use "results_primary_mi_`s'.dta", clear
    keep j lvl lvl_lo lvl_hi lvl_p fmi_lvl fmi_cum m_ok
    rename (lvl lvl_lo lvl_hi lvl_p) (p_lvl p_lo p_hi p_p)
    merge 1:1 j using `avg', keep(match master using) nogen
    sort j

    gen double est_ratio = p_lvl / a_lvl
    gen double wid_ratio = (ln(p_hi) - ln(p_lo)) / (ln(a_hi) - ln(a_lo))

    format a_lvl a_lo a_hi p_lvl p_lo p_hi est_ratio wid_ratio %6.2f
    format a_p p_p fmi_lvl fmi_cum %6.3f

    di as res _n(2) "{hline 78}"
    di as res "TABLE S. Averaged panel against Rubin's rules — `s' panel"
    di as res "{hline 78}"
    di as txt "wid_ratio : how much wider the pooled interval is. 1.00 means the"
    di as txt "            imputation adds nothing; fmi says the same on the"
    di as txt "            variance scale."
    list j olab a_lvl a_lo a_hi p_lvl p_lo p_hi wid_ratio fmi_lvl,              ///
        noobs abbrev(26) sep(0)

    qui su wid_ratio, meanonly
    di as txt _n "  mean interval widening: " %5.2f r(mean)
    qui su fmi_lvl, meanonly
    di as txt "  mean fraction of variance from imputation: " %5.3f r(mean)
    qui count if fmi_lvl > 0.3 & !missing(fmi_lvl)
    if r(N) > 0 {
        di as err "  " r(N) " outcomes have fmi above 0.3 — for those the"
        di as err "  imputation carries a large share of the uncertainty and"
        di as err "  the nearly-complete panel is the more important estimate."
    }

    export excel using "$outdir/tableS_pooling_`s'.xlsx",                       ///
        firstrow(variables) replace
    save "results_pooling_`s'.dta", replace
}


*==============================================================================*
* PART C — do the two panels choose the same controls?
*==============================================================================*

local havec = 1
foreach s in full nc {
    capture confirm file "matched_controls_`s'.dta"
    if _rc local havec = 0
}

if `havec' {
    use "matched_controls_full.dta", clear
    keep dname matched ismad
    rename matched m_full
    tempfile mf
    save `mf'

    use "matched_controls_nc.dta", clear
    keep dname matched
    rename matched m_nc
    merge 1:1 dname using `mf', keep(match master using) nogen
    foreach v in m_full m_nc {
        replace `v' = 0 if missing(`v')
    }

    qui count if m_full == 1 & m_nc == 1
    local both = r(N)
    di as res _n(2) "{hline 78}"
    di as res "Matched control districts, full panel against nearly-complete"
    di as res "{hline 78}"
    di as txt "  chosen by both panels: `both' of $k"
    tab m_full m_nc

    di as txt _n "  districts chosen by one panel only"
    list dname m_full m_nc if m_full != m_nc, noobs abbrev(28) sep(0)
}


di as res _n(2) "Done."
di as txt "  $outdir/tableS_completeness_panels.xlsx   the completeness sensitivity"
di as txt "  $outdir/tableS_pooling_<panel>.xlsx       what the imputation costs"
di as txt "  $outdir/figS_completeness_panels.png"

*==============================================================================*
* HOW TO REPORT THIS
*
* One sentence in the Methods: "As a sensitivity analysis the whole pipeline was
* repeated on a panel restricted to facilities reporting at least $nc_minpct% of
* the months in their active window with no gap longer than $nc_maxgap
* consecutive months, in which almost no value is imputed."
*
* One sentence in the Results, with the number from PART A: either "estimates
* from the nearly-complete panel were within X% of the primary estimates for all
* outcomes", or, if they are not, which outcomes moved and in which direction.
*
* The fmi from PART B goes in the supplement. It is the number a statistically
* minded referee asks for, and reporting it unprompted is cheaper than being
* asked.
*==============================================================================*
