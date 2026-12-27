*==============================================================================*
* ProCCM Côte d'Ivoire — shared helper programs
*
* Sourced by files 01, 02 and 03 so that the denominator handling and the model
* fitting are defined once and cannot drift apart between analyses.
*==============================================================================*

* Re-asserted here as well as in file 00, so that a file run on its own cannot
* inherit a session in which abbreviation is on. See the comment in file 00: an
* abbreviated name in a drop list cost us an entire outcome once already.
set varabbrev off

*------------------------------------------------------------------------------
* pc_miclear — strip leftover mi metadata
*
* mi marks a dataset through _dta characteristics, and those survive collapse
* and save. A panel that still carries them is treated as mi data by every
* later command: menbreg refuses with an fvset message, reshape refuses
* outright, and the failures look like modelling problems rather than what they
* are. Called after reading, and before saving, any panel descended from an
* imputation.
*------------------------------------------------------------------------------
capture program drop pc_miclear
program define pc_miclear
    capture mi unset, asis
    foreach c in _mi_marker _mi_style _mi_M _mi_Mmax _mi_N _mi_ivars          ///
                 _mi_rvars _mi_pvars _mi_update {
        capture char _dta[`c']
    }
    foreach w in _mi_id _mi_miss _mi_offset {
        capture drop `w'
    }
end


*------------------------------------------------------------------------------
* pc_outcome — build the working variables for one outcome
*
*   den       the denominator actually used (annual flows divided by 12)
*   lnp       ln(den), the model offset
*   rate1000  monthly rate per 1,000 of the denominator, for description/plots
*   lrate     ln(rate1000), the scale the matching works on
*   lcnt      ln(count) - ln(den), the dependent variable for the linear fallback
*   elig_j    district has at least $min_pre pre-intervention months with a
*             non-missing COUNT — zeros included, because a count model handles
*             them and a district that genuinely treated nobody is information
*   matchok   district has at least $min_pre pre-intervention months with a
*             POSITIVE rate, which is what the log-scale matching needs
*
* The two differ only for outcomes with many zeros — the community-only ones.
* Keeping them separate means a sparse outcome can still be modelled without
* silently dropping most of the control arm.
*------------------------------------------------------------------------------
capture program drop pc_outcome
program define pc_outcome
    syntax , Count(varname) Denom(varname)

    foreach v in den lnp rate1000 lrate lcnt n_pre_j n_pre_jm n_pos_j n_pos_jm ///
                 elig_j matchok {
        capture drop `v'
    }

    gen double den = `denom'

    * Annual expected counts are put on a monthly footing. A constant rescaling
    * of the offset moves only the intercept, so every rate ratio is unchanged.
    local isflow = 0
    foreach f of global flowdenom {
        if "`denom'" == "`f'" local isflow = 1
    }
    if `isflow' {
        replace den = den / 12
    }
    replace den = . if den <= 0

    gen double lnp      = ln(den)
    gen double rate1000 = 1000 * `count' / den
    gen double lrate    = ln(rate1000) if rate1000 > 0
    gen double lcnt     = ln(`count') - lnp if `count' > 0

    * months with a non-missing count (zeros included) -> model eligibility
    egen int n_pre_j  = count(cond(pre, `count', .)), by(did)
    egen int n_pre_jm = max(n_pre_j), by(did)
    gen byte elig_j   = n_pre_jm >= $min_pre

    * months with a positive rate -> matching eligibility (needs the log scale)
    egen int n_pos_j  = count(cond(pre, lrate, .)), by(did)
    egen int n_pos_jm = max(n_pos_j), by(did)
    gen byte matchok  = n_pos_jm >= $min_pre
end


*------------------------------------------------------------------------------
* pc_zeros — how sparse is this outcome in the CONTROL arm?
*
* A controlled design needs the control arm to have the thing being measured.
* For community case management it may not: if control districts record no
* community treatment at all, there is no counterfactual to estimate and the
* "effect" is just the presence of the programme.
*
* Returns r(zshare), the proportion of pre-intervention control district-months
* with a zero count, and r(zdist), the number of control districts that are
* zero in every pre-intervention month.
*------------------------------------------------------------------------------
capture program drop pc_zeros
program define pc_zeros, rclass
    syntax , Count(varname) [IFcond(string)]

    local cond "tr == 0 & pre"
    if "`ifcond'" != "" local cond "`cond' & `ifcond'"

    qui count if `cond' & !missing(`count')
    local ntot = r(N)
    qui count if `cond' & `count' == 0
    local nzero = r(N)

    foreach w in _zmax _ztag {
        capture drop `w'
    }
    egen double _zmax = max(cond(pre, `count', .)), by(did)
    egen byte   _ztag = tag(did)
    qui count if _ztag & tr == 0 & _zmax == 0
    local zdist = r(N)
    drop _zmax _ztag

    return scalar zshare = cond(`ntot' > 0, `nzero'/`ntot', .)
    return scalar zdist  = `zdist'

    if `ntot' > 0 {
        di as txt "  zero counts in control districts, pre-intervention: "      ///
            %5.1f 100*`nzero'/`ntot' "% of district-months; "                    ///
            `zdist' " control districts are zero throughout"
        if `nzero'/`ntot' > $zero_warn {
            di as err "  WARNING: the control arm is largely empty for this"
            di as err "  outcome. A controlled estimate here compares a district"
            di as err "  that has the programme with districts that do not have"
            di as err "  the service at all. Report it descriptively instead —"
            di as err "  see file 06 — or use the facility+community outcome."
        }
    }
end


*------------------------------------------------------------------------------
* pc_fit — multilevel negative binomial with a linear fallback
*
*   pc_fit <count> <lograte> "<rhs>" "<if ...>" <coef1> [<coef2>] [quiet]
*
* Returns r(method) ("menbreg", "mixed" or "none"), r(b1) r(se1) [r(b2) r(se2)],
* r(ndist), r(nobs). Grab them immediately: any other r-class command clears
* them.
*
* The fallback matters here. With thirteen outcomes, several of which are near
* proportions, some negative binomial fits will not converge; a silent missing
* row would be worse than a linear model on the log rate, for which exp(beta)
* estimates the same quantity. Which one was used is recorded in every table.
*------------------------------------------------------------------------------
capture program drop pc_fit
program define pc_fit, rclass
    args cvar lvar rhs ifc c1 c2 qt

    local m "none"
    if "`qt'" == "" {
        capture noisily menbreg `cvar' `rhs' `ifc', offset(lnp) || did:
    }
    else {
        capture menbreg `cvar' `rhs' `ifc', offset(lnp) || did:
    }
    if _rc == 0 & e(converged) == 1 {
        local m "menbreg"
    }
    else {
        di as txt "    negative binomial did not converge — linear mixed model" ///
            " on the log rate instead"
        if "`qt'" == "" {
            capture noisily mixed `lvar' `rhs' `ifc' || did:
        }
        else {
            capture mixed `lvar' `rhs' `ifc' || did:
        }
        if _rc == 0 & e(converged) == 1 {
            local m "mixed"
        }
    }

    return local method "`m'"
    if "`m'" != "none" {
        capture estimates drop pc_last
        capture estimates store pc_last

        * e(N_g) is a MATRIX in every me* command — one column per random-effects
        * level — not a scalar. "return scalar ndist = e(N_g)" therefore fails
        * silently under capture, and every ndist column came back missing in the
        * first full run. Take the first level's group count explicitly.
        tempname ng
        scalar `ng' = .
        capture scalar `ng' = el(e(N_g), 1, 1)
        if missing(`ng') capture scalar `ng' = e(N_g)
        capture return scalar ndist = `ng'
        capture return scalar nobs  = e(N)
        capture return scalar b1    = _b[`c1']
        capture return scalar se1   = _se[`c1']
        if "`c2'" != "" {
            capture return scalar b2  = _b[`c2']
            capture return scalar se2 = _se[`c2']
        }
    }
end


*------------------------------------------------------------------------------
* pc_faccom — is <x>_fac_com really <x> + <x>_com?
*
* The combined outcome is defined as the sum of its two parts, so the identity
* must hold to the last unit. It can fail silently in two ways: a stale
* <x>_fac_com column left behind by an earlier merge, or a community variable
* that counts something other than the facility variable it is added to. Either
* way the community SHARE then exceeds 100%, which is how the problem was found
* the first time — by reading a table, not by an error message.
*
* Returns r(nbad), the number of district-months where the identity fails, and
* r(maxdev), the largest absolute deviation. Rounding to whole counts in the
* averaged panel can leave a deviation of 1, so the tolerance is not zero.
*------------------------------------------------------------------------------
capture program drop pc_faccom
program define pc_faccom, rclass
    syntax , Fac(varname) Com(varname) Both(varname) [TOLerance(real 1)]

    capture drop _fc_chk
    gen double _fc_chk = `both' - `fac' - `com'
    qui count if abs(_fc_chk) > `tolerance' & !missing(_fc_chk)
    local nbad = r(N)
    qui su _fc_chk if !missing(_fc_chk)
    local maxdev = max(abs(r(min)), abs(r(max)))
    qui count if !missing(_fc_chk)
    local ntot = r(N)
    drop _fc_chk

    return scalar nbad   = `nbad'
    return scalar maxdev = `maxdev'
    return scalar ntot   = `ntot'

    if `nbad' == 0 {
        di as txt "    " %-30s "`both'" " = `fac' + `com'  [ok, `ntot' months]"
    }
    else {
        di as err "    " %-30s "`both'" " DOES NOT equal `fac' + `com'"
        di as err "      `nbad' of `ntot' district-months differ; largest "      ///
            "deviation " %12.0f `maxdev'
        di as err "      Almost always a stale `both' column from an earlier"
        di as err "      merge, or `com' counting a different case definition."
        di as err "      The community share will exceed 100% until this is"
        di as err "      resolved, and outcomes built on `both' are not usable."
    }
end


*------------------------------------------------------------------------------
* pc_spec — the right-hand side of the CITS, in one place
*
* postd and tsince enter as MAIN effects as well as interactions. Without them
* any national change at January 2023 would be pushed into the intervention
* estimate instead of into the control arm, where it belongs.
*
* CITS_NOX is the same model with the arm-specific PRE-intervention trend
* removed, so both arms share one pre-intervention slope. It exists because the
* parallel-trends test fails for several outcomes: where Madinani's own
* pre-intervention decline is steeper than its controls', the full model
* projects that decline through the post-intervention period and the
* counterfactual keeps falling, which widens the estimated effect. Under
* CITS_NOX the counterfactual follows the control arm's slope instead, so the
* estimate cannot inherit a pre-intervention divergence. Neither specification
* is right in the abstract: the pair brackets the effect, and the distance
* between them is the cost of the assumption.
*------------------------------------------------------------------------------
global CITS_RHS "i.month i.tr t postd tsince tr_t tr_post tr_tsince"
global CITS_NOX "i.month i.tr t postd tsince tr_post tr_tsince"
global PRET_RHS "i.month tc tr tr_tc"
