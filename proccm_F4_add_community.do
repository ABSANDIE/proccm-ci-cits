*==============================================================================*
* ProCCM Côte d'Ivoire — F4. ADD THE COMMUNITY DATA AND BUILD THE COMBINED
*                            OUTCOMES
*
* The community file is already at district-month level, so it joins after the
* facility data have been imputed and aggregated, not before. For each of the
* three conditions this file creates:
*
*   <x>          facility only        (from F2, imputed)
*   <x>_com      community only       (as reported, not imputed)
*   <x>_fac_com  the two added        (the comparative outcome)
*
* It does this inside every imputation, so the combined outcome inherits the
* imputation uncertainty of its facility component and F3 pools it correctly.
*
* Prerequisites:  do proccm_00_setup.do
*                 do proccm_F0_setup.do
*                 do proccm_F2_impute_aggregate.do
*
*     do proccm_F4_add_community.do
*
* Then, for whichever panel you are analysing:
*     global data "all_outcomes_panel_full.dta"   (or _nc.dta)
*     global data2 ""                             <- community is now inside it
*     do proccm_01_prepare_match.do  ... and the rest as usual
*==============================================================================*

version 19
clear
set more off

if "$n_com" == "" {
    di as err "Run proccm_F0_setup.do first."
    exit 198
}
run proccm_tools.do
if "$cdata" == "" {
    di as err "No community file set (\$cdata is empty) — nothing to do."
    exit 0
}
capture confirm file "$cdata"
if _rc {
    di as err `"File not found: "$cdata""'
    exit 601
}


*==============================================================================*
* Prepare the community file once
*==============================================================================*

use "$cdata", clear

gen str60 dname = strtrim(itrim(upper(district)))
capture confirm numeric variable datevar
if _rc {
    gen long _d = date(datevar, "DMY")
    assert !missing(_d)
    drop datevar
    rename _d datevar
}
gen int ym = mofd(datevar)

keep dname ym *_com
duplicates drop dname ym, force

* ---- what is missing, and what would "zero" assert? --------------------------
gen byte trc = strpos(dname, "$intv") > 0
gen byte prec  = inrange(ym, $pre_lo,  $pre_hi)
gen byte postc = inrange(ym, $post_lo, $post_hi)

di as res _n "{hline 78}"
di as res "Community file: missing values and structural zeros"
di as res "{hline 78}"
di as txt %-34s "variable" %10s "missing" %10s "zero" %14s "Madinani mean"
forvalues c = 1/$n_com {
    local spec "${cm`c'}"
    gettoken fvar spec : spec
    gettoken cvar spec : spec
    gettoken bvar spec : spec

    capture confirm variable `cvar'
    if _rc {
        di as err "  `cvar' not in the community file"
        continue
    }
    qui count
    local nt = r(N)
    qui count if missing(`cvar')
    local nm = r(N)
    qui count if `cvar' == 0
    local nz = r(N)
    qui su `cvar' if trc, meanonly
    local mm = r(mean)
    di as txt %-34s "`cvar'" %9.1f 100*`nm'/`nt' "%" %9.1f 100*`nz'/`nt' "%"   ///
        %14.1f `mm'
}
di as txt _n `"com_missing is set to "$com_missing"."'
if "$com_missing" == "missing" {
    di as txt "  A district-month with no community record has a MISSING"
    di as txt "  combined outcome and is dropped by the model. Safe, but it"
    di as txt "  discards the facility information for that month too."
}
else {
    di as txt "  A district-month with no community record is treated as ZERO"
    di as txt "  community activity. Defensible only if you know the file"
    di as txt "  records a genuine zero rather than omitting the row."
}
drop trc prec postc

tempfile com
save `com'


*==============================================================================*
* Join to both panels, in every imputation
*==============================================================================*

foreach samp in full nc {

    capture confirm file "district_mi_`samp'.dta"
    if _rc {
        di as err _n "district_mi_`samp'.dta not found — skipped"
        continue
    }

    di as res _n(2) "{hline 78}"
    di as res "Panel: `samp'"
    di as res "{hline 78}"

    use "district_mi_`samp'.dta", clear
    pc_miclear

    * drop any earlier copies, so the file can be rebuilt without accumulating
    forvalues c = 1/$n_com {
        local spec "${cm`c'}"
        gettoken fvar spec : spec
        gettoken cvar spec : spec
        gettoken bvar spec : spec
        capture drop `cvar'
        capture drop `bvar'
    }

    merge m:1 dname ym using `com', keep(master match) gen(_mcom)
    qui count if _mcom == 1
    local nun = r(N)
    qui count
    di as txt "  district-months with no community record: `nun' of " r(N)
    drop _mcom

    forvalues c = 1/$n_com {
        local spec "${cm`c'}"
        gettoken fvar spec : spec
        gettoken cvar spec : spec
        gettoken bvar spec : spec

        capture confirm variable `fvar'
        if _rc {
            di as err "  `fvar' not in the panel — `bvar' not created"
            continue
        }
        capture confirm variable `cvar'
        if _rc {
            di as err "  `cvar' not merged — `bvar' not created"
            continue
        }

        if "$com_missing" == "zero" {
            qui replace `cvar' = 0 if missing(`cvar')
        }

        gen double `bvar' = `fvar' + `cvar'
        label var `cvar' "Community only"
        label var `bvar' "Facility and community"

        qui count if missing(`bvar') & !missing(`fvar')
        di as txt "  " %-32s "`bvar'" " lost to a missing community value: " r(N)

        * the identity must hold inside every imputation, before averaging
        pc_faccom, fac(`fvar') com(`cvar') both(`bvar') tolerance(0)
    }

    pc_miclear
    compress
    save "district_mi_`samp'.dta", replace


    *--------------------------------------------------------------------------
    * Rebuild the averaged panel that files 01-08 read
    *
    * The community columns are identical in every imputation, so averaging
    * leaves them unchanged; only the facility component and the combined
    * outcome are averaged, then rounded back to counts.
    *--------------------------------------------------------------------------
    ds _mi_m did dname ym year datevar district First_admin_level              ///
       Population_under_5years Total_population Total_expected_pregnancies     ///
       livebirths Women_15_49_years, not
    local outv "`r(varlist)'"

    collapse (mean) `outv' (first) First_admin_level Population_under_5years   ///
        Total_population Total_expected_pregnancies livebirths                 ///
        Women_15_49_years year, by(dname ym)

    foreach v of local outv {
        replace `v' = round(`v')
    }

    *--------------------------------------------------------------------------
    * Rebuild the combined column from its two parts, AFTER the rounding
    *
    * Averaging the sum and summing the averages agree in exact arithmetic but
    * not after each column is rounded back to a whole count, and the facility
    * component is averaged over a slightly different set of imputations from the
    * combined one wherever a community value is missing. Either discrepancy is
    * small, but the combined outcome is defined as the sum, and a reader who
    * divides community by combined must get a share that cannot exceed 100%.
    * So it is recomputed rather than averaged, and then verified.
    *--------------------------------------------------------------------------
    forvalues c = 1/$n_com {
        local spec "${cm`c'}"
        gettoken fvar spec : spec
        gettoken cvar spec : spec
        gettoken bvar spec : spec
        capture confirm variable `bvar'
        if _rc continue
        capture confirm variable `cvar'
        if _rc continue
        qui replace `bvar' = `fvar' + `cvar'
        pc_faccom, fac(`fvar') com(`cvar') both(`bvar') tolerance(0)
    }

    gen datevar = dofm(ym)
    format datevar %td
    gen str60 district = dname
    pc_miclear
    compress
    save "all_outcomes_panel_`samp'.dta", replace
    di as res "  all_outcomes_panel_`samp'.dta rebuilt: " _N " district-months"

    * ---- a quick look at what the combined outcome looks like ----------------
    gen byte trx = strpos(dname, "$intv") > 0
    gen byte postx = inrange(ym, $post_lo, $post_hi)
    forvalues c = 1/$n_com {
        local spec "${cm`c'}"
        gettoken fvar spec : spec
        gettoken cvar spec : spec
        gettoken bvar spec : spec
        capture confirm variable `bvar'
        if _rc continue
        qui su `cvar' if trx & !postx, meanonly
        local a = r(mean)
        qui su `cvar' if trx & postx, meanonly
        local b = r(mean)
        qui su `fvar' if trx & !postx, meanonly
        local c1 = r(mean)
        qui su `fvar' if trx & postx, meanonly
        local d = r(mean)
        di as txt "  Madinani, " %-28s "`fvar'" ": facility " %8.1f `c1'       ///
            " -> " %8.1f `d' ",  community " %8.1f `a' " -> " %8.1f `b'

        * the community share, which is bounded by construction and is the
        * quantity that gave the problem away when it printed above 100%
        capture drop _shr
        qui gen double _shr = `cvar' / `bvar' if `bvar' > 0 & !missing(`bvar', `cvar')
        qui su _shr if trx & !postx, meanonly
        local s0 = 100*r(mean)
        qui su _shr if trx & postx, meanonly
        local s1 = 100*r(mean)
        qui count if _shr > 1 & !missing(_shr)
        local nbad = r(N)
        di as txt "      community share: " %5.1f `s0' "% before, " %5.1f `s1'  ///
            "% after"
        if `nbad' > 0 {
            di as err "      `nbad' district-months have a share above 100% —"
            di as err "      impossible if the combined outcome is the sum."
        }
        capture drop _shr
    }
    drop trx postx
}


di as res _n(2) "Done."
di as txt "  district_mi_full.dta / district_mi_nc.dta   now carry _com and _fac_com"
di as txt "  all_outcomes_panel_full.dta / _nc.dta       rebuilt to match"
di as txt _n "In proccm_00_setup.do set:"
di as txt `"    global data  "all_outcomes_panel_full.dta""'
di as txt `"    global data2 """'
di as txt "then run files 01, 07, 02, 03, 06, 08 — and F3 for the pooled estimates."

*==============================================================================*
* WHAT TO EXPECT, AND WHAT IT MEANS
*
* Outcomes 14-16 (facility and community combined) are the comparative
* estimates. Every district has facility care, so the comparison is between
* like and like, and the question they answer — were more children treated —
* is the one the paper is about.
*
* Outcomes 17-19 (community only) will almost certainly show a control arm of
* zeros. File 02 prints the proportion for each, and file 06 handles them
* descriptively. Do not report an IRR for them against a control group that
* does not have the service.
*
* The pair of numbers printed above for Madinani is the whole story in
* miniature. If facility stays flat while community rises, community health
* workers added treatment; if facility falls as community rises, they shifted
* where treatment happened. The combined outcome distinguishes the two, and
* neither the facility-only nor the community-only series can do it alone.
*==============================================================================*
