*==============================================================================*
* ProCCM Côte d'Ivoire — F1a. WHAT KIND OF DUPLICATE IS IT?
*
* Diagnostic only. Nothing is changed or saved. Run it, read the three answers,
* then set $dup_rule in F0 accordingly.
*
*     do proccm_00_setup.do
*     do proccm_F0_setup.do
*     do proccm_F1a_check_duplicates.do
*==============================================================================*

version 19
clear
set more off

use "$fdata", clear

gen str60 dname = strtrim(itrim(upper(district)))
gen str80 fname = strtrim(itrim(upper(facility)))
capture confirm numeric variable datevar
if _rc {
    gen long _d = date(datevar, "DMY")
    drop datevar
    rename _d datevar
}
gen int ym = mofd(datevar)
format ym %tm

di as res _n "{hline 78}"
di as res "1. How many facility-months appear more than once?"
di as res "{hline 78}"
duplicates report dname fname ym

di as res _n "{hline 78}"
di as res "2. Are they identical rows, or do the values differ?"
di as res "{hline 78}"
di as txt "Exact duplicates across EVERY column:"
duplicates report

di as res _n "{hline 78}"
di as res "3. What do the repeated rows look like?"
di as res "{hline 78}"
duplicates tag dname fname ym, gen(_dup)
qui count if _dup > 0
if r(N) == 0 {
    di as txt "  None — the error came from somewhere else."
}
else {
    * the worst-affected facilities
    preserve
        keep if _dup > 0
        egen long _fg = group(dname fname)
        contract dname fname _dup
        gsort -_dup
        di as txt "Facilities with repeated months (top 10):"
        list dname fname _dup in 1/`=min(10, _N)', noobs abbrev(30) sep(0)
    restore

    * one example, shown in full
    qui levelsof dname if _dup > 0, local(dd)
    local d1 : word 1 of `dd'
    preserve
        keep if dname == "`d1'" & _dup > 0
        sort fname ym
        di as txt _n "Example rows from `d1':"
        list fname ym $fsize ind_1_cpn1_1st_trimester institutional_deliveries ///
            in 1/`=min(12, _N)', noobs abbrev(26) sepby(fname ym)
    restore

    * does the region label differ within a facility?
    preserve
        contract dname fname First_admin_level
        bysort dname fname: gen byte nreg = _N
        qui count if nreg > 1
        di as txt _n "Facilities carrying more than one First_admin_level: " r(N)
    restore
}

di as res _n(2) "{hline 78}"
di as res "HOW TO READ THIS"
di as res "{hline 78}"
di as txt "If (2) says the rows are exact duplicates across every column, they"
di as txt `"are a harmless export artefact. Set dup_rule to "drop"."'
di as txt ""
di as txt "If the values DIFFER, the extract is giving you sub-rows of the same"
di as txt "facility — by service, by reporting unit, or by data source. Set"
di as txt `"dup_rule to "sum": the counts add up to the facility-month total,"'
di as txt "which is what the analysis needs."
di as txt ""
di as txt "If the repeated names look like genuinely different facilities that"
di as txt "happen to share a name, summing them is still right for a"
di as txt "DISTRICT-level analysis — the district total is unaffected. It only"
di as txt "distorts the facility-level completeness and outlier rules, which"
di as txt "would then be applied to the pair as if it were one site. Check how"
di as txt "many facilities are involved before accepting that."
