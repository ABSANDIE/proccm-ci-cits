*==============================================================================*
* ProCCM Côte d'Ivoire — 07. DESCRIPTIVE TABLE AND DISTRIBUTIONS
*
* For every outcome, the monthly rate per 1,000 of its own denominator,
* summarised by arm (Madinani versus the matched controls) and period (before
* versus after launch), and shown as box plots.
*
* Two figures per outcome:
*   fig_box_o<j>_<outcome>.png       all district-months, four boxes
*   fig_boxdist_o<j>_<outcome>.png   control DISTRICT means, with Madinani
*                                    marked — the honest version, see below
*
* Prerequisites:  do proccm_00_setup.do
*                 do proccm_01_prepare_match.do
*
*     do proccm_07_descriptives.do
*
* A WORD ON THE INTERVENTION ARM'S SD. Madinani is one district. Its standard
* deviation is the month-to-month variation of a single series, while the
* control SD mixes month-to-month variation with variation between twenty
* districts. The two numbers are not comparable and a referee may say so, which
* is why the second figure exists: it reduces each control district to one mean
* and shows where Madinani sits in that distribution. Report the table for the
* numbers and the second figure for the comparison.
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
* "matched" = Madinani and its $k matched controls (the analysis sample)
* "all"     = Madinani and every eligible district
*------------------------------------------------------------------------------
local sample "matched"

use "analysis_panel.dta", clear

if "`sample'" == "matched" {
    local smp "insample & elig_j"
    local slab "$k matched control districts"
}
else {
    local smp "elig_j"
    local slab "all eligible districts"
}
di as res _n "Descriptives computed on: `slab'"

tempname D
postfile `D' int j str32 cname str80 olab byte arm byte period                 ///
    int(ndm ndist) double(mean sd sd_b p25 p50 p75)                             ///
    using "results_descriptive.dta", replace


forvalues j = 1/$n_out {

    local spec "${out`j'}"
    gettoken cvar spec : spec
    gettoken pvar spec : spec
    local olab = strtrim("`spec'")

    capture confirm variable `cvar'
    if _rc {
        di as err "Outcome `j': `cvar' not found — skipped"
        continue
    }
    capture confirm variable `pvar'
    if _rc {
        di as err "Outcome `j': `pvar' not found — skipped"
        continue
    }

    di as res _n "{hline 78}"
    di as res "OUTCOME `j': `olab'"
    di as res "{hline 78}"

    pc_outcome, count(`cvar') denom(`pvar')

    qui su elig_j if tr, meanonly
    if r(mean) == 0 {
        di as err "  Madinani not eligible for this outcome — skipped"
        continue
    }

    *--------------------------------------------------------------------------
    * The four cells
    *--------------------------------------------------------------------------
    forvalues a = 0/1 {
        forvalues p = 0/1 {

            local cond "`smp' & tr == `a' & post == `p' & !missing(rate1000)"

            qui su rate1000 if `cond', detail
            local n  = r(N)
            local mu = r(mean)
            local sd = r(sd)
            local q1 = r(p25)
            local md = r(p50)
            local q3 = r(p75)

            * BETWEEN-district SD: the spread of the district means, which is
            * the variation the design actually exploits and the one that is
            * comparable in meaning across the two arms.
            capture drop _dm
            capture drop _tg
            egen double _dm = mean(cond(`cond', rate1000, .)), by(did)
            egen byte   _tg = tag(did) if `cond'
            qui su _dm if _tg == 1
            local nd  = r(N)
            local sdb = r(sd)
            drop _dm _tg

            post `D' (`j') ("`cvar'") ("`olab'") (`a') (`p') (`n') (`nd')       ///
                (`mu') (`sd') (`sdb') (`q1') (`md') (`q3')
        }
    }

    qui su rate1000 if `smp' & !tr & pre, meanonly
    local cpre = r(mean)
    qui su rate1000 if `smp' & !tr & post, meanonly
    local cpost = r(mean)
    qui su rate1000 if `smp' & tr & pre, meanonly
    local ipre = r(mean)
    qui su rate1000 if `smp' & tr & post, meanonly
    local ipost = r(mean)
    di as res "  Madinani " %8.2f `ipre' " -> " %8.2f `ipost'                   ///
        "   (ratio " %5.2f `ipost'/`ipre' ")"
    di as txt "  controls " %8.2f `cpre' " -> " %8.2f `cpost'                   ///
        "   (ratio " %5.2f `cpost'/`cpre' ")"


    *--------------------------------------------------------------------------
    * FIGURE 1 — all district-months, four boxes
    *--------------------------------------------------------------------------
    capture drop grp
    gen byte grp = .
    replace grp = 1 if !tr & pre
    replace grp = 2 if !tr & post
    replace grp = 3 if  tr & pre
    replace grp = 4 if  tr & post
    label define GRP 1 `"Controls" "before"' 2 `"Controls" "after"'             ///
                     3 `"Madinani" "before"' 4 `"Madinani" "after"', replace
    label values grp GRP

    local ttl = substr("`olab'", 1, 58)
    graph box rate1000 if `smp' & !missing(grp),                                ///
        over(grp, label(labsize(small)))                                         ///
        box(1, color(navy%40) lcolor(navy))                                      ///
        marker(1, msymbol(oh) msize(vsmall) mcolor(gs8))                         ///
        ytitle("Rate per 1,000 per month")                                       ///
        title("`ttl'", size(medsmall))                                           ///
        note("All district-months, `slab'. Boxes: median and interquartile range;" ///
             "whiskers to 1.5 x IQR; points beyond.", size(vsmall))              ///
        name(bx_`j', replace)
    graph export "$outdir/fig_box_o`j'_`cvar'.png", replace width(2200)


    *--------------------------------------------------------------------------
    * FIGURE 2 — control DISTRICT means, with Madinani marked
    *
    * Each control district contributes one number per period, so the box shows
    * variation BETWEEN districts, which is the comparison the design is making.
    * Madinani, being one district, is a line rather than a box.
    *--------------------------------------------------------------------------
    preserve
        keep if `smp' & !missing(rate1000)
        collapse (mean) rate1000, by(did tr post)

        qui su rate1000 if tr & post == 0, meanonly
        local mline_pre = r(mean)
        qui su rate1000 if tr & post == 1, meanonly
        local mline_post = r(mean)

        qui count if !tr
        if r(N) >= 4 {
            label define PER 0 `"Controls" "before"' 1 `"Controls" "after"', replace
            label values post PER

            graph box rate1000 if !tr,                                          ///
                over(post, label(labsize(small)))                                ///
                box(1, color(navy%40) lcolor(navy))                              ///
                marker(1, msymbol(oh) msize(vsmall) mcolor(gs8))                 ///
                yline(`mline_pre',  lcolor(cranberry) lpattern(dash))            ///
                yline(`mline_post', lcolor(cranberry) lpattern(solid))           ///
                ytitle("Mean monthly rate per 1,000")                            ///
                title("`ttl'", size(medsmall))                                   ///
                note("Boxes: distribution of the $k control district means."     ///
                     "Red lines: Madinani, dashed = before, solid = after.",     ///
                     size(vsmall))                                               ///
                name(bd_`j', replace)
            graph export "$outdir/fig_boxdist_o`j'_`cvar'.png", replace width(2200)
        }
    restore
    capture drop grp
}
postclose `D'


*==============================================================================*
* THE TABLE
*==============================================================================*

use "results_descriptive.dta", clear
if _N == 0 {
    di as err _n "No rows — none of the outcome variables were found."
    exit 2000
}

* one row per outcome: control before/after, Madinani before/after
gen byte cell = 2*arm + period          // 0 c-pre, 1 c-post, 2 i-pre, 3 i-post
drop arm period
reshape wide ndm ndist mean sd sd_b p25 p50 p75, i(j cname olab) j(cell)

rename (ndm0 ndist0 mean0 sd0 sd_b0 p250 p500 p750)                            ///
       (c_pre_nm c_pre_nd c_pre_mean c_pre_sd c_pre_sdb c_pre_p25 c_pre_med c_pre_p75)
rename (ndm1 ndist1 mean1 sd1 sd_b1 p251 p501 p751)                            ///
       (c_post_nm c_post_nd c_post_mean c_post_sd c_post_sdb c_post_p25 c_post_med c_post_p75)
rename (ndm2 ndist2 mean2 sd2 sd_b2 p252 p502 p752)                            ///
       (i_pre_nm i_pre_nd i_pre_mean i_pre_sd i_pre_sdb i_pre_p25 i_pre_med i_pre_p75)
rename (ndm3 ndist3 mean3 sd3 sd_b3 p253 p503 p753)                            ///
       (i_post_nm i_post_nd i_post_mean i_post_sd i_post_sdb i_post_p25 i_post_med i_post_p75)

* within-arm post:pre ratios, and the ratio of ratios — the descriptive
* counterpart of the difference-in-differences the model estimates
gen double c_ratio   = c_post_mean / c_pre_mean
gen double i_ratio   = i_post_mean / i_pre_mean
gen double did_ratio = i_ratio / c_ratio

order j cname olab                                                             ///
      i_pre_mean i_pre_sd i_post_mean i_post_sd i_ratio                        ///
      c_pre_mean c_pre_sd c_post_mean c_post_sd c_ratio did_ratio
sort j

format *_mean *_sd *_med *_p25 *_p75 %9.2f
format *_ratio %6.2f

di as res _n(2) "{hline 78}"
di as res "TABLE 1. Monthly rate per 1,000, by arm and period"
di as res "         mean (SD); ratio = after / before"
di as res "{hline 78}"
list j olab i_pre_mean i_pre_sd i_post_mean i_post_sd i_ratio,                 ///
    noobs abbrev(30) sep(0)
di as txt _n "  ... and the control arm"
list j c_pre_mean c_pre_sd c_post_mean c_post_sd c_ratio did_ratio,            ///
    noobs abbrev(30) sep(0)

export excel using "$outdir/table1_descriptive.xlsx", firstrow(variables) replace
save "results_descriptive_wide.dta", replace

di as res _n(2) "Done."
di as txt "  $outdir/table1_descriptive.xlsx"
di as txt "  $outdir/fig_box_o<j>_<outcome>.png       four boxes, district-months"
di as txt "  $outdir/fig_boxdist_o<j>_<outcome>.png   control district means + Madinani"

*==============================================================================*
* READING THE TABLE
*
* did_ratio is the descriptive difference-in-differences: how much more (or
* less) Madinani's rate grew than its controls'. It is NOT the model estimate
* and will not match it, for three reasons worth knowing before someone asks:
* it ignores seasonality, it weights every month equally rather than by
* population, and it compares period means rather than fitting a trend, so it
* cannot separate a step change from a change in slope. It is a sanity check on
* the IRR. If the two point in opposite directions, find out why before
* reporting either.
*
* The SD columns answer a different question in each arm — one district's
* month-to-month variation on the Madinani side, twenty districts' variation on
* the control side. Say so in the table footnote, and let the second figure
* carry the visual comparison.
*==============================================================================*
