*==============================================================================*
* ProCCM Côte d'Ivoire — 04. ONE WORKBOOK WITH EVERY RESULTS TABLE
*
* Collects the results datasets written by files 01-03 into a single .xlsx,
* one sheet per table, ready to paste into the manuscript and the supplement.
*==============================================================================*

version 19
clear
set more off

if "$k" == "" {
    di as err "Settings not loaded. Run:  do proccm_00_setup.do"
    exit 198
}

local xls "$outdir/ProCCM_all_results.xlsx"
local first = 1

* file, sheet name, and the columns to keep (empty = all)
local files   "results_descriptive_wide results_primary results_primary_mi results_rank results_ksens results_spec_wide results_supp results_community results_panelcomp matched_controls"
local sheets  `" "Table1_descriptive" "Table2_primary" "Table2_pooled" "Table3_rank" "TableS_k" "TableS_specification" "TableS_matching" "TableS_community" "TableS_completeness" "TableS_controls" "'

local i = 0
foreach f of local files {
    local ++i
    local sh : word `i' of `sheets'

    capture confirm file "`f'.dta"
    if _rc {
        di as txt "  `f'.dta not found — sheet `sh' skipped"
        continue
    }

    use "`f'.dta", clear
    if _N == 0 {
        di as txt "  `f'.dta has no rows — sheet `sh' skipped"
        di as txt "    (results_ksens is empty when do_ksens = 0 in file 00;"
        di as txt "     any other empty table means every model in it failed)"
        continue
    }
    if `first' {
        export excel using "`xls'", sheet("`sh'") firstrow(variables) replace
        local first = 0
    }
    else {
        export excel using "`xls'", sheet("`sh'") firstrow(variables) sheetreplace
    }
    di as txt "  wrote sheet `sh' (" _N " rows)"
}

di as res _n "Workbook written: `xls'"
di as txt _n "Figures in $outdir:"
di as txt "  fig1_matched_trends.png          Madinani vs the matched control IQR"
di as txt "  fig_cf_o<j>_<outcome>.png        factual and counterfactual, both arms"
di as txt "  fig_rank_o<j>_<outcome>.png      post:pre ratio distribution, all districts"
di as txt "  fig5_forest_primary.png          every outcome, level change"
di as txt "  fig6_rank_by_outcome.png         every outcome, Madinani's rank"
di as txt "  figS_k_sensitivity.png           primary estimate against k"
di as txt "  figS_specification.png           with and without pre-trend extrapolation"
di as txt "  figS_pretrend_by_outcome.png     parallel trends, outcome by outcome"
di as txt "  figS_matching_sensitivity.png    fixed vs re-matched estimates"
di as txt "  figS_matchset_stability.png      how often each district is selected"
di as txt _n "After both passes, file 09 adds in output_compare:"
di as txt "  figS_completeness_panels.png     full panel vs nearly-complete panel"
