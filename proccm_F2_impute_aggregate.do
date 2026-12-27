*==============================================================================*
* ProCCM Côte d'Ivoire — F2. IMPUTATION AND AGGREGATION TO DISTRICT-MONTH
*
*   A  Extreme outliers are set to missing, so that the same machinery handles
*      them as handles the gaps: an implausible value is treated as no
*      value rather than as data.
*   B  Auxiliary variables for the imputation models
*   C  Predictive mean matching, $M imputations, one outcome at a time
*   D  Aggregation to district-month, twice:
*        FULL  every facility, every month within its active window
*        NC    only the nearly-complete facilities
*
* Writes, for each of the two definitions:
*   district_mi_<x>.dta            $M imputed district-month panels, stacked
*   all_outcomes_panel_<x>.dta     the imputations averaged into one panel,
*                                  in the format files 01-08 already expect
*
* Prerequisites:  do proccm_00_setup.do
*                 do proccm_F0_setup.do
*                 do proccm_F1_facility_diagnostics.do      <- READ ITS OUTPUT
*==============================================================================*

version 19
clear
set more off

if "$fdata" == "" {
    di as err "Run proccm_F0_setup.do first."
    exit 198
}
run proccm_tools.do
foreach f in facility_panel "$popdata" {
    local ff = cond(strpos("`f'", ".dta"), "`f'", "`f'.dta")
    capture confirm file "`ff'"
    if _rc {
        di as err "`ff' not found. Run F1 first, and check \$popdata."
        exit 601
    }
}


*==============================================================================*
* PART A + B — outliers to missing, and the auxiliaries
*==============================================================================*

use "facility_panel.dta", clear

* Working variables an older run of F1 may have left in the saved file. Dropped
* here so that F2 runs against any version of facility_panel.dta.
foreach w in lv ds med absdev mad rz nper facmean facsize taux                 ///
             _fm_all _fm_dis _fs_all _fs_dis lsize {
    capture drop `w'
}

di as res _n "{hline 78}"
di as res "Setting extreme outliers to missing"
di as res "{hline 78}"

forvalues i = 1/$n_fvar {
    local spec "${fv`i'}"
    gettoken src spec : spec
    capture confirm variable `src'
    if _rc continue
    capture confirm variable outl_`i'
    if _rc {
        di as err "  outl_`i' not found — re-run F1"
        continue
    }
    qui count if outl_`i' & !missing(`src')
    local n = r(N)
    qui replace `src' = . if outl_`i'
    di as txt "  " %-36s "`src'" %6.0f `n' " values replaced by missing"
}

* ---- reporting completeness as a predictor ------------------------------------
capture confirm variable new_taux_complet
if _rc {
    gen double taux = 100
}
else {
    gen double taux = new_taux_complet
    egen double _tm = median(taux), by(fid)
    replace taux = _tm if missing(taux)
    replace taux = 100 if missing(taux)
    drop _tm
}

* ---- facility size, on the log scale ------------------------------------------
* Period-specific, like every other auxiliary here: a facility whose caseload
* changed after launch should not be described by a single number spanning both
* periods, or the imputation would pull post-intervention gaps back towards the
* pre-intervention level and bias the estimate towards the null.
gen double lsize = ln($fsize + 1)
egen double facsize = mean(lsize), by(fid per)
egen double _fs_all = mean(lsize), by(fid)
egen double _fs_dis = mean(lsize), by(did per)
replace facsize = _fs_all if missing(facsize)
replace facsize = _fs_dis if missing(facsize)
qui su lsize, meanonly
replace facsize = r(mean) if missing(facsize)
drop _fs_all _fs_dis lsize

compress
save "facility_ready.dta", replace


*==============================================================================*
* PART C + D — impute each outcome, then aggregate
*
* WITHIN DISTRICT. Predictive mean matching finds, for every missing value, the
* observed values whose predictions are closest to its own, and donates one of
* them. Run on the whole country that means searching ~178,000 donors for each
* of ~41,000 gaps, twenty times, for eleven outcomes — hours of work. Run inside
* a district the donor pool is ~1,700, which is about a hundred times less, and
* the 102 district dummies vanish from the model because they are constant.
*
* It is also the better model. A gap in a district is filled from facilities in
* that district, not from a facility 600 km away that happened to have a similar
* fitted value.
*
* One outcome at a time. Imputing all eleven jointly by chained equations would
* borrow strength across them, but the facility-level auxiliaries carry most of
* that information already, and each outcome is analysed separately downstream.
*
* The imputation model contains everything the analysis model contains —
* seasonality, time, the post-intervention indicator and its interaction with
* arm — plus the facility auxiliaries. An imputation model poorer than the
* analysis model biases the estimate towards the null, which for an evaluation
* is the worst direction to be wrong in.
*==============================================================================*

use "facility_ready.dta", clear
qui levelsof did, local(dlist)
local ndist : word count `dlist'
di as res _n "Imputing within each of `ndist' districts, $M imputations each."

tempfile acc_full acc_nc
local firstvar = 1

forvalues i = 1/$n_fvar {

    local spec "${fv`i'}"
    gettoken src spec : spec
    local dst = strtrim("`spec'")

    use in 1 using "facility_ready.dta", clear
    capture confirm variable `src'
    if _rc {
        di as err _n "`src' not in the panel — skipped"
        continue
    }

    di as res _n(2) "{hline 78}"
    di as res "IMPUTING `src'  ->  `dst'"
    di as res "{hline 78}"

    timer clear 1
    timer on 1

    tempfile pf pn
    local have_full = 0
    local have_nc   = 0
    local n_imp   = 0
    local n_fail  = 0
    local n_thin  = 0
    local dcount  = 0

    foreach d of local dlist {

        local ++dcount
        if mod(`dcount', 20) == 0 {
            di as txt "    ... district `dcount' of `ndist'"
        }

        use if did == `d' using "facility_ready.dta", clear
        keep fid did dname ym month t post tr per nearcomp `src' facsize taux

        * mi register imputed refuses a variable name longer than 29
        * characters, and several of these are 30-32. The outcome is renamed to
        * a short working name for the imputation and named back on the way out
        * by the collapse, so nothing downstream sees the difference.
        rename `src' y

        * ---- facility auxiliary, period-specific, within this district -------
        gen double lv = ln(y + 1)
        egen double facmean = mean(lv), by(fid per)
        egen double _a = mean(lv), by(fid)
        qui su lv, meanonly
        local gm = r(mean)
        replace facmean = _a if missing(facmean)
        replace facmean = `gm' if missing(facmean)
        drop _a lv

        qui count if missing(y)
        local nm = r(N)
        qui count if !missing(y)
        local nobs = r(N)

        local done = 0
        if `nm' > 0 & `nobs' >= 20 {
            mi set flong
            mi register imputed y
            mi register regular month t post tr per nearcomp ym fid dname     ///
                did facmean facsize taux

            * tr is constant inside a district, so i.tr and its interaction
            * drop out here; i.post still carries the period, and facmean is
            * period-specific, which is what protects the post-intervention
            * level in Madinani.
            capture qui mi impute pmm y =                                     ///
                i.month c.t i.post c.facmean c.facsize c.taux,                ///
                add($M) knn($knn) rseed(`=$miseed + `d'') force

            if _rc == 0 {
                local done = 1
                local n_imp = `n_imp' + `nm'
            }
            else {
                local ++n_fail
            }
        }
        else if `nm' > 0 {
            local ++n_thin
        }

        if `done' == 0 {
            * not imputed: replicate the observed data across the M slots so
            * that the stacked panel keeps its shape. Values stay missing and
            * the district drops out of that outcome's models.
            capture mi unset, asis
            foreach w in _mi_m _mi_id _mi_miss _mi_offset {
                capture drop `w'
            }
            expand $M + 1
            bysort fid ym: gen byte _mi_m = _n - 1
        }

        * ---- aggregate this district, both facility sets --------------------
        * One "have" flag per facility set, not one shared flag: a district can
        * contribute to the full panel and nothing to the nearly-complete one,
        * and appending to a file that was never written would stop the run.
        foreach samp in full nc {
            if "`samp'" == "full" local pp "`pf'"
            else                  local pp "`pn'"

            preserve
                if "`samp'" == "nc" keep if nearcomp
                keep if _mi_m > 0
                qui count
                if r(N) > 0 {
                    * nf<i> counts the facilities behind each district total: a
                    * district-month built from 4 facilities is not the same
                    * evidence as one built from 40. Indexed rather than named
                    * after the outcome, because some of these names plus a
                    * prefix would exceed Stata's 32-character limit.
                    collapse (sum) `dst' = y (count) nf`i' = y,                ///
                        by(_mi_m did dname ym)
                    if `have_`samp'' == 1 append using "`pp'"
                    save "`pp'", replace
                    local have_`samp' = 1
                }
            restore
        }
    }

    timer off 1
    qui timer list 1
    di as txt "  imputed `n_imp' values; districts that failed: `n_fail'," ///
        " too sparse to impute: `n_thin'"
    di as txt "  elapsed: " %6.1f r(t1) " seconds"

    * ---- accumulate across outcomes -------------------------------------------
    foreach samp in full nc {
        if `have_`samp'' == 0 {
            di as err "  nothing aggregated for the `samp' panel"
            continue
        }
        if "`samp'" == "full" local pp "`pf'"
        else                  local pp "`pn'"
        use "`pp'", clear
        if `firstvar' == 0 {
            merge 1:1 _mi_m did dname ym using `acc_`samp'', nogen
        }
        save `acc_`samp'', replace
    }
    local firstvar = 0
}


*==============================================================================*
* Denominators, and the two output panels
*==============================================================================*

foreach samp in full nc {

    use `acc_`samp'', clear

    * ---- denominators, from the annual population file ----------------------
    * These are projections published once a year, so they attach to a
    * district-YEAR, and every month of that year carries the same figure. That
    * is exactly the structure the district pipeline already expects: the models
    * use ln(denominator) as an offset, so a denominator constant within a year
    * puts a small step in the rate series each January, which the calendar
    * month effects absorb.
    preserve
        use "$popdata", clear
        gen str60 dname = strtrim(itrim(upper(district)))
        capture rename Year year
        capture confirm variable year
        if _rc {
            di as err "No Year/year variable in $popdata — cannot merge."
            exit 111
        }

        local keepv ""
        foreach v in Total_population Population_under_5years                   ///
                     Total_expected_pregnancies livebirths Women_15_49_years {
            capture confirm variable `v'
            if _rc == 0  local keepv "`keepv' `v'"
            else di as err "  `v' not found in $popdata"
        }
        keep dname year `keepv'
        duplicates drop dname year, force
        tempfile pop
        save `pop'
    restore

    * ---- region label, from the facility file -------------------------------
    * The population file has no First_admin_level, and the district pipeline
    * needs it for the exclusions. Taken from the facility data, using the most
    * frequent label per district in case a facility is mis-coded.
    preserve
        use "facility_ready.dta", clear
        capture confirm variable First_admin_level
        if _rc {
            clear
            set obs 1
            gen str60 dname = ""
            gen str60 First_admin_level = ""
        }
        else {
            contract dname First_admin_level
            bysort dname (_freq): keep if _n == _N
            keep dname First_admin_level
        }
        tempfile reg
        save `reg'
    restore

    gen int year = year(dofm(ym))
    merge m:1 dname year using `pop', keep(master match) gen(_mpop)
    qui count if _mpop == 1
    if r(N) > 0 {
        di as err "WARNING: " r(N) " district-months had no denominator record."
        di as err "Those rows cannot be modelled. The district names below are"
        di as err "in the facility data but not in $popdata:"
        preserve
            keep if _mpop == 1
            contract dname
            list dname, noobs abbrev(30) sep(0)
        restore
    }
    drop _mpop

    merge m:1 dname using `reg', keep(master match) nogen

    gen datevar = dofm(ym)
    format datevar %td
    gen str60 district = dname
    label var _mi_m "Imputation number"

    * _mi_m stays as an ordinary variable — it is how F3 finds each imputation —
    * but the dataset must not still be flagged as mi data, or menbreg and
    * reshape will refuse to run on it downstream.
    pc_miclear

    compress
    save "district_mi_`samp'.dta", replace
    qui su _mi_m
    di as res _n "district_mi_`samp'.dta: " r(max) " imputations, "             ///
        _N " rows in total"

    * ---- the averaged panel, for matching, descriptives and figures ----------
    * Counts are averaged across imputations and rounded, because a negative
    * binomial wants counts. This panel is what files 01, 02, 06, 07 read; the
    * stacked file above is what F3 reads for the estimates and their standard
    * errors. Averaging here is deliberate: the matched control set must be the
    * same in every imputation, or the estimates being pooled would not be
    * estimates of the same quantity.
    use "district_mi_`samp'.dta", clear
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

    gen datevar = dofm(ym)
    format datevar %td
    gen str60 district = dname
    pc_miclear
    compress
    save "all_outcomes_panel_`samp'.dta", replace
    di as res "all_outcomes_panel_`samp'.dta: " _N " district-months"
}

di as res _n(2) "Done."
di as txt "  district_mi_full.dta / district_mi_nc.dta      -> F3"
di as txt "  all_outcomes_panel_full.dta / _nc.dta          -> files 01-08"
di as txt _n "To run the existing pipeline on the fully imputed data, set"
di as txt `"  global data "all_outcomes_panel_full.dta""'
di as txt "in proccm_00_setup.do, then run files 01, 07, 02, 03, 06, 08 as before."
di as txt "Repeat with _nc.dta for the nearly-complete version."
