*==============================================================================*
* ProCCM Côte d'Ivoire — 01. PANEL PREPARATION AND SELECTION OF THE CONTROLS
*
*   A. Data preparation and quality checks
*   B. Pre-intervention level and slope for every district
*   C. Trajectory distance from Madinani           <- the matching criterion
*   D. Selection of the k nearest districts        -> matched_controls.dta
*   E. Balance and parallel-trends checks
*   F. Figure 1: Madinani against the matched control distribution
*
* Saves analysis_panel.dta and matched_controls.dta, which every later file
* reads. The matched set is chosen ONCE, on the primary outcome, and applied
* unchanged to all the others.
*
* Prerequisite:  do proccm_00_setup.do
*==============================================================================*

version 19
clear
set more off

if "$k" == "" | "$launch" == "" {
    di as err "Settings not loaded. Run:  do proccm_00_setup.do"
    exit 198
}
run proccm_tools.do

capture confirm file "$data"
if _rc {
    di as err `"File not found: "$data""'
    di as err `"Working directory is: `c(pwd)'"'
    exit 601
}


*==============================================================================*
* PART A — data preparation
*==============================================================================*

use "$data", clear
pc_miclear

*------------------------------------------------------------------------------
* Clear any derived columns the panel already carries
*
* A panel built by F2/F4 arrives with dname, ym, year and the numeric district
* id already in it. This file rebuilds all of them from district and datevar,
* so they are dropped first: recreating them the same way every time is what
* keeps a facility-built panel and a hand-built one interchangeable. The
* matching columns are dropped too, so that re-running this file re-selects the
* controls rather than merging onto a stale set.
*
* Each name is confirmed to exist EXACTLY before it is dropped. Without that,
* "pre" — which is in this list and is not usually a variable at this point —
* is a unique abbreviation of pregnant_women_3rd_dose_IPT, and Stata quietly
* drops the IPTp-SP numerator instead of doing nothing. That is precisely what
* happened in the first full run. file 00 also turns abbreviation off, so this
* is the second of two locks on the same door; both are cheap.
*------------------------------------------------------------------------------
foreach v in dname did ym year pre post month month_count treat tr              ///
             t postd tsince tr_t tr_post tr_tsince tc tr_tc                     ///
             insample matched mrank mrank_rmse mrank_ls rmse                    ///
             pre_level pre_slope se_slope slope_rank ismad dist_ls {
    capture confirm variable `v', exact
    if _rc == 0 drop `v'
}

* Nothing an outcome needs should have gone with them. Checked, rather than
* assumed, because the failure mode is silence: a missing numerator reappears
* thirty pages later as "outcome skipped".
local gone ""
forvalues j = 1/$n_out {
    local spec "${out`j'}"
    gettoken cv spec : spec
    capture confirm variable `cv', exact
    if _rc {
        local dup = 0
        foreach g of local gone {
            if "`g'" == "`cv'" local dup = 1
        }
        if `dup' == 0 local gone "`gone' `cv'"
    }
}
if "`gone'" != "" {
    di as err _n "{hline 78}"
    di as err "Outcome variables not present in this panel:"
    di as err "  `gone'"
    di as err "If one of these was in the panel when it was saved, something in"
    di as err "this file removed it — check the drop list above for a name that"
    di as err "abbreviates it."
    di as err "{hline 78}"
}

* ---- district name and numeric id --------------------------------------------
gen str60 dname = strtrim(itrim(upper(district)))
encode dname, gen(did)
label var did "District"

* ---- monthly date -------------------------------------------------------------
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
label var ym "Month"

isid did ym

* ---- merge the community / community+facility panel ---------------------------
* Matched on the harmonised district name and month rather than on the raw
* strings, so that spacing, case and accents cannot break the join.
if "$data2" != "" {
    capture confirm file "$data2"
    if _rc {
        di as err `"WARNING: "$data2" not found — the community outcomes"'
        di as err "(14-19) will be skipped."
    }
    else {
        tempfile extra
        preserve
            use "$data2", clear
            gen str60 dname = strtrim(itrim(upper(district)))
            capture confirm numeric variable datevar
            if _rc {
                gen long _d = date(datevar, "DMY")
                assert !missing(_d)
                drop datevar
                rename _d datevar
            }
            gen int ym = mofd(datevar)
            drop district datevar
            * denominators and labels already exist in the main panel; keeping a
            * second copy would silently create Population_under_5years_1
            capture drop Population_under_5years
            capture drop First_admin_level
            duplicates drop dname ym, force
            save `extra'
        restore

        merge 1:1 dname ym using `extra', keep(master match) gen(_mg)
        qui count if _mg == 3
        local nm = r(N)
        qui count
        di as res _n "Community panel merged: " `nm' " of " r(N)               ///
            " district-months matched"
        qui count if _mg == 1
        if r(N) > 0 {
            di as err "  " r(N) " district-months had no community record."
            di as err "  Those months are missing for outcomes 14-19, which is"
            di as err "  not the same as zero — check whether that is right."
        }
        drop _mg
    }
}

* ---- is the combined outcome really the sum of its parts? ---------------------
* Whichever route built this panel, <x>_fac_com must equal <x> + <x>_com. It can
* silently fail to — a stale column from an earlier merge survives, or the
* community variable counts a different case definition — and nothing downstream
* would complain: the model fits, the table prints, and only the community share
* betrays it by exceeding 100%. Checked here, on the panel every later file
* reads, so it cannot pass unnoticed twice.
if "$n_com" != "" {
    di as res _n "{hline 78}"
    di as res "Facility + community arithmetic"
    di as res "{hline 78}"
    local nbad_all = 0
    forvalues c = 1/$n_com {
        local spec "${cm`c'}"
        gettoken fv spec : spec
        gettoken cv spec : spec
        gettoken bv spec : spec
        local ok = 1
        foreach v in `fv' `cv' `bv' {
            capture confirm variable `v'
            if _rc local ok = 0
        }
        if `ok' == 0 {
            di as txt "    `bv' or its parts not in this panel — not checked"
            continue
        }
        pc_faccom, fac(`fv') com(`cv') both(`bv')
        local nbad_all = `nbad_all' + r(nbad)
    }
    if `nbad_all' > 0 {
        di as err _n "  The combined outcomes are inconsistent with their parts."
        di as err "  Rebuild the panel with proccm_F4_add_community.do, and do"
        di as err "  not report outcomes 14-19 from this panel."
    }
}
else di as txt _n "n_com not set (F0 not loaded) — combined outcomes not checked."

* ---- denominator checks -------------------------------------------------------
gen int year = year(dofm(ym))

di as res _n "{hline 78}"
di as res "Denominator checks"
di as res "{hline 78}"
foreach p in Population_under_5years Total_population Total_expected_pregnancies ///
             livebirths Women_15_49_years {
    capture confirm variable `p'
    if _rc {
        di as err "  `p' not found in the panel"
        continue
    }
    foreach w in _pmin _pmax {
        capture drop `w'
    }
    bysort did year: egen double _pmin = min(`p')
    bysort did year: egen double _pmax = max(`p')
    qui count if _pmin != _pmax & !missing(_pmin, _pmax)
    local nv = r(N)
    qui count if missing(`p') | `p' <= 0
    di as txt "  " %-30s "`p'" ": varies within district-year in " `nv'          ///
        " rows; missing or non-positive in " r(N) " rows"
    drop _pmin _pmax
}
di as txt "(a denominator that varies within a district-year, or is zero, is a"
di as txt " data problem — chase it before reading any estimate)"

* ---- optional smoothing of the annual step ------------------------------------
if $smoothpop {
    foreach p in Population_under_5years Total_population                       ///
                 Total_expected_pregnancies livebirths Women_15_49_years {
        capture confirm variable `p'
        if _rc continue
        foreach w in _a _s {
            capture drop `w'
        }
        gen double _a = ln(`p') if month(dofm(ym)) == 7
        bysort did (ym): ipolate _a ym, gen(_s) epolate
        replace `p' = exp(_s) if !missing(_s)
        drop _a _s
    }
    di as txt _n "Denominators smoothed across months (ln-linear interpolation)."
}

* ---- exclusions ---------------------------------------------------------------
gen byte drop_it = 0
foreach r of global excl_region {
    replace drop_it = 1 if strpos(upper(strtrim(First_admin_level)), "`r'") > 0
}
foreach d of global excl_district {
    replace drop_it = 1 if strpos(dname, "`d'") > 0
}
* A panel built by F1/F2 has already had these districts removed, so there is
* usually nothing left to exclude here. Report only if there is.
qui count if drop_it
if r(N) > 0 {
    preserve
        keep if drop_it
        contract dname First_admin_level
        di as txt _n "Districts excluded:"
        list dname First_admin_level, noobs abbrev(28) sep(0)
    restore
}
else {
    di as txt _n "No districts to exclude — already removed upstream."
}
drop if drop_it
drop drop_it

* ---- periods, arm, model terms -------------------------------------------------
gen byte pre   = inrange(ym, $pre_lo,  $pre_hi)
gen byte post  = inrange(ym, $post_lo, $post_hi)
keep if pre | post

gen byte month       = month(dofm(ym))
gen int  month_count = ym - $pre_lo
gen byte treat       = strpos(dname, "$intv") > 0
gen byte tr          = treat

qui levelsof did if treat, local(mad_l)
if `: word count `mad_l'' != 1 {
    di as err `"Expected exactly one district matching "$intv""'
    preserve
        contract dname
        list dname if strpos(dname, substr("$intv", 1, 4)), noobs abbrev(28)
    restore
    exit 459
}
global madid = `mad_l'

gen double t         = ym - $pre_lo          // calendar time, months
gen byte   postd     = post                  // step at launch, both arms
gen double tsince    = max(0, ym - $launch)  // months since launch, both arms
gen double tr_t      = tr * t                // arm-specific pre-intervention trend
gen byte   tr_post   = tr * postd            // LEVEL CHANGE   <-- estimand
gen double tr_tsince = tr * tsince           // TREND CHANGE   <-- estimand

qui su month_count if pre
gen double tc    = month_count - r(mean)     // centred on the pre-period midpoint
gen double tr_tc = tr * tc

egen byte _tag = tag(did)
qui count if _tag
di as res _n "Districts after exclusions: " r(N)
drop _tag

* ---- the primary outcome, on which the matching is done ------------------------
local spec "$out1"
gettoken PC spec : spec
gettoken PD spec : spec
global prim_count "`PC'"
global prim_denom "`PD'"
global prim_label = strtrim("`spec'")
di as txt "Primary outcome: $prim_label  [$prim_count / $prim_denom]"

pc_outcome, count($prim_count) denom($prim_denom)

egen byte _tag = tag(did)
qui su n_pre_jm if _tag
di as txt "Usable pre-intervention months per district: min " r(min)            ///
    ", max " r(max)
qui count if _tag & !elig_j
di as txt "Districts with fewer than $min_pre pre-intervention months: " r(N)   ///
    " (excluded from matching)"
drop _tag


*==============================================================================*
* PART B — pre-intervention level and slope, per district
*==============================================================================*

preserve
    contract did dname
    drop _freq
    tempfile names
    save `names'
restore

preserve
    keep if pre & !missing(lrate) & matchok
    statsby pre_slope = _b[tc] se_slope = _se[tc] pre_level = _b[_cons],        ///
            by(did) clear:                                                      ///
            regress lrate tc i.month
    tempfile slopes
    save `slopes'
restore


*==============================================================================*
* PART C — trajectory distance from Madinani
*
* Deseasonalise the log rate, remove each district's own pre-intervention mean,
* then take the root mean square distance from Madinani's trajectory. This
* compares the whole pre-intervention path rather than two summary statistics,
* which is the criterion synthetic control methods use.
*==============================================================================*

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

    bysort ym: egen double shape_mad = max(cond(treat, shape, .))
    gen double sqdiff = (shape - shape_mad)^2

    collapse (mean) msd = sqdiff (count) n_match = sqdiff, by(did)
    gen double rmse = sqrt(msd)
    drop if n_match < $min_pre

    tempfile traj
    save `traj'
restore


*==============================================================================*
* PART D — select the k nearest
*==============================================================================*

preserve
    use `slopes', clear
    merge 1:1 did using `traj',  keep(match) nogen
    merge 1:1 did using `names', keep(match) nogen

    gen byte ismad = (did == $madid)
    count if ismad
    assert r(N) == 1

    * ---- is Madinani's own pre-intervention trend unusual? --------------------
    sort pre_slope
    gen int slope_rank = _n
    count
    local N = r(N)
    qui su slope_rank if ismad, meanonly
    local msr = r(mean)
    qui su pre_slope if ismad, meanonly
    local ms = r(mean)
    qui su se_slope if ismad, meanonly
    local mse = r(mean)
    di as res _n "Madinani pre-intervention slope = " %7.4f `ms'                ///
        " log-rate/month (SE " %6.4f `mse' "), rank " `msr' " of " `N'          ///
        "  (1 = steepest decline)"

    * ---- the two candidate distances -----------------------------------------
    foreach v in pre_level pre_slope {
        qui su `v'
        gen double z_`v' = (`v' - r(mean)) / r(sd)
    }
    qui su z_pre_level if ismad, meanonly
    local zl = r(mean)
    qui su z_pre_slope if ismad, meanonly
    local zs = r(mean)
    gen double dist_ls = sqrt($w_slope*(z_pre_slope - `zs')^2 + (z_pre_level - `zl')^2)

    gsort rmse
    gen int mrank_rmse = _n
    gsort dist_ls
    gen int mrank_ls = _n
    assert ismad if mrank_rmse == 1
    assert ismad if mrank_ls == 1

    qui count if inrange(mrank_rmse, 2, $k+1) & inrange(mrank_ls, 2, $k+1)
    di as txt "Districts chosen by both matching rules at k = $k: " r(N) " of $k"

    gen int  mrank   = cond("$matchon" == "ls", mrank_ls, mrank_rmse)
    gen byte matched = inrange(mrank, 2, $k + 1)

    di as txt _n "Madinani and its $k nearest districts (rule: $matchon)"
    gsort mrank
    list mrank dname rmse pre_level pre_slope in 1/`=$k+1',                     ///
        noobs abbrev(26) sep(0)

    keep did dname ismad matched mrank mrank_rmse mrank_ls rmse dist_ls         ///
         pre_level pre_slope se_slope slope_rank
    save "matched_controls.dta", replace
    export excel using "$outdir/tableS_matched_controls.xlsx",                  ///
        firstrow(variables) replace
restore

merge m:1 did using "matched_controls.dta",                                     ///
    keepusing(matched mrank mrank_rmse mrank_ls rmse pre_level pre_slope)       ///
    keep(master match) nogen
replace matched = 0 if missing(matched)
gen byte insample = tr | matched


*==============================================================================*
* PART E — balance and parallel-trends checks, primary outcome
*==============================================================================*

preserve
    keep if insample
    collapse (first) pre_level pre_slope rmse, by(did tr)
    di as txt _n "Pre-intervention level, slope and trajectory distance, by arm"
    tabstat pre_level pre_slope rmse, by(tr) stat(n mean sd min max) nototal
restore

di as txt _n "Differential pre-intervention trend, MATCHED sample"
pc_fit $prim_count lcnt "$PRET_RHS" "if pre & insample & elig_j" tr_tc
di as res "  trend ratio = " %6.4f exp(r(b1)) "   p = "                         ///
    %5.3f 2*normal(-abs(r(b1)/r(se1))) "   [" r(method) "]"

di as txt _n "Differential pre-intervention trend, ALL eligible districts"
pc_fit $prim_count lcnt "$PRET_RHS" "if pre & elig_j" tr_tc
di as res "  trend ratio = " %6.4f exp(r(b1)) "   p = "                         ///
    %5.3f 2*normal(-abs(r(b1)/r(se1))) "   [" r(method) "]"


*==============================================================================*
* PART F — Figure 1: Madinani against the matched control distribution
*==============================================================================*

preserve
    keep if insample
    collapse (median) med = rate1000 (p25) p25 = rate1000 (p75) p75 = rate1000  ///
             if !tr, by(ym)
    tempfile ctrl
    save `ctrl'
restore

preserve
    keep if tr
    keep ym rate1000
    rename rate1000 madinani
    merge 1:1 ym using `ctrl', nogen
    sort ym

    twoway (rarea p75 p25 ym, color(gs13))                                      ///
           (line med ym, lcolor(gs6))                                           ///
           (line madinani ym, lcolor(cranberry) lwidth(medthick)),              ///
        xline($launch, lpattern(dash) lcolor(gs8)) $xlab                        ///
        xtitle("") ytitle("Under-five consultations per 1,000 per month")       ///
        legend(order(3 "Madinani" 2 "Matched controls, median"                  ///
                     1 "Matched controls, IQR") rows(1) size(small))            ///
        title("Madinani and its $k matched control districts", size(medium))    ///
        name(matched_trends, replace)
    graph export "$outdir/fig1_matched_trends.png", replace width(2200)
restore


*==============================================================================*
* Save the analysis panel for the later files
*==============================================================================*

foreach v in den lnp rate1000 lrate lcnt n_pre_j n_pre_jm n_pos_j n_pos_jm ///
             elig_j matchok {
    capture drop `v'
}
compress
save "analysis_panel.dta", replace

di as res _n "Saved analysis_panel.dta and matched_controls.dta."
di as res "Next:  do proccm_02_analyses.do"
