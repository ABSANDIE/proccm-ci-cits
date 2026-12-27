*==============================================================================*
* ProCCM Côte d'Ivoire — F3. THE CITS ACROSS IMPUTATIONS, COMBINED BY RUBIN'S
*                            RULES
*
* The matched control set is fixed — chosen once, on the averaged panel, by
* file 01 — and the model is then fitted separately in each of the $M imputed
* panels. The estimates are combined with Rubin's rules, so the reported
* interval includes the uncertainty created by the imputation as well as the
* sampling uncertainty within each imputed dataset.
*
* Why the matching is not repeated per imputation: if each imputation had its
* own control districts, the $M estimates would not be estimates of the same
* quantity, and averaging them would mean nothing. Rubin's rules assume the
* same estimand throughout.
*
* Writes results_primary_mi.dta with exactly the columns results_primary.dta
* has, so proccm_08_manuscript_tables.do reads it without modification.
*
* Prerequisites:
*     do proccm_00_setup.do        <- with data = all_outcomes_panel_<x>.dta
*     do proccm_F0_setup.do
*     do proccm_01_prepare_match.do    (fixes the matched control set)
*     do proccm_F3_mi_cits.do
*==============================================================================*

version 19
clear
set more off

if "$k" == "" | "$M" == "" {
    di as err "Run proccm_00_setup.do and proccm_F0_setup.do first."
    exit 198
}
run proccm_tools.do

*------------------------------------------------------------------------------
* Which of the two imputed panels
*------------------------------------------------------------------------------
* Set global mi_samp to "full" or "nc" before running this file; it defaults
* to "full" so that the file still works on its own.
if "$mi_samp" == "" global mi_samp "full"
local samp "$mi_samp"

* Pool the no-extrapolation specification alongside the primary one, so that the
* two columns the manuscript sets side by side come from the same estimator. It
* doubles the number of model fits; set to 0 for a faster pass, and file 08 then
* takes the comparison from the averaged panel instead.
if "$do_nox_mi" == "" global do_nox_mi = 1

capture confirm file "district_mi_`samp'.dta"
if _rc {
    di as err "district_mi_`samp'.dta not found — run F2."
    exit 601
}
capture confirm file "matched_controls.dta"
if _rc {
    di as err "matched_controls.dta not found — run file 01 on"
    di as err "all_outcomes_panel_`samp'.dta first, so that the matched set is"
    di as err "fixed before the imputations are pooled."
    exit 601
}

di as res _n "Pooling across imputations, panel: `samp'"


*==============================================================================*
* Build the analysis panel, once, with the imputation index kept
*==============================================================================*

use "district_mi_`samp'.dta", clear
pc_miclear

gen byte pre   = inrange(ym, $pre_lo,  $pre_hi)
gen byte post  = inrange(ym, $post_lo, $post_hi)
keep if pre | post

gen byte month = month(dofm(ym))
gen byte tr    = strpos(dname, "$intv") > 0
qui count if tr
assert r(N) > 0

gen double t         = ym - $pre_lo
gen byte   postd     = post
gen double tsince    = max(0, ym - $launch)
gen double tr_t      = tr * t
gen byte   tr_post   = tr * postd
gen double tr_tsince = tr * tsince

* the fixed matched set, merged on the district NAME: the numeric ids in the
* facility file and in the district file come from different encodes
merge m:1 dname using "matched_controls.dta",                                  ///
    keepusing(matched) keep(master match) nogen
replace matched = 0 if missing(matched)
gen byte insample = tr | matched

* menbreg needs a numeric panel id that is stable across imputations
capture drop did
egen long did = group(dname)

tempfile mipanel
save `mipanel'


*==============================================================================*
* Fit in every imputation, pool with Rubin's rules
*
*   Qbar = mean of the M estimates                     (the pooled estimate)
*   Ubar = mean of the M within-imputation variances   (sampling uncertainty)
*   B    = variance of the M estimates                 (imputation uncertainty)
*   T    = Ubar + (1 + 1/M) B                          (total variance)
*
* The (1 + 1/M) factor is the finite-M correction. Degrees of freedom follow
* Barnard and Rubin (1999), which behaves properly when M is small relative to
* the information in the data; the older Rubin (1987) formula can give absurdly
* large df here.
*==============================================================================*

tempname P
postfile `P' int j str32 cname str32 dvar str80 olab str8 method               ///
    int ndist long nobs double(lvl lvl_lo lvl_hi lvl_p trd trd_lo trd_hi trd_p ///
    cum cum_lo cum_hi cum_p) int m_ok double(fmi_lvl fmi_cum)                  ///
    double(nxl nxl_lo nxl_hi nxl_p nxc nxc_lo nxc_hi nxc_p) int nx_ok          ///
    using "results_primary_mi.dta", replace

forvalues j = 1/$n_out {

    local spec "${out`j'}"
    gettoken cvar spec : spec
    gettoken pvar spec : spec
    local olab = strtrim("`spec'")

    use `mipanel', clear
    capture confirm variable `cvar'
    if _rc {
        di as err _n "Outcome `j': `cvar' not in the imputed panel — skipped"
        continue
    }
    capture confirm variable `pvar'
    if _rc {
        di as err _n "Outcome `j': `pvar' not found — skipped"
        continue
    }

    di as res _n(2) "{hline 78}"
    di as res "OUTCOME `j': `olab'"
    di as res "{hline 78}"

    * Five estimands. From the primary model: the level change (l), the trend
    * change (r), and the two combined at $cum_h months (c). From the
    * shared-pre-trend model: its level change (x) and its combined effect (y).
    *
    * Accumulated in SCALARS, in double precision, and as deviations from the
    * first imputation's estimate rather than from zero. The textbook shortcut
    * B = (Sum b^2 - M*Qbar^2)/(M-1) subtracts two nearly equal large numbers:
    * when the imputations agree closely — which here they do, the between-
    * imputation variance being some 1e-6 against coefficients of order 1 — the
    * cancellation destroys every significant digit and B comes out NEGATIVE.
    * That is what produced fmi values of -0.12 in the first run. Centring on the
    * first estimate keeps every quantity small and the subtraction exact.
    foreach e in l r c x y {
        scalar pc_b0_`e' = .
        scalar pc_sd_`e' = 0
        scalar pc_sq_`e' = 0
        scalar pc_su_`e' = 0
    }
    local mok  = 0
    local nxok = 0
    local meth "none"
    local nd = .
    local no = .

    qui su _mi_m
    local Mmax = r(max)

    forvalues m = 1/`Mmax' {

        preserve
            keep if _mi_m == `m'
            pc_outcome, count(`cvar') denom(`pvar')

            qui su elig_j if tr, meanonly
            if r(mean) == 0 {
                restore
                continue
            }

            pc_fit `cvar' lcnt "$CITS_RHS" "if insample & elig_j"               ///
                tr_post tr_tsince quiet

            if "`r(method)'" != "none" {
                local meth "`r(method)'"
                local nd = r(ndist)
                local no = r(nobs)
                local bl = r(b1)
                local ul = r(se1)^2
                local br = r(b2)
                local ur = r(se2)^2

                capture lincom tr_post + $cum_h * tr_tsince
                if _rc == 0 {
                    local bc = r(estimate)
                    local uc = r(se)^2
                }
                else {
                    local bc = .
                    local uc = .
                }

                if !missing(`bl', `br', `bc') {
                    local ++mok
                    foreach e in l r c {
                        if missing(pc_b0_`e') scalar pc_b0_`e' = `b`e''
                        scalar pc_sd_`e' = pc_sd_`e' + (`b`e'' - pc_b0_`e')
                        scalar pc_sq_`e' = pc_sq_`e' + (`b`e'' - pc_b0_`e')^2
                        scalar pc_su_`e' = pc_su_`e' + `u`e''
                    }
                }
            }

            * ---- the same imputation, shared pre-intervention trend ----------
            if $do_nox_mi {
                pc_fit `cvar' lcnt "$CITS_NOX" "if insample & elig_j"           ///
                    tr_post tr_tsince quiet
                if "`r(method)'" != "none" {
                    local bx = r(b1)
                    local ux = r(se1)^2
                    capture lincom tr_post + $cum_h * tr_tsince
                    if _rc == 0 {
                        local by = r(estimate)
                        local uy = r(se)^2
                    }
                    else {
                        local by = .
                        local uy = .
                    }
                    if !missing(`bx', `by') {
                        local ++nxok
                        foreach e in x y {
                            if missing(pc_b0_`e') scalar pc_b0_`e' = `b`e''
                            scalar pc_sd_`e' = pc_sd_`e' + (`b`e'' - pc_b0_`e')
                            scalar pc_sq_`e' = pc_sq_`e' + (`b`e'' - pc_b0_`e')^2
                            scalar pc_su_`e' = pc_su_`e' + `u`e''
                        }
                    }
                }
            }
        restore
    }

    if `mok' < 2 {
        di as err "  fewer than 2 usable imputations — outcome not pooled"
        continue
    }
    di as txt "  imputations pooled: `mok' of `Mmax'   [`meth']"

    * ---- Rubin's rules, for each estimand ------------------------------------
    * l r c come from the primary model and are pooled over `mok' imputations;
    * x y come from the shared-pre-trend model and over `nxok', which can differ
    * if one specification failed to converge in an imputation the other handled.
    foreach e in l r c x y {

        local nn = `mok'
        if "`e'" == "x" | "`e'" == "y" local nn = `nxok'

        if `nn' < 2 {
            foreach q in Qbar lo hi p fmi {
                local `q'_`e' = .
            }
            continue
        }

        * mean and between-imputation variance, both from the centred sums
        local Qbar_`e' = pc_b0_`e' + pc_sd_`e'/`nn'
        local Ubar_`e' = pc_su_`e'/`nn'
        local B_`e'    = (pc_sq_`e' - (pc_sd_`e')^2/`nn') / (`nn' - 1)

        * A variance cannot be negative. If rounding still puts it a hair below
        * zero the imputations were identical to machine precision, which means
        * the imputation contributed nothing — so zero is the right answer, not
        * a small negative number printed in a supplementary table.
        if `B_`e'' < 0 local B_`e' = 0

        local T_`e'    = `Ubar_`e'' + (1 + 1/`nn') * `B_`e''
        local se_`e'   = sqrt(`T_`e'')

        * fraction of the total variance due to imputation
        local fmi_`e' = ((1 + 1/`nn') * `B_`e'') / `T_`e''

        * Barnard-Rubin degrees of freedom. If B is zero — every imputation
        * gave the identical estimate, which happens when an outcome had
        * nothing missing — the relative increase in variance is zero and the
        * pooled df should just be the complete-data df, so r is floored rather
        * than dividing by zero.
        local r_`e'  = ((1 + 1/`nn') * `B_`e'') / max(`Ubar_`e'', 1e-12)
        if `r_`e'' <= 0 | missing(`r_`e'') local r_`e' = 1e-10
        local dfo_`e' = (`nn' - 1) * (1 + 1/`r_`e'')^2
        local dfc     = max(`no' - 10, 1)
        local dfobs_`e' = ((`dfc' + 1)/(`dfc' + 3)) * `dfc' * (1 - `fmi_`e'')
        local df_`e' = 1 / (1/`dfo_`e'' + 1/max(`dfobs_`e'', 1e-12))

        local tcrit_`e' = invttail(`df_`e'', 0.025)
        local lo_`e' = `Qbar_`e'' - `tcrit_`e'' * `se_`e''
        local hi_`e' = `Qbar_`e'' + `tcrit_`e'' * `se_`e''
        local p_`e'  = 2 * ttail(`df_`e'', abs(`Qbar_`e''/`se_`e''))
    }

    di as res "    level change (IRR)           " %6.2f exp(`Qbar_l')          ///
        "  (" %5.2f exp(`lo_l') " to " %5.2f exp(`hi_l') "),  p = "            ///
        %5.3f `p_l'
    di as res "    trend change (IRR per month) " %6.3f exp(`Qbar_r')          ///
        "  (" %5.3f exp(`lo_r') " to " %5.3f exp(`hi_r') "),  p = "            ///
        %5.3f `p_r'
    di as res "    combined at $cum_h months     " %6.2f exp(`Qbar_c')         ///
        "  (" %5.2f exp(`lo_c') " to " %5.2f exp(`hi_c') "),  p = "            ///
        %5.3f `p_c'
    di as txt "    variance from imputation: level " %4.1f 100*`fmi_l'         ///
        "%, combined " %4.1f 100*`fmi_c' "%"

    if !missing(`Qbar_x') {
        di as res "    shared pre-trend, level      " %6.2f exp(`Qbar_x')      ///
            "  (" %5.2f exp(`lo_x') " to " %5.2f exp(`hi_x') "),  p = "        ///
            %5.3f `p_x'
        di as txt "      ratio to the primary level change: "                  ///
            %5.2f exp(`Qbar_x' - `Qbar_l') "   [`nxok' imputations]"
    }

    post `P' (`j') ("`cvar'") ("`pvar'") ("`olab'") ("`meth'") (`nd') (`no')   ///
        (exp(`Qbar_l')) (exp(`lo_l')) (exp(`hi_l')) (`p_l')                    ///
        (exp(`Qbar_r')) (exp(`lo_r')) (exp(`hi_r')) (`p_r')                    ///
        (exp(`Qbar_c')) (exp(`lo_c')) (exp(`hi_c')) (`p_c')                    ///
        (`mok') (`fmi_l') (`fmi_c')                                            ///
        (exp(`Qbar_x')) (exp(`lo_x')) (exp(`hi_x')) (`p_x')                    ///
        (exp(`Qbar_y')) (exp(`lo_y')) (exp(`hi_y')) (`p_y')                    ///
        (`nxok')
}
postclose `P'

foreach e in l r c x y {
    capture scalar drop pc_b0_`e' pc_sd_`e' pc_sq_`e' pc_su_`e'
}


*==============================================================================*
* Table
*==============================================================================*

use "results_primary_mi.dta", clear
if _N == 0 {
    di as err _n "Nothing was pooled. Check that district_mi_`samp'.dta has"
    di as err "imputations (_mi_m > 0) and that the matched set merged."
    exit 2000
}

format lvl lvl_lo lvl_hi cum cum_lo cum_hi nxl nxl_lo nxl_hi nxc nxc_lo nxc_hi %6.2f
format trd trd_lo trd_hi %6.3f
format lvl_p trd_p cum_p nxl_p nxc_p %6.3f
format fmi_lvl fmi_cum %5.3f

label var nxl   "Level change, shared pre-intervention trend"
label var nxc   "Combined effect at $cum_h months, shared pre-trend"
label var nx_ok "Imputations pooled for the shared-pre-trend model"

di as res _n(2) "{hline 78}"
di as res "TABLE 2 (imputed data, `samp' panel, pooled over imputations)"
di as res "{hline 78}"
list j olab lvl lvl_lo lvl_hi lvl_p trd trd_lo trd_hi trd_p, noobs abbrev(28) sep(0)
di as txt _n "Combined effect at $cum_h months, and the share of variance"
di as txt "contributed by the imputation"
list j cum cum_lo cum_hi cum_p fmi_lvl fmi_cum m_ok method, noobs abbrev(28) sep(0)

capture confirm variable nxl
if _rc == 0 {
    qui count if !missing(nxl)
    if r(N) > 0 {
        gen double nx_ratio = nxl / lvl
        format nx_ratio %6.2f
        di as txt _n "The same level change from a model in which both arms share"
        di as txt "one pre-intervention slope, and the ratio between the two."
        di as txt "A ratio near 1 means the parallel-trends violation is not"
        di as txt "carrying the estimate."
        list j olab lvl nxl nxl_lo nxl_hi nxl_p nx_ratio,                      ///
            noobs abbrev(28) sep(0)
        drop nx_ratio
    }
}

export excel using "$outdir/table2_primary_mi_`samp'.xlsx",                    ///
    firstrow(variables) replace

di as res _n(2) "Saved results_primary_mi.dta"
di as txt "  $outdir/table2_primary_mi_`samp'.xlsx"
di as txt _n "proccm_08_manuscript_tables.do reads results_primary.dta. To build"
di as txt "the manuscript table from the pooled estimates instead, copy the file:"
di as txt "    use results_primary_mi.dta, clear"
di as txt "    save results_primary.dta, replace"
di as txt "and then run file 08."

*==============================================================================*
* READING fmi
*
* fmi_lvl and fmi_cum are the fraction of each estimate's total variance that
* comes from not knowing the missing values, rather than from sampling. Near
* zero means the imputation is doing almost nothing and you could have used the
* complete cases; above about 0.3 means a large part of the uncertainty is
* imputation, and the nearly-complete panel becomes the more important
* sensitivity analysis rather than an afterthought.
*
* Report the fmi for the primary outcome in the supplement. It is the number a
* statistically minded referee will want, and it is the honest summary of how
* much the imputation is carrying.
*==============================================================================*
