*==============================================================================*
* proccm_15_boxplots_S2_S6.do
* Rebuilds Supplementary Figures S2-S6 (box plots) from the final analysis
* panel, so they match Table 1, and prints the Table 1 numbers as a check.
*
*   Boxes   : the 20 matched comparison districts. Each district contributes
*             its mean monthly rate in the period (median, interquartile range,
*             whiskers to the most extreme value within 1.5 x IQR, hollow
*             circles beyond).
*   Diamonds: Madinani's mean monthly rate in the period, joined by a line.
*
* Rates are defined exactly as in Table 1:
*   per 1,000 children under five       1000 * count / under-five population
*   per 1,000 under-five consultations  1000 * count / under-five consultations
*   per 1,000 expected pregnancies      1000 * count / (expected pregnancies / 12)
*   per 1,000 expected live births      1000 * count / (expected live births / 12)
*   per 1,000 women aged 15-49          1000 * count / women aged 15-49
*   per 1,000 population                1000 * count / total population
*
* Self-contained: needs only analysis_panel_full.dta. Run from that folder.
* Output: figS2_box ... figS6_box (.png, .pdf, .gph) and table1_check.csv
* Version 2026-10-13b: footnote off by default (it was cut off in S5 and S6)
*==============================================================================*
version 19
set varabbrev off

* Working folder: the folder that holds these do-files and the data panels.
* Either cd there before running, or set it once with
*     global proccm_dir "/path/to/proccm-ci-cits"
if `"$proccm_dir"' != "" cd `"$proccm_dir"'



*------------------------------- settings ------------------------------------*
local panel  "analysis_panel_full.dta"
local c_mat  "235 104 52"      // matched comparison districts (orange, as Figure 1)
local c_madi "42 120 214"      // Madinani (blue, as Figure 1)
*------------------------------------------------------------------------------*

capture confirm file "`panel'"
if _rc {
    di as error "`panel' not found in " c(pwd) " - cd to the analysis folder first"
    exit 601
}
use "`panel'", clear
foreach v in did tr matched postd ///
    total_under_5y_consultations malaria_posit_ACT symp_trea_ORS_Zinc pneumo_antibio_prescr ///
    malaria_posit_ACT_fac_com symp_trea_ORS_Zinc_fac_com pneumo_antibio_prescr_fac_com ///
    malaria_posit_ACT_com symp_trea_ORS_Zinc_com pneumo_antibio_prescr_com ///
    ind_1_cpn1_1st_trimester pregnant_women_3rd_dose_IPT institutional_deliveries ///
    cpon_72_hours_after_delivery total_number_new_FP_users consultations_general_pop ///
    Population_under_5years Total_population Total_expected_pregnancies livebirths Women_15_49_years {
    capture confirm variable `v', exact
    if _rc {
        di as error "variable `v' not found in `panel'"
        exit 111
    }
}
keep if tr == 1 | matched == 1
quietly tab did
local nd = r(r)
quietly tab did if tr == 1
if `nd' != 21 | r(r) != 1 {
    di as error "expected Madinani + 20 matched districts; check the matched flag"
    exit 459
}
tempfile base
save `base'

*--- one panel per outcome -------------------------------------------------------*
capture program drop pc_box
program define pc_box
    syntax, YVAR(name) DEN(name) DIV(real) GName(name) TItle(string) YTitle(string) ///
        BASE(string) PF(string) CMAT(string) CMADI(string)
    preserve
    use "`base'", clear
    quietly {
        generate double r = 1000 * `yvar' / (`den' / `div') if `den' > 0 & !missing(`yvar', `den')

        * Table 1 numbers: Madinani mean and SD across months
        summarize r if tr == 1 & postd == 0
        local mb = r(mean)
        local mbs = r(sd)
        summarize r if tr == 1 & postd == 1
        local ma = r(mean)
        local mas = r(sd)

        * one value per district and period: its mean monthly rate
        collapse (mean) r (max) tr, by(did postd)

        * comparison districts: mean and SD of the district means
        summarize r if tr == 0 & postd == 0
        local cb = r(mean)
        local cbs = r(sd)
        summarize r if tr == 0 & postd == 1
        local ca = r(mean)
        local cas = r(sd)
        post `pf' ("`title'") (`mb') (`mbs') (`ma') (`mas') (`cb') (`cbs') (`ca') (`cas')

        * box statistics for the comparison districts
        generate x = postd + 1
        egen p25 = pctile(r) if tr == 0, p(25) by(postd)
        egen p50 = pctile(r) if tr == 0, p(50) by(postd)
        egen p75 = pctile(r) if tr == 0, p(75) by(postd)
        generate iqr = p75 - p25
        generate byte inl = r >= p25 - 1.5*iqr & r <= p75 + 1.5*iqr if tr == 0 & !missing(r)
        egen lo = min(cond(inl == 1, r, .)), by(postd)
        egen hi = max(cond(inl == 1, r, .)), by(postd)
        egen tag = tag(postd) if tr == 0
        generate double out = r if tr == 0 & inl == 0
    }
    twoway ///
        (rbar p25 p50 x if tag == 1, barwidth(0.45) fcolor("`cmat'%25") lcolor("`cmat'") lwidth(thin)) ///
        (rbar p50 p75 x if tag == 1, barwidth(0.45) fcolor("`cmat'%25") lcolor("`cmat'") lwidth(thin)) ///
        (rspike p75 hi x if tag == 1, lcolor("`cmat'") lwidth(thin)) ///
        (rspike lo p25 x if tag == 1, lcolor("`cmat'") lwidth(thin)) ///
        (scatter out x, msymbol(Oh) mcolor("`cmat'") msize(small)) ///
        (connected r x if tr == 1, sort lcolor("`cmadi'") lwidth(medium) ///
            mcolor("`cmadi'") msymbol(D) msize(medlarge)), ///
        xlabel(1 "Before" 2 "After", labsize(small) noticks) xscale(range(0.5 2.5)) xtitle("") ///
        ylabel(#5, angle(0) labsize(small) glcolor(gs14) glwidth(vthin)) yscale(range(0)) ///
        ytitle("`ytitle'", size(small)) ///
        title("`title'", size(medsmall) position(11) justification(left)) ///
        legend(off) graphregion(color(white)) plotregion(color(white) lcolor(none)) ///
        name(`gname', replace) nodraw
    restore
end

*--- outcomes -----------------------------------------------------------------------*
local u5  "Per 1,000 children under five"
local cm  "Per 1,000 under-five consultations"
local ep  "Per 1,000 expected pregnancies"
local eb  "Per 1,000 expected live births"
local wm  "Per 1,000 women aged 15-49"
local tp  "Per 1,000 population"
local opts base(`base') cmat(`c_mat') cmadi(`c_madi')

tempname pf
postfile `pf' str60 outcome double(madi_before madi_before_sd madi_after madi_after_sd ///
    comp_before comp_before_sd comp_after comp_after_sd) using "table1_check.dta", replace

* S2: facility level, children
pc_box, yvar(total_under_5y_consultations) den(Population_under_5years) div(1) gname(b1) title("Under-five consultations") ytitle("`u5'") pf(`pf') `opts'
pc_box, yvar(malaria_posit_ACT) den(Population_under_5years) div(1) gname(b2) title("Malaria treated with ACT") ytitle("`u5'") pf(`pf') `opts'
pc_box, yvar(symp_trea_ORS_Zinc) den(Population_under_5years) div(1) gname(b3) title("Diarrhoea treated with ORS and zinc") ytitle("`u5'") pf(`pf') `opts'
pc_box, yvar(pneumo_antibio_prescr) den(Population_under_5years) div(1) gname(b4) title("Pneumonia treated with antibiotics") ytitle("`u5'") pf(`pf') `opts'
pc_box, yvar(malaria_posit_ACT) den(total_under_5y_consultations) div(1) gname(b5) title("Malaria with ACT (case mix)") ytitle("`cm'") pf(`pf') `opts'
pc_box, yvar(symp_trea_ORS_Zinc) den(total_under_5y_consultations) div(1) gname(b6) title("Diarrhoea with ORS and zinc (case mix)") ytitle("`cm'") pf(`pf') `opts'
pc_box, yvar(pneumo_antibio_prescr) den(total_under_5y_consultations) div(1) gname(b7) title("Pneumonia with antibiotics (case mix)") ytitle("`cm'") pf(`pf') `opts'
* S3: facility and community combined
pc_box, yvar(malaria_posit_ACT_fac_com) den(Population_under_5years) div(1) gname(c1) title("Malaria treated with ACT") ytitle("`u5'") pf(`pf') `opts'
pc_box, yvar(symp_trea_ORS_Zinc_fac_com) den(Population_under_5years) div(1) gname(c2) title("Diarrhoea treated with ORS and zinc") ytitle("`u5'") pf(`pf') `opts'
pc_box, yvar(pneumo_antibio_prescr_fac_com) den(Population_under_5years) div(1) gname(c3) title("Pneumonia treated with antibiotics") ytitle("`u5'") pf(`pf') `opts'
* S4: community level
pc_box, yvar(malaria_posit_ACT_com) den(Population_under_5years) div(1) gname(d1) title("Malaria treated with ACT") ytitle("`u5'") pf(`pf') `opts'
pc_box, yvar(symp_trea_ORS_Zinc_com) den(Population_under_5years) div(1) gname(d2) title("Diarrhoea treated with ORS and zinc") ytitle("`u5'") pf(`pf') `opts'
pc_box, yvar(pneumo_antibio_prescr_com) den(Population_under_5years) div(1) gname(d3) title("Pneumonia treated with antibiotics") ytitle("`u5'") pf(`pf') `opts'
* S5: maternal
pc_box, yvar(ind_1_cpn1_1st_trimester) den(Total_expected_pregnancies) div(12) gname(e1) title("First-trimester antenatal visit") ytitle("`ep'") pf(`pf') `opts'
pc_box, yvar(pregnant_women_3rd_dose_IPT) den(Total_expected_pregnancies) div(12) gname(e2) title("Third dose of IPTp-SP") ytitle("`ep'") pf(`pf') `opts'
pc_box, yvar(institutional_deliveries) den(livebirths) div(12) gname(e3) title("Institutional deliveries") ytitle("`eb'") pf(`pf') `opts'
pc_box, yvar(cpon_72_hours_after_delivery) den(livebirths) div(12) gname(e4) title("Postnatal consultation within 72 hours") ytitle("`eb'") pf(`pf') `opts'
pc_box, yvar(total_number_new_FP_users) den(Women_15_49_years) div(1) gname(e5) title("New family planning users") ytitle("`wm'") pf(`pf') `opts'
* S6: general population
pc_box, yvar(consultations_general_pop) den(Total_population) div(1) gname(f1) title("Curative consultations, all ages") ytitle("`tp'") pf(`pf') `opts'
postclose `pf'

*--- combined figures --------------------------------------------------------------*
local key `""Boxes: 20 matched comparison districts, one mean monthly rate per district and period (median, interquartile range, whiskers to 1.5 x IQR, hollow circles beyond)." "Blue diamonds joined by a line: Madinani's mean monthly rate. Before = January 2019 to November 2022; after = January 2023 to December 2024.""'
* the explanation is in the supplement captions; set shownote 1 to print it in the image
local shownote 0
if `shownote' local look graphregion(color(white)) imargin(small) note(`key', size(vsmall) span)
else local look graphregion(color(white)) imargin(small)

graph combine b1 b2 b3 b4 b5 b6 b7, cols(4) xsize(12) ysize(6.5) iscale(0.55) `look' name(figS2, replace)
graph combine c1 c2 c3, cols(3) xsize(10) ysize(4) iscale(0.7) `look' name(figS3, replace)
graph combine d1 d2 d3, cols(3) xsize(10) ysize(4) iscale(0.7) `look' name(figS4, replace)
graph combine e1 e2 e3 e4 e5, cols(3) xsize(10) ysize(7) iscale(0.6) `look' name(figS5, replace)
graph combine f1, cols(1) xsize(5) ysize(4.5) iscale(0.9) `look' name(figS6, replace)

foreach n in 2 3 4 5 6 {
    graph display figS`n'
    graph save figS`n' "figS`n'_box.gph", replace
    graph export "figS`n'_box.png", width(2600) replace
    graph export "figS`n'_box.pdf", replace
}

*--- Table 1 check -----------------------------------------------------------------*
use "table1_check.dta", clear
format madi_* comp_* %8.1f
di as txt _n "{hline 100}" _n "Table 1 check: these should equal Table 1 (Madinani SD across months; comparison SD across district means)" _n "{hline 100}"
list outcome madi_before madi_before_sd madi_after madi_after_sd comp_before comp_before_sd comp_after comp_after_sd, ///
    noobs abbreviate(14) separator(0)
export delimited using "table1_check.csv", replace
di as txt _n "Saved: figS2_box ... figS6_box (.png .pdf .gph), table1_check.csv"
*==============================================================================*
