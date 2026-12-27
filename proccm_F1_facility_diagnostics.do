*==============================================================================*
* ProCCM Côte d'Ivoire — F1. FACILITY-LEVEL MISSINGNESS AND OUTLIERS
*
* Nothing is imputed here. This file establishes what is missing and what is
* extreme, reports it, and writes the flags that F2 acts on. Run it, read the
* tables, and only then run F2 — if the outlier rule is flagging 5% of your
* data you want to know before it is replaced.
*
*   A  Build the facility panel and its active windows
*   B  Missingness: overall, by arm, by period, by outcome
*   C  Facility completeness and the nearly-complete classification
*   D  Extreme outliers, within facility and period
*   E  Figures and the flag file
*
* Writes facility_panel.dta (with flags) and several tables.
*
* Prerequisites:  do proccm_00_setup.do
*                 do proccm_F0_setup.do
*==============================================================================*

version 19
clear
set more off

if "$fdata" == "" {
    di as err "Run proccm_F0_setup.do first."
    exit 198
}
capture confirm file "$fdata"
if _rc {
    di as err `"File not found: "$fdata""'
    di as err `"Working directory is: `c(pwd)'"'
    exit 601
}


*==============================================================================*
* PART A — build the facility panel
*==============================================================================*

use "$fdata", clear

gen str60 dname = strtrim(itrim(upper(district)))
gen str80 fname = strtrim(itrim(upper(facility)))

capture confirm numeric variable datevar
if _rc {
    gen long _d = date(datevar, "DMY")
    assert !missing(_d)
    drop datevar
    rename _d datevar
    format datevar %td
}
gen int ym = mofd(datevar)
format ym %tm

* ---- exclusions, same rule as the district files -------------------------------
gen byte drop_it = 0
foreach r of global excl_region {
    replace drop_it = 1 if strpos(upper(strtrim(First_admin_level)), "`r'") > 0
}
foreach d of global excl_district {
    replace drop_it = 1 if strpos(dname, "`d'") > 0
}
drop if drop_it
drop drop_it

gen byte tr   = strpos(dname, "$intv") > 0
gen byte pre  = inrange(ym, $pre_lo,  $pre_hi)
gen byte post = inrange(ym, $post_lo, $post_hi)
keep if pre | post
gen byte per  = post                       // 0 = before, 1 = after
gen byte month = month(dofm(ym))
gen double t   = ym - $pre_lo

*------------------------------------------------------------------------------
* Duplicate facility-months
*
* Resolved here rather than asserted away, because how they are resolved
* changes the data. Whatever happens is printed, so it ends up in the log and
* can be described in the Methods.
*------------------------------------------------------------------------------
duplicates tag dname fname ym, gen(_dup)
qui count if _dup > 0
if r(N) > 0 {

    di as err _n "{hline 78}"
    di as err r(N) " rows share a facility-month with another row."
    di as err "Resolution rule: $dup_rule   (see proccm_F1a_check_duplicates.do)"
    di as err "{hline 78}"

    if "$dup_rule" == "stop" {
        di as err "Set dup_rule in F0 to drop, sum or first to continue."
        exit 459
    }

    * exact duplicates first, whatever the rule: they carry no information
    qui duplicates drop
    drop _dup
    duplicates tag dname fname ym, gen(_dup)
    qui count if _dup > 0
    local nleft = r(N)
    di as txt "  after removing exact duplicate rows, " `nleft' " remain"

    if `nleft' > 0 {
        if "$dup_rule" == "first" {
            bysort dname fname ym: keep if _n == 1
            di as txt "  kept the first row of each facility-month"
        }
        else if "$dup_rule" == "sum" {
            * add the counts; keep the largest completeness rate and the first
            * region label. collapse needs the outcome list built explicitly.
            local sumv ""
            forvalues i = 1/$n_fvar {
                local spec "${fv`i'}"
                gettoken src spec : spec
                capture confirm variable `src'
                if _rc == 0 local sumv "`sumv' `src'"
            }
            local maxv ""
            capture confirm variable new_taux_complet
            if _rc == 0 local maxv "new_taux_complet"

            * collapse (sum) turns an all-missing group into 0, which would
            * invent a report where none exists. Counting the non-missing
            * sub-rows alongside the sum lets those groups be put back to
            * missing, so the missingness table below stays truthful.
            local cnt ""
            local kk = 0
            foreach v of local sumv {
                local ++kk
                local cnt "`cnt' (count) _c`kk' = `v'"
            }

            collapse (sum) `sumv' `cnt' (max) `maxv'                            ///
                (firstnm) First_admin_level district facility datevar,          ///
                by(dname fname ym)

            local kk = 0
            foreach v of local sumv {
                local ++kk
                qui replace `v' = . if _c`kk' == 0
                drop _c`kk'
            }
            di as txt "  summed the sub-rows of each facility-month"

            * rebuild what collapse dropped
            gen byte tr   = strpos(dname, "$intv") > 0
            gen byte pre  = inrange(ym, $pre_lo,  $pre_hi)
            gen byte post = inrange(ym, $post_lo, $post_hi)
            gen byte per  = post
            gen byte month = month(dofm(ym))
            gen double t   = ym - $pre_lo
        }
        else {
            di as err `"  dup_rule "$dup_rule" not recognised — stopping."'
            exit 198
        }
    }
}
capture drop _dup

egen long fid = group(dname fname)
egen long did = group(dname)

isid fid ym

* ---- rectangularise WITHIN each facility's active window ----------------------
* A facility that opened in 2021 has no rows for 2019; those are not missing
* data, the facility did not exist. tsfill inserts rows only between a panel's
* own first and last observation, which is exactly the distinction we need.
preserve
    contract fid dname fname did tr First_admin_level
    drop _freq
    tempfile xw
    save `xw'
restore

* did and tr come back from the crosswalk, so drop them here to avoid a name
* clash on the merge; everything else row-level is rebuilt below.
drop dname fname First_admin_level district facility did tr
tsset fid ym
tsfill
merge m:1 fid using `xw', nogen

* rebuild the row-level variables on the rows tsfill inserted
replace pre   = inrange(ym, $pre_lo,  $pre_hi)
replace post  = inrange(ym, $post_lo, $post_hi)
replace per   = post
replace month = month(dofm(ym))
replace t     = ym - $pre_lo
keep if pre | post

egen int first_ym = min(ym), by(fid)
egen int last_ym  = max(ym), by(fid)
gen int n_window  = last_ym - first_ym + 1

egen byte ftag = tag(fid)
qui count if ftag
di as res _n "{hline 78}"
di as res "Facilities in the study window: " r(N)
qui count if ftag & tr
di as txt "  in Madinani: " r(N)
qui count
di as txt "Facility-months (within active windows): " r(N)
di as res "{hline 78}"


*==============================================================================*
* PART B — missingness by outcome, arm and period
*==============================================================================*

tempname MS
postfile `MS' int v str40 vname byte arm byte period                           ///
    long(n_cells n_miss) double pct_miss using "facility_missing.dta", replace

di as res _n "Missing facility-months, % (arm x period)"
di as txt %-34s "outcome" %10s "ctrl pre" %10s "ctrl post" %10s "Mad pre"      ///
    %10s "Mad post"

forvalues i = 1/$n_fvar {
    local spec "${fv`i'}"
    gettoken src spec : spec
    local dst = strtrim("`spec'")

    capture confirm variable `src'
    if _rc {
        di as err "  `src' not in the facility file — skipped"
        continue
    }

    local line = substr("`src'", 1, 34)
    local row ""
    forvalues a = 0/1 {
        forvalues p = 0/1 {
            qui count if tr == `a' & per == `p'
            local nc = r(N)
            qui count if tr == `a' & per == `p' & missing(`src')
            local nm = r(N)
            local pc = cond(`nc' > 0, 100*`nm'/`nc', .)
            local cell = string(`pc', "%9.1f")
            local row "`row' `cell'"
            post `MS' (`i') ("`src'") (`a') (`p') (`nc') (`nm') (`pc')
        }
    }
    di as txt %-34s "`line'" "`row'"
}
postclose `MS'

preserve
    use "facility_missing.dta", clear
    label define ARM 0 "Control" 1 "Madinani", replace
    label define PER 0 "Before" 1 "After", replace
    label values arm ARM
    label values period PER
    format pct_miss %6.1f
    export excel using "$outdir/tableS_facility_missing.xlsx",                 ///
        firstrow(variables) replace
restore

* ---- reporting completeness flag, kept as information -------------------------
capture confirm variable new_taux_complet
if _rc == 0 {
    di as res _n "Reporting completeness (new_taux_complet)"
    qui count if !missing(new_taux_complet)
    local nn = r(N)
    qui count if new_taux_complet < 100 & !missing(new_taux_complet)
    di as txt "  facility-months below 100%: " r(N) " of `nn' ("               ///
        %4.1f 100*r(N)/`nn' "%)"
    qui su new_taux_complet, detail
    di as txt "  median " %5.1f r(p50) ", p10 " %5.1f r(p10)
    di as txt "  Kept as reported and used as a predictor in the imputation"
    di as txt "  models; not used to delete data."
    gen byte partial = new_taux_complet < 100 if !missing(new_taux_complet)
}
else {
    di as err _n "new_taux_complet not found — completeness flag unavailable"
    gen byte partial = .
}


*==============================================================================*
* PART C — facility completeness, and the nearly-complete classification
*
* Completeness is judged on the size variable ($fsize), so that one rule
* classifies each facility once rather than differently for every outcome.
*==============================================================================*

sort fid ym
gen byte obs_size = !missing($fsize)

egen int n_obs_size = total(obs_size), by(fid)
gen double pct_obs = 100 * n_obs_size / n_window

* longest run of consecutive missing months within the active window
* running length of the current missing spell. replace, not gen: a variable
* cannot refer to itself in gen, but replace works observation by observation.
gen int gaprun = 1 - obs_size
bysort fid (ym): replace gaprun = cond(obs_size, 0, gaprun[_n-1] + 1) if _n > 1
egen int maxgap = max(gaprun), by(fid)

gen byte nearcomp = (pct_obs >= $nc_minpct) & (maxgap <= $nc_maxgap)

preserve
    keep if ftag
    di as res _n "{hline 78}"
    di as res "Facility completeness on $fsize"
    di as res "{hline 78}"
    qui su pct_obs, detail
    di as txt "  % of active months reported: median " %5.1f r(p50)            ///
        ", p10 " %5.1f r(p10) ", p25 " %5.1f r(p25)
    qui su maxgap, detail
    di as txt "  longest missing run: median " %4.0f r(p50) ", p90 "           ///
        %4.0f r(p90) ", max " %4.0f r(max)

    di as txt _n "Nearly complete (>= $nc_minpct% of months, no gap over $nc_maxgap)"
    tabulate nearcomp tr, col

    * how much of each district's volume do the nearly-complete facilities carry?
    restore, preserve
    egen double vol = total($fsize), by(did)
    egen double vol_nc = total(cond(nearcomp, $fsize, 0)), by(did)
    egen byte dtag = tag(did)
    keep if dtag
    gen double share_nc = 100 * vol_nc / vol
    qui su share_nc, detail
    di as res _n "Share of district volume carried by nearly-complete facilities"
    di as txt "  median " %5.1f r(p50) "%, p10 " %5.1f r(p10) "%, min "        ///
        %5.1f r(min) "%"
    di as txt "  A district whose share is low will have a badly distorted"
    di as txt "  series in the nearly-complete dataset — check those districts"
    di as txt "  before using it as anything but a sensitivity analysis."
    gsort share_nc
    list dname share_nc in 1/`=min(10, _N)', noobs abbrev(24) sep(0)
restore


*==============================================================================*
* PART D — extreme outliers, within facility and period
*
* Deseasonalise the log count using month-of-year effects estimated across all
* facilities, then compare each facility-month with the median of its own
* facility (and period), scaled by the median absolute deviation.
*==============================================================================*

di as res _n "{hline 78}"
di as res "Extreme outliers: robust z beyond $out_thresh, within facility"
if "$outlier_byperiod" == "all" {
    di as res "and period, for every facility"
    local byvars "fid per"
}
else {
    di as res "and, in Madinani only, within period"
    gen byte perx = cond(tr, per, 0)
    local byvars "fid perx"
}
di as res "{hline 78}"

tempname OL
postfile `OL' int v str40 vname long(n_eval n_flag) double pct_flag            ///
    using "facility_outliers.dta", replace

forvalues i = 1/$n_fvar {
    local spec "${fv`i'}"
    gettoken src spec : spec

    capture confirm variable `src'
    if _rc continue

    * one capture drop per variable: a multi-variable drop fails as a whole if
    * any single name is absent, which leaves the others behind
    foreach w in lv ds med absdev mad rz nper medcnt rat xratio {
        capture drop `w'
    }
    gen double lv = ln(`src' + 1) if !missing(`src')

    qui regress lv i.month
    predict double ds, resid

    egen int    nper = count(ds), by(`byvars')
    egen double med  = median(ds), by(`byvars')
    gen  double absdev = abs(ds - med)
    egen double mad  = median(absdev), by(`byvars')

    * 0.6745 puts the MAD on the same footing as a standard deviation for
    * normally distributed data, so the threshold reads like a z-score.
    gen double rz = 0.6745 * (ds - med) / mad if mad > 0 & !missing(mad)

    * second condition: how far from the facility's own typical month, on a
    * scale that can be stated in the Methods
    egen double medcnt = median(`src'), by(`byvars')
    gen double rat = (`src' + 1) / (medcnt + 1)
    gen byte xratio = (rat >= $out_ratio | rat <= 1/$out_ratio) if !missing(rat)
    if $out_ratio <= 1 replace xratio = 1

    capture drop outl_`i'
    gen byte outl_`i' = abs(rz) > $out_thresh & !missing(rz)                   ///
        & nper >= $out_minobs & `src' >= $out_minval & xratio == 1
    label var outl_`i' "extreme outlier: `src'"

    qui count if !missing(rz)
    local ne = r(N)
    qui count if outl_`i'
    local nf = r(N)
    local pf = cond(`ne' > 0, 100*`nf'/`ne', .)
    di as txt "  " %-36s "`src'" %6.0f `nf' " of " %7.0f `ne' " ("             ///
        %4.2f `pf' "%)"
    post `OL' (`i') ("`src'") (`ne') (`nf') (`pf')

    * ---- what other thresholds would flag -----------------------------------
    * Printed so the threshold can be chosen from the data rather than from a
    * rule of thumb. The columns are the z cut-off; all of them also require
    * the ratio condition and the minimum count.
    local scan ""
    foreach th in 4 5 6 8 10 {
        qui count if abs(rz) > `th' & !missing(rz) & nper >= $out_minobs       ///
            & `src' >= $out_minval & xratio == 1
        local cell = string(cond(`ne' > 0, 100*r(N)/`ne', .), "%7.2f")
        local scan "`scan' `cell'"
    }
    di as txt "  " %-36s "  z = 4 / 5 / 6 / 8 / 10:" "`scan'"

    * the ten most extreme, so you can eyeball whether they are errors or events
    if `nf' > 0 & `i' == 8 {
        preserve
            keep if outl_`i'
            gsort -rz
            di as txt _n "  most extreme values of `src' (positive tail):"
            list dname fname ym `src' rz in 1/`=min(8, _N)',                   ///
                noobs abbrev(22) sep(0)
        restore
    }
}
postclose `OL'

preserve
    use "facility_outliers.dta", clear
    format pct_flag %6.2f
    export excel using "$outdir/tableS_facility_outliers.xlsx",                ///
        firstrow(variables) replace
restore

di as txt _n "Aim for well under 1% per outcome. Above that the rule is"
di as txt "describing ordinary variation rather than errors, and imputing"
di as txt "those months would smooth away real signal. Use the z-scan lines"
di as txt "above to pick out_thresh, then re-run this file."
di as txt ""
di as txt "Two conditions must both hold for a value to be flagged: the robust"
di as txt "z exceeds $out_thresh, AND the value is at least $out_ratio times the"
di as txt "facility's own median month or at most one $out_ratio-th of it. The"
di as txt "second condition is what keeps small facilities from dominating the"
di as txt "flags, and it is the one to quote in the Methods."


*==============================================================================*
* PART E — figures
*==============================================================================*

* completeness distribution
preserve
    keep if ftag
    twoway (histogram pct_obs, width(5) frequency fcolor(navy%40) lcolor(navy)), ///
        xline($nc_minpct, lcolor(cranberry) lpattern(dash))                     ///
        xtitle("% of active months reported")                                   ///
        ytitle("Number of facilities")                                          ///
        title("Facility reporting completeness", size(medium))                  ///
        note("Dashed line: the nearly-complete threshold ($nc_minpct%).",       ///
             size(vsmall))                                                      ///
        legend(off) name(fcomp, replace)
    graph export "$outdir/figS_facility_completeness.png", replace width(2000)
restore

* missingness over time, by arm — does reporting itself change at launch?
preserve
    gen byte miss_size = missing($fsize)
    collapse (mean) miss_size, by(tr ym)
    replace miss_size = 100 * miss_size

    twoway (line miss_size ym if tr == 0, lcolor(navy) lwidth(medthick))        ///
           (line miss_size ym if tr == 1, lcolor(cranberry) lwidth(medthick)),  ///
        xline($launch, lcolor(gs8) lpattern(dot)) $xlab                         ///
        xtitle("") ytitle("% of facility-months missing")                       ///
        legend(order(2 "Madinani" 1 "Control districts") rows(1) size(small))   ///
        title("Missing facility reports over time", size(medium))               ///
        note("A step at the launch line in one arm only would mean reporting"   ///
             "behaviour changed with the intervention, which imputation cannot fix.", ///
             size(vsmall))                                                      ///
        name(fmiss, replace)
    graph export "$outdir/figS_facility_missing_time.png", replace width(2400)
restore

* The outlier loop leaves its working variables behind. Dropping them here
* keeps facility_panel.dta to the columns that mean something, and stops F2
* colliding with a stale copy of lv.
foreach w in lv ds med absdev mad rz nper medcnt rat xratio gaprun obs_size {
    capture drop `w'
}

compress
save "facility_panel.dta", replace

di as res _n(2) "Saved facility_panel.dta with outlier flags outl_1 ... outl_$n_fvar"
di as txt "  $outdir/tableS_facility_missing.xlsx"
di as txt "  $outdir/tableS_facility_outliers.xlsx"
di as txt "  $outdir/figS_facility_completeness.png"
di as txt "  $outdir/figS_facility_missing_time.png"
di as res _n "Read the two tables before running F2."

*==============================================================================*
* THE FIGURE TO LOOK AT FIRST
*
* figS_facility_missing_time.png. If the proportion of missing facility reports
* steps up or down at the launch line in Madinani but not in the controls, then
* reporting behaviour changed with the intervention. No imputation method fixes
* that, because the data are then missing not at random in exactly the way that
* matters, and it would need saying in the limitations. If the two arms move
* together, the missingness is a feature of the reporting system rather than of
* the intervention, and PMM under missing-at-random is reasonable.
*==============================================================================*
