*==============================================================================*
* proccm_14_pretrend_madinani_vs_matched.do
* Pre-intervention trend of facility-based all-cause under-five consultations:
* Madinani against its 20 MATCHED comparison districts, January 2019 to
* November 2022. Same construction as proccm_13.
*
*   Panel A  monthly rate per 1,000 children under five (levels);
*            shaded band = interquartile range of the 20 matched districts
*   Panel B  deseasonalised rate indexed to each district's own pre-intervention
*            mean (= 100): compares the shape of the trajectories, which is
*            what the matching used; thin lines = the 20 districts individually
*
* Also prints Madinani's slope, level and trajectory distance against the
* matched districts' median and IQR, and the rank of Madinani's slope among
* the 21 districts.
*
* Self-contained: needs only analysis_panel_full.dta. Run from that folder.
* Output: fig_pretrend_matched.png / .pdf / .gph, plus _A.png and _B.png
* Version 2026-10-13: footnote off by default; wider spacing of end labels
*==============================================================================*
version 19
set varabbrev off

* Working folder: the folder that holds these do-files and the data panels.
* Either cd there before running, or set it once with
*     global proccm_dir "/path/to/proccm-ci-cits"
if `"$proccm_dir"' != "" cd `"$proccm_dir"'

*------------------------------- settings ------------------------------------*
local panel  "analysis_panel_full.dta"
local y      total_under_5y_consultations
local den    Population_under_5years
local out    "fig_pretrend_matched"
local ytA    "Consultations per 1,000 children under five"
local ytB    "Index (district's own pre-intervention mean = 100)"
* same colours in proccm_13 and proccm_14, so each group keeps its colour across figures
local c_madi "42 120 214"      // blue,   solid
local c_mat  "235 104 52"      // orange, dashed
local c_txt  "gs3"
local shownote 0               // 1 = print the slope footnote inside the figure
*------------------------------------------------------------------------------*

capture confirm file "`panel'"
if _rc {
    di as error "`panel' not found in " c(pwd) " - cd to the analysis folder first"
    exit 601
}
use "`panel'", clear
foreach v in did ym month t tr postd matched `y' `den' {
    capture confirm variable `v', exact
    if _rc {
        di as error "variable `v' not found in `panel'"
        exit 111
    }
}

keep if postd == 0
keep if tr == 1 | matched == 1
quietly tab did if tr == 1
local n1 = r(r)
quietly tab did if tr == 0
local n0 = r(r)
quietly tab ym
di as txt "Pre-intervention months: " r(r) "   Madinani: `n1'   matched districts: `n0'"
if `n1' != 1 | `n0' != 20 {
    di as error "expected 1 intervention and 20 matched districts; check the matched flag"
    exit 459
}
quietly summarize ym, meanonly
local first = r(min)
local last  = r(max)

*--- rates, deseasonalised log rates, index ----------------------------------*
generate double rate = 1000 * `y' / `den' if `den' > 0 & !missing(`y')
generate double lr   = ln(rate) if rate > 0
quietly count if rate == 0
if r(N) di as txt "note: " r(N) " district-months with zero consultations are left out of panel B"

generate double ds = .
generate double slope_dm = .
quietly levelsof did, local(ids)
foreach d of local ids {
    quietly regress lr i.month t if did == `d'
    tempvar r
    quietly predict double `r' if e(sample), residuals
    quietly replace ds = `r' + _b[_cons] + _b[t]*t if e(sample)
    quietly replace slope_dm = 100*(exp(_b[t]) - 1) if did == `d'
    drop `r'
}
bysort did: egen double ds_mean = mean(ds)
generate double dsc = ds - ds_mean
generate double idx = 100 * exp(dsc)

*--- summary numbers -------------------------------------------------------------*
preserve
local extra ""
capture confirm variable rmse, exact
if !_rc local extra "rmse"
collapse (mean) rate (first) slope_dm tr `extra', by(did)
di as txt _n "{hline 78}" _n "Madinani against its 20 matched districts, pre-intervention" _n "{hline 78}"
foreach v in slope_dm rmse rate {
    capture confirm variable `v', exact
    if _rc continue
    quietly summarize `v' if tr == 1, meanonly
    local vm = r(mean)
    quietly _pctile `v' if tr == 0, p(25 50 75)
    local b1 = r(r1)
    local b2 = r(r2)
    local b3 = r(r3)
    if "`v'" == "slope_dm" local lab "slope, % per month"
    if "`v'" == "rmse"     local lab "trajectory distance (RMS)"
    if "`v'" == "rate"     local lab "mean monthly rate per 1,000"
    di as txt %-30s "`lab'" "  Madinani " %8.3f `vm' ///
        "   matched median " %8.3f `b2' " (IQR " %8.3f `b1' " to " %8.3f `b3' ")"
    if "`v'" == "slope_dm" {
        * rank of Madinani's slope among the 21 districts (1 = steepest decline)
        egen srank = rank(slope_dm), track
        quietly summarize srank if tr == 1, meanonly
        local sr = r(mean)
        di as txt %-30s "slope rank (1 = steepest)" "  Madinani " %3.0f `sr' " of " _N
        local note_s "Pre-intervention slope, % per month: Madinani `: di %4.2f `vm'' (rank `: di %3.0f `sr'' of `=_N', 1 = steepest decline); matched median `: di %4.2f `b2'' (IQR `: di %4.2f `b1'' to `: di %4.2f `b3'')."
    }
}
restore

*--- monthly series -----------------------------------------------------------*
tempfile base madi series
save `base'

use `base' if tr == 1, clear
keep ym rate idx
rename (rate idx) (rate_madi idx_madi)
save `madi'

use `base' if tr == 0, clear
collapse (mean) rate_mat=rate dsc_mat=dsc ///
         (p25)  rate_lo=rate idx_lo=idx ///
         (p75)  rate_hi=rate idx_hi=idx, by(ym)
generate double idx_mat = 100 * exp(dsc_mat)
merge 1:1 ym using `madi', nogenerate
save `series'

* the 20 matched districts individually, for the thin lines in panel B
use `base' if tr == 0, clear
keep did ym idx
rename idx idx_dist
append using `series'
sort did ym

*--- direct-label positions, nudged apart so they cannot overlap --------------*
capture mata: mata drop pc_nudge()
mata:
real rowvector pc_nudge(real rowvector v, real scalar g)
{
    real colvector o
    real rowvector w
    real scalar i
    o = order(v', 1)
    w = J(1, cols(v), .)
    for (i = 1; i <= cols(v); i++) w[i] = v[o[i]]
    for (i = 2; i <= cols(w); i++) if (w[i] - w[i-1] < g) w[i] = w[i-1] + g
    for (i = 1; i <= cols(v); i++) v[o[i]] = w[i]
    return(v)
}
end

foreach p in rate idx {
    local lo = .
    local hi = .
    foreach v in `p'_madi `p'_mat `p'_lo `p'_hi {
        quietly summarize `v', meanonly
        local lo = min(`lo', r(min))
        local hi = max(`hi', r(max))
    }
    quietly summarize `p'_madi if ym == `last', meanonly
    local e_madi = r(mean)
    quietly summarize `p'_mat if ym == `last', meanonly
    local e_mat = r(mean)
    local g = 0.10 * (`hi' - `lo')
    mata: st_local("pos", invtokens(strofreal(pc_nudge((`e_madi', `e_mat'), `g'), "%12.4f")))
    local `p'_y1 : word 1 of `pos'
    local `p'_y2 : word 2 of `pos'
}
local xlab = `last' + 1

*--- common graph options ------------------------------------------------------*
local xopts xlabel(`first'(6)`last', format(%tmMon_CCYY) labsize(small) angle(0)) ///
    xscale(range(`first' `=`last' + 9')) xtitle("")
local yopts ylabel(, angle(0) labsize(small) glcolor(gs14) glwidth(vthin) format(%9.0f))
local look graphregion(color(white)) plotregion(color(white) lcolor(none))
local leg rows(1) size(small) region(lcolor(none)) position(6) symxsize(8)

*--- Panel A: levels ------------------------------------------------------------*
twoway ///
    (rarea rate_lo rate_hi ym, sort color("`c_mat'%15") lwidth(none)) ///
    (line rate_mat  ym, sort lcolor("`c_mat'")  lwidth(medium) lpattern(dash)) ///
    (line rate_madi ym, sort lcolor("`c_madi'") lwidth(medthick) lpattern(solid)), ///
    `xopts' `yopts' `look' ytitle("`ytA'", size(small)) ///
    text(`rate_y1' `xlab' "Madinani", placement(e) size(small) color(`c_txt')) ///
    text(`rate_y2' `xlab' "Matched", placement(e) size(small) color(`c_txt')) ///
    legend(order(3 "Madinani" 2 "Matched districts (k = 20), mean" ///
                 1 "Interquartile range") `leg') ///
    title("A  Monthly rate", size(medsmall) position(11) justification(left)) ///
    name(pA_mat, replace)
graph export "`out'_A.png", width(2400) replace

*--- Panel B: shape of the trajectory ---------------------------------------------*
twoway ///
    (line idx_dist ym, connect(L) lcolor("`c_mat'%30") lwidth(vthin) lpattern(solid)) ///
    (line idx_mat  ym, sort lcolor("`c_mat'")  lwidth(medium) lpattern(dash)) ///
    (line idx_madi ym, sort lcolor("`c_madi'") lwidth(medthick) lpattern(solid)), ///
    yline(100, lcolor(gs11) lwidth(thin)) ///
    `xopts' `yopts' `look' ytitle("`ytB'", size(small)) ///
    text(`idx_y1' `xlab' "Madinani", placement(e) size(small) color(`c_txt')) ///
    text(`idx_y2' `xlab' "Matched", placement(e) size(small) color(`c_txt')) ///
    legend(order(3 "Madinani" 2 "Matched districts (k = 20), mean" ///
                 1 "Matched districts, individually") `leg') ///
    title("B  Trajectory: deseasonalised, each district's own mean = 100", ///
          size(medsmall) position(11) justification(left)) ///
    name(pB_mat, replace)
graph export "`out'_B.png", width(2400) replace

* footnote inside the image is off by default: journals want the legend in the
* caption, and the long slope line does not fit the figure width
if `shownote' local noteopt note("Facility-based all-cause under-five consultations, January 2019 to November 2022." "`note_s'", size(vsmall) span)
else local noteopt ""

*--- combined figure -------------------------------------------------------------*
graph combine pA_mat pB_mat, cols(1) xsize(7) ysize(10) iscale(0.75) imargin(small) ///
    graphregion(color(white)) ///
    `noteopt' ///
    name(pretrend_matched, replace)
graph save pretrend_matched "`out'.gph", replace
graph export "`out'.png", width(2400) replace
graph export "`out'.pdf", replace
di as txt _n "Saved: `out'.png, `out'.pdf, `out'.gph, `out'_A.png, `out'_B.png"
*==============================================================================*
