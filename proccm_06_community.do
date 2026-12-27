*==============================================================================*
* ProCCM Côte d'Ivoire — 06. THE COMMUNITY COMPONENT
*
* The community-only outcomes cannot be handled the way the others are. ProCCM
* is a community case management programme, so in districts without it there may
* be no community treatment to measure. Where the control arm is empty, a
* controlled interrupted time series has nothing to compare against: the
* estimate would not be "Madinani improved more than its controls" but
* "Madinani has a programme and its controls do not", which is the design and
* not a result.
*
* This file therefore reports the community component three ways, none of which
* pretends to a controlled effect estimate:
*
*   PART A  How empty is the control arm, condition by condition. This is the
*           evidence for the decision above, and belongs in the supplement.
*   PART B  Madinani's own facility, community and combined series, before and
*           after launch.
*   PART C  The community SHARE of all treatment — the contribution community
*           health workers make to total case management — for Madinani and,
*           where they have any, for the control districts.
*
* The comparative question is answered by outcomes 14-16, facility and
* community combined, which run through the ordinary pipeline in file 02.
*
* Prerequisites:  do proccm_00_setup.do
*                 do proccm_01_prepare_match.do
*==============================================================================*

version 19
clear
set more off

if "$k" == "" {
    di as err "Settings not loaded. Run:  do proccm_00_setup.do"
    exit 198
}
run proccm_tools.do

use "analysis_panel.dta", clear

*------------------------------------------------------------------------------
* The three conditions: facility-only, community-only, combined, and a label
*------------------------------------------------------------------------------
local n_cond = 3
local c1 "malaria_posit_ACT malaria_posit_ACT_com malaria_posit_ACT_fac_com Malaria treated with ACT"
local c2 "symp_trea_ORS_Zinc symp_trea_ORS_Zinc_com symp_trea_ORS_Zinc_fac_com Diarrhoea treated with ORS and zinc"
local c3 "pneumo_antibio_prescr pneumo_antibio_prescr_com pneumo_antibio_prescr_fac_com Pneumonia treated with antibiotics"

tempname Z
postfile `Z' int i str60 cond str32 vname                                      ///
    double(zshare_pre zshare_post mad_pre mad_post ratio) int zdist            ///
    using "results_community.dta", replace


forvalues i = 1/`n_cond' {

    local spec "`c`i''"
    gettoken vfac spec : spec
    gettoken vcom spec : spec
    gettoken vall spec : spec
    local clab = strtrim("`spec'")

    di as res _n(2) "{hline 78}"
    di as res "`clab'"
    di as res "{hline 78}"

    local ok = 1
    foreach v in `vfac' `vcom' `vall' {
        capture confirm variable `v'
        if _rc {
            di as err "  `v' not in the panel — condition skipped"
            local ok = 0
        }
    }
    if `ok' == 0 continue


    *==========================================================================*
    * PART A — how empty is the control arm?
    *==========================================================================*
    foreach v in `vcom' `vall' {
        di as txt _n "  `v'"
        pc_outcome, count(`v') denom(Population_under_5years)
        pc_zeros, count(`v') ifcond("elig_j")
        local zs_pre = r(zshare)
        local zd     = r(zdist)

        * the same thing in the post-intervention period, for contrast
        qui count if tr == 0 & post & !missing(`v')
        local nt = r(N)
        qui count if tr == 0 & post & `v' == 0
        local nz = r(N)
        local zs_post = cond(`nt' > 0, `nz'/`nt', .)
        di as txt "  zero counts in control districts, post-intervention: "     ///
            %5.1f 100*`zs_post' "% of district-months"

        * Madinani's own mean monthly rate, before and after
        qui su rate1000 if tr & pre, meanonly
        local mp = r(mean)
        qui su rate1000 if tr & post, meanonly
        local mq = r(mean)
        di as res "  Madinani: " %7.2f `mp' " per 1,000 per month before, "     ///
            %7.2f `mq' " after  (ratio " %5.2f `mq'/`mp' ")"

        post `Z' (`i') ("`clab'") ("`v'") (`zs_pre') (`zs_post')                ///
            (`mp') (`mq') (`mq'/`mp') (`zd')
    }


    *==========================================================================*
    * PART B — Madinani's facility, community and combined series
    *
    * The figure that carries the argument. If the combined series rises while
    * the facility series is flat, community health workers added treatment
    * rather than moving it; if facility falls as community rises, they
    * substituted for it. Either is a finding; the two look nothing alike.
    *==========================================================================*
    preserve
        keep if tr
        keep ym `vfac' `vcom' `vall' Population_under_5years
        foreach v in `vfac' `vcom' `vall' {
            gen double r_`v' = 1000 * `v' / Population_under_5years
        }
        sort ym

        twoway (line r_`vall' ym, lcolor(navy) lwidth(medthick))                ///
               (line r_`vfac' ym, lcolor(cranberry) lwidth(medthick))           ///
               (line r_`vcom' ym, lcolor(forest_green) lwidth(medthick)),       ///
            xline($launch, lcolor(gs8) lpattern(dash)) $xlab                    ///
            xtitle("") ytitle("Per 1,000 under-fives per month")                ///
            legend(order(1 "Facility and community" 2 "Facility only"           ///
                         3 "Community only") rows(1) size(small))               ///
            title("Madinani: `clab'", size(medsmall))                           ///
            note("Dashed line: launch of ProCCM, December 2022.", size(vsmall)) ///
            name(mad_`i', replace)
        graph export "$outdir/fig_community_madinani_`i'.png", replace width(2400)
    restore


    *==========================================================================*
    * PART C — the community share of all treatment
    *
    * Community divided by facility+community: the proportion of treated cases
    * reached by community health workers. Bounded in [0,1], zero wherever there
    * is no community programme, so it is described rather than modelled.
    *==========================================================================*
    * The identity first. A share above 100% is not a surprising finding, it is
    * an arithmetic impossibility, and it means the combined column is not the
    * sum of the two parts. Say so here rather than letting the number reach a
    * table.
    pc_faccom, fac(`vfac') com(`vcom') both(`vall')
    local nbad = r(nbad)

    capture drop shr
    gen double shr = `vcom' / `vall' if `vall' > 0 & !missing(`vall', `vcom')

    qui count if shr > 1 & !missing(shr)
    if r(N) > 0 {
        di as err _n "  `r(N)' district-months have a community share above 100%."
        if `nbad' > 0 {
            di as err "  The combined column is not the sum of its parts — see"
            di as err "  the check above. Rebuild the panel with F4."
        }
        else {
            di as err "  The parts add up, so this is a denominator problem:"
            di as err "  check that `vcom' and `vfac' count the same thing."
        }
        di as err "  The share below is NOT reportable until this is resolved."
    }

    di as txt _n "  Community share of all treated cases (%)"
    qui su shr if tr & pre, meanonly
    local sp = 100*r(mean)
    qui su shr if tr & post, meanonly
    local sq = 100*r(mean)
    di as res "    Madinani:        " %5.1f `sp' " before, " %5.1f `sq' " after"
    qui su shr if !tr & pre, meanonly
    local cp = 100*r(mean)
    qui su shr if !tr & post, meanonly
    local cq = 100*r(mean)
    di as txt "    other districts: " %5.1f `cp' " before, " %5.1f `cq' " after"

    preserve
        keep if inrange(ym, $pre_lo, $post_hi)
        collapse (mean) shr, by(tr ym)
        replace shr = 100 * shr

        twoway (line shr ym if tr == 1, lcolor(cranberry) lwidth(medthick))     ///
               (line shr ym if tr == 0, lcolor(navy) lwidth(medthick)),         ///
            xline($launch, lcolor(gs8) lpattern(dash)) $xlab                    ///
            xtitle("") ytitle("Community share of treated cases (%)")           ///
            legend(order(1 "Madinani" 2 "All other districts, mean")            ///
                   rows(1) size(small))                                          ///
            title("`clab': share reached by community health workers",          ///
                  size(medsmall))                                                ///
            name(shr_`i', replace)
        graph export "$outdir/fig_community_share_`i'.png", replace width(2400)
    restore
    capture drop shr
}
postclose `Z'


*==============================================================================*
* Table
*==============================================================================*

use "results_community.dta", clear
if _N == 0 {
    di as err _n "Nothing to report — none of the community variables were found."
    di as err `"Check that file 01 merged $data2 (look for "Community panel"'
    di as err `"merged" in the log)."'
    exit 2000
}

replace zshare_pre  = 100 * zshare_pre
replace zshare_post = 100 * zshare_post
format zshare_pre zshare_post mad_pre mad_post ratio %7.2f

di as res _n(2) "{hline 78}"
di as res "TABLE S. The community component, by condition"
di as res "{hline 78}"
di as txt "zshare_* : % of CONTROL district-months with a zero count"
di as txt "mad_*    : Madinani's mean monthly rate per 1,000 under-fives"
di as txt "zdist    : control districts with no community activity at all"
list cond vname zshare_pre zshare_post zdist mad_pre mad_post ratio,           ///
    noobs abbrev(34) sep(0)
export excel using "$outdir/tableS_community.xlsx", firstrow(variables) replace

di as res _n(2) "Done."
di as txt "  $outdir/tableS_community.xlsx"
di as txt "  $outdir/fig_community_madinani_<1-3>.png   facility / community / combined"
di as txt "  $outdir/fig_community_share_<1-3>.png      community share of treated cases"

*==============================================================================*
* HOW TO REPORT THIS
*
* Take the zshare_pre column for the community-only rows first. If it is high,
* say so in the Methods in one sentence — that community case management was
* largely absent from the comparison districts — and present the community-only
* outcomes descriptively: Madinani's own before-and-after rates, and the
* community share of all treated cases. Do not give them an IRR against a
* control group that does not have the service; a referee will read that as the
* intervention being compared with its own absence.
*
* Then report the facility+community outcomes (14-16) as the controlled
* estimates. Those are the ones that answer whether more children were treated,
* and they are comparable across districts because every district has facility
* care.
*
* The pair of figures is the substantive result. If the combined series rises
* while the facility-only series stays flat, community health workers added
* treatment on top of existing facility care. If facility-only falls as
* community rises, the programme shifted where children were treated without
* changing how many. The distinction matters more than any single rate ratio,
* and it is visible at a glance.
*==============================================================================*
