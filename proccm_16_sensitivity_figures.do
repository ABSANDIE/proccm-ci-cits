*==============================================================================*
* proccm_16_sensitivity_figures.do
* Rebuilds three sensitivity figures for submission:
*   Figure 2  level change in under-five consultations by number of matched
*             comparison districts (k = 5 ... 101)            -> fig2_k
*   S15       level change for every outcome, arm-specific (primary) versus
*             common pre-intervention slope                   -> figS15_trendspec
*   S16       level change for every outcome, all facilities (gaps imputed)
*             versus consistently reporting facilities only   -> figS16_completeness
*
* Changes from the old figures: "RRR" instead of "IRR", no title inside the
* image, readable log axis with fixed ticks, full outcome names, and community
* malaria left out (not estimable, as in Table 2).
*
* Data
*   Figure 2 and S16 are re-estimated here (primary model, single dataset, as
*   the old figures were), from analysis_panel_full.dta and
*   analysis_panel_nc.dta. Check the printed estimates against the text.
*   S15 is drawn from the published values (Table 2 and Supplementary Table
*   S14, pooled over 20 imputations), typed in below, so it matches the tables.
*
* Run from the analysis folder. Figure 2 needs about 7 model fits and S16 about
* 36; expect several minutes.
* Version 2026-10-13c: k sets built around the matched districts (k = 20 is the
*   main analysis by construction); forest-plot labels,
*   x-axis ticks and legends fixed
*==============================================================================*
version 19
set varabbrev off

* Working folder: the folder that holds these do-files and the data panels.
* Either cd there before running, or set it once with
*     global proccm_dir "/path/to/proccm-ci-cits"
if `"$proccm_dir"' != "" cd `"$proccm_dir"'

*------------------------------- settings ------------------------------------*
local full   "analysis_panel_full.dta"
local nc     "analysis_panel_nc.dta"
local klist  "5 10 15 20 30 50 101"
local c1     "42 120 214"            // blue, primary
local c2     "235 104 52"            // orange, alternative
*------------------------------------------------------------------------------*

foreach f in `full' `nc' {
    capture confirm file "`f'"
    if _rc {
        di as error "`f' not found in " c(pwd) " - cd to the analysis folder first"
        exit 601
    }
}

*--- outcomes: short label, count, denominator (offset = ln denominator) -----*
* community-only malaria is omitted (pre-intervention count close to zero)
local o1  "Under-five consultations|total_under_5y_consultations|Population_under_5years"
local o2  "Curative consultations, all ages|consultations_general_pop|Total_population"
local o3  "Malaria treated with ACT|malaria_posit_ACT|Population_under_5years"
local o4  "Diarrhoea treated with ORS and zinc|symp_trea_ORS_Zinc|Population_under_5years"
local o5  "Pneumonia treated with antibiotics|pneumo_antibio_prescr|Population_under_5years"
local o6  "Malaria with ACT (case mix)|malaria_posit_ACT|total_under_5y_consultations"
local o7  "Diarrhoea with ORS and zinc (case mix)|symp_trea_ORS_Zinc|total_under_5y_consultations"
local o8  "Pneumonia with antibiotics (case mix)|pneumo_antibio_prescr|total_under_5y_consultations"
local o9  "Malaria, facility + community|malaria_posit_ACT_fac_com|Population_under_5years"
local o10 "Diarrhoea, facility + community|symp_trea_ORS_Zinc_fac_com|Population_under_5years"
local o11 "Pneumonia, facility + community|pneumo_antibio_prescr_fac_com|Population_under_5years"
local o12 "Diarrhoea, community only|symp_trea_ORS_Zinc_com|Population_under_5years"
local o13 "Pneumonia, community only|pneumo_antibio_prescr_com|Population_under_5years"
local o14 "First-trimester antenatal visit|ind_1_cpn1_1st_trimester|Total_expected_pregnancies"
local o15 "Third dose of IPTp-SP|pregnant_women_3rd_dose_IPT|Total_expected_pregnancies"
local o16 "Institutional deliveries|institutional_deliveries|livebirths"
local o17 "Postnatal consultation within 72 hours|cpon_72_hours_after_delivery|livebirths"
local o18 "New family planning users|total_number_new_FP_users|Women_15_49_years"
local nout 18

* y-axis labels for the forest plots (outcome 1 at the top)
local ylab ""
forvalues i = 1/`nout' {
    gettoken lab : o`i', parse("|")
    local ylab `"`ylab' `i' "`lab'""'
}
* thin separators between outcome groups
local groups yline(2.5 8.5 11.5 13.5, lcolor(gs14) lwidth(thin))

*--- one primary-model fit; returns the level change (log RRR) and its SE -----*
capture program drop pc_fit1
program define pc_fit1, rclass
    syntax varname, OFFset(varname)
    local RHS "i.month i.tr t postd tsince tr_t tr_post tr_tsince"
    capture quietly menbreg `varlist' `RHS', offset(`offset') || did:
    if _rc | !e(converged) capture quietly menbreg `varlist' `RHS', offset(`offset') || did:, difficult
    if _rc | !e(converged) {
        di as error "  model did not converge for `varlist'"
        return scalar b  = .
        return scalar se = .
        exit
    }
    return scalar b  = _b[tr_post]
    return scalar se = _se[tr_post]
end

* common forest-plot look
local fopts xscale(log range(0.3 200)) ///
    xlabel(0.5 "0.5" 1 "1" 2 "2" 5 "5" 10 "10" 20 "20" 50 "50" 100 "100" 200 "200", labsize(small)) ///
    xline(1, lcolor(gs10) lpattern(dash) lwidth(thin)) ///
    ylabel(`ylab', angle(0) labsize(small) noticks nogrid) yscale(reverse range(0.4 18.6)) ///
    ytitle("") xtitle("Level change, RRR (95% CI), log scale", size(small)) `groups' ///
    graphregion(color(white) margin(l+25)) plotregion(color(white) lcolor(none)) ///
    xsize(9) ysize(7.5)

*==============================================================================*
* FIGURE 2: sensitivity to the number of matched comparison districts
*==============================================================================*
use "`full'", clear
* Which rank gives the matched set? Diagnostics first (district level).
* None of the stored ranks reproduces matched == 1 exactly, so the k sets are
* built around the matched districts themselves:
*   k <= 20 : the k matched districts closest to Madinani (smallest rmse)
*   k  > 20 : all 20 matched districts plus the k - 20 nearest others
* k = 20 is therefore exactly the main analysis, and the sets are nested.
preserve
quietly keep if tr == 0
quietly bysort did: keep if _n == 1
capture confirm variable rmse, exact
if _rc {
    di as error "variable rmse (trajectory distance) not found"
    exit 111
}
egen int rk_rmse = rank(rmse), unique
di as txt _n "Districts flagged matched: " _continue
count if matched == 1
foreach v in mrank mrank_rmse mrank_ls rk_rmse {
    capture confirm variable `v', exact
    if _rc continue
    quietly count if (`v' <= 20) != (matched == 1)
    di as txt %-12s "`v'" ": " r(N) " districts disagree with the matched flag"
}
di as txt _n "Matched districts with the largest rmse, and unmatched with the smallest:"
gsort -matched rmse
list did matched rmse rk_rmse in 15/25, noobs separator(0)
* nested order: matched first (by rmse), then the others (by rmse)
generate byte unm = (matched != 1)
sort unm rmse
generate int krank = _n
keep did krank
tempfile kr
save `kr'
restore
merge m:1 did using `kr', nogenerate
local rankv "krank"
di as txt "k sets: matched districts first, then nearest others (variable krank)"
generate double lnoff = ln(Population_under_5years) if Population_under_5years > 0
tempfile fullp
save `fullp'

tempname pk
postfile `pk' int k double(b se) using "fig2_k_estimates.dta", replace
foreach k of local klist {
    use `fullp', clear
    keep if tr == 1 | `rankv' <= `k'
    quietly tab did if tr == 0
    di as txt "k = `k': " r(r) " comparison districts"
    pc_fit1 total_under_5y_consultations, offset(lnoff)
    post `pk' (`k') (r(b)) (r(se))
}
postclose `pk'

use "fig2_k_estimates.dta", clear
generate double rrr = exp(b)
generate double lb  = exp(b - invnormal(0.975)*se)
generate double ub  = exp(b + invnormal(0.975)*se)
format rrr lb ub %5.2f
di as txt _n "Figure 2 estimates (text: 2.03, 2.00, 2.01, 2.00, 1.98, 2.14, 2.29)"
list k rrr lb ub, noobs separator(0)
generate double rrr_main = rrr if k == 20
twoway ///
    (rcap lb ub k, lcolor("`c1'") lwidth(medthin)) ///
    (scatter rrr k if k != 20, msymbol(O) mcolor("`c1'") msize(medium)) ///
    (scatter rrr_main k, msymbol(D) mcolor("`c1'") msize(large)), ///
    xlabel(5 10 15 20 30 50 101, labsize(small)) xscale(range(0 105)) ///
    xtitle("Number of matched comparison districts (k)", size(small)) ///
    ylabel(, angle(0) labsize(small) format(%4.1f) glcolor(gs14) glwidth(vthin)) ///
    ytitle("Level change, RRR (95% CI)", size(small)) ///
    legend(order(3 "k = 20 (main analysis)" 2 "Other values of k") rows(1) size(small) ///
        position(6) region(lcolor(none))) ///
    graphregion(color(white)) plotregion(color(white) lcolor(none)) ///
    xsize(8) ysize(5) name(fig2_k, replace)
graph save fig2_k "fig2_k.gph", replace
graph export "fig2_k.png", width(2600) replace
graph export "fig2_k.pdf", replace

*==============================================================================*
* SUPPLEMENTARY FIGURE S15: primary versus common pre-intervention slope
* values from Table 2 (primary) and Supplementary Table S14 (common slope)
*==============================================================================*
clear
input byte id double p double p_lb double p_ub double c double c_lb double c_ub
 1  2.00  1.55   2.57  1.71  1.37   2.13
 2  2.20  1.76   2.74  1.92  1.58   2.32
 3  1.25  0.87   1.80  0.92  0.67   1.28
 4  1.91  1.21   3.03  1.82  1.21   2.71
 5  1.55  1.01   2.36  2.02  1.40   2.93
 6  0.63  0.48   0.83  0.55  0.44   0.70
 7  0.94  0.60   1.47  1.06  0.72   1.56
 8  0.75  0.51   1.11  1.17  0.84   1.62
 9  1.87  1.32   2.66  1.31  0.96   1.79
10  8.37  5.29  13.24  7.09  4.79  10.51
11  4.97  3.34   7.41  4.59  3.25   6.49
12 55.53 16.63 185.42 49.77 18.45 134.29
13 23.12  8.97  59.57 15.18  7.18  32.07
14  1.40  0.99   1.99  2.00  1.48   2.71
15  1.36  1.06   1.75  1.36  1.09   1.69
16  1.01  0.76   1.35  0.92  0.72   1.18
17  1.03  0.77   1.38  0.97  0.76   1.25
18  1.94  1.26   2.99  2.24  1.54   3.25
end
generate double y1 = id - 0.17
generate double y2 = id + 0.17
twoway ///
    (rcap p_lb p_ub y1, horizontal lcolor("`c1'") lwidth(medthin)) ///
    (scatter y1 p, msymbol(O) mcolor("`c1'") msize(medsmall)) ///
    (rcap c_lb c_ub y2, horizontal lcolor("`c2'") lwidth(medthin)) ///
    (scatter y2 c, msymbol(T) mcolor("`c2'") msize(medsmall)), ///
    `fopts' ///
    legend(order(2 "Arm-specific pre-intervention slope (primary)" 4 "Common pre-intervention slope") ///
        cols(1) size(small) position(6) region(lcolor(none))) ///
    name(figS15, replace)
graph save figS15 "figS15_trendspec.gph", replace
graph export "figS15_trendspec.png", width(2600) replace
graph export "figS15_trendspec.pdf", replace

*==============================================================================*
* SUPPLEMENTARY FIGURE S16: all facilities versus consistently reporting only
*==============================================================================*
tempname pc
postfile `pc' byte id str4 panel double(b se) using "figS16_estimates.dta", replace
foreach P in full nc {
    use "``P''", clear
    keep if tr == 1 | matched == 1
    quietly tab did
    di as txt _n "Panel `P': " r(r) " districts"
    forvalues i = 1/`nout' {
        tokenize "`o`i''", parse("|")
        local lab "`1'"
        local y   "`3'"
        local den "`5'"
        capture drop lnoff
        quietly generate double lnoff = ln(`den') if `den' > 0
        di as txt "  `lab'"
        pc_fit1 `y', offset(lnoff)
        post `pc' (`i') ("`P'") (r(b)) (r(se))
    }
}
postclose `pc'

use "figS16_estimates.dta", clear
reshape wide b se, i(id) j(panel) string
foreach P in full nc {
    generate double r_`P'  = exp(b`P')
    generate double lb_`P' = exp(b`P' - invnormal(0.975)*se`P')
    generate double ub_`P' = exp(b`P' + invnormal(0.975)*se`P')
}
* difference between the two datasets in units of the primary standard error
generate double diff_se = (bnc - bfull) / sefull
format r_* lb_* ub_* %6.2f
format diff_se %5.2f
di as txt _n "S16 estimates (text: primary 2.02 nc vs 2.00 full; largest difference 1.6 SE)"
list id r_full lb_full ub_full r_nc lb_nc ub_nc diff_se, noobs separator(0)
quietly summarize diff_se
di as txt "Largest absolute difference: " %4.2f max(abs(r(min)), abs(r(max))) " primary SEs"

generate double y1 = id - 0.17
generate double y2 = id + 0.17
twoway ///
    (rcap lb_full ub_full y1, horizontal lcolor("`c1'") lwidth(medthin)) ///
    (scatter y1 r_full, msymbol(O) mcolor("`c1'") msize(medsmall)) ///
    (rcap lb_nc ub_nc y2, horizontal lcolor("`c2'") lwidth(medthin)) ///
    (scatter y2 r_nc, msymbol(S) mcolor("`c2'") msize(medsmall)), ///
    `fopts' ///
    legend(order(2 "All facilities, gaps imputed (primary)" 4 "Consistently reporting facilities only") ///
        cols(1) size(small) position(6) region(lcolor(none))) ///
    name(figS16, replace)
graph save figS16 "figS16_completeness.gph", replace
graph export "figS16_completeness.png", width(2600) replace
graph export "figS16_completeness.pdf", replace

di as txt _n "Saved: fig2_k, figS15_trendspec, figS16_completeness (.png .pdf .gph)"
*==============================================================================*
