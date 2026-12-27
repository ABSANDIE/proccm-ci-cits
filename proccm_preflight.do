*==============================================================================*
* ProCCM Côte d'Ivoire — PREFLIGHT
*
* Run by both masters before anything else. It answers one question — am I in
* the right folder, with the right version of the code and the data it needs —
* and stops with a plain explanation if the answer is no.
*
* This exists because of a real failure. There are several folders on the
* Desktop holding near-identical copies of the pipeline. Stata's working
* directory was one of the old ones, so "do proccm_00_setup.do" loaded a copy
* from 2024 that declares 13 outcomes and carries its own "cd" back to that same
* folder; the next line asked for proccm_F0_setup.do, which is not there, and
* the whole run stopped nine seconds in with a single r(601). The log looked
* almost identical to a successful one for its first two hundred lines.
*
* Expects a global $pf_need listing the do-files this master will call (without
* the .do), and optionally $pf_data listing data files that must exist.
*
* Sets $pf_ok to 1 or 0. The master should exit if it is 0.
*==============================================================================*

version 19
set more off

global pf_ok = 1
global pf_version_want "2026-09-21"

di as res _n(2) "{hline 78}"
di as res "PREFLIGHT"
di as res "{hline 78}"
di as txt `"Working directory: `c(pwd)'"'


*------------------------------------------------------------------------------
* 1. Is proccm_00_setup.do here at all?
*------------------------------------------------------------------------------
capture confirm file "proccm_00_setup.do"
if _rc {
    di as err _n "proccm_00_setup.do is not in this folder."
    di as err `"  `c(pwd)'"'
    di as err ""
    di as err "cd to the folder holding the do-files and the data, then run the"
    di as err "master again. In Stata:"
    di as err `"    cd "/path/to/the/folder""'
    global pf_ok = 0
    exit
}


*------------------------------------------------------------------------------
* 2. Load the settings, then check they came from the CURRENT version
*
* File 00 may contain its own cd. That is allowed — but if it moves us, every
* later lookup happens somewhere else, so the checks below are made after it has
* run and from wherever it has left us.
*------------------------------------------------------------------------------
local before `"`c(pwd)'"'

do proccm_00_setup.do

local after `"`c(pwd)'"'
if `"`before'"' != `"`after'"' {
    di as txt _n "Note: proccm_00_setup.do changed the working directory."
    di as txt `"  from `before'"'
    di as txt `"  to   `after'"'
    di as txt "  Everything below is checked in the new folder."
}

if "$pipeline_version" == "" {
    di as err _n "{hline 78}"
    di as err "The proccm_00_setup.do that just ran is an OLD copy: it does not"
    di as err "set pipeline_version. It came from"
    di as err `"  `after'"'
    di as err ""
    di as err "An old file 00 declares 13 outcomes, leaves variable abbreviation"
    di as err "on, and does not define cum_h. Nothing downstream will be right."
    di as err "Find the folder with the current files and cd to it first."
    di as err "{hline 78}"
    global pf_ok = 0
    exit
}
if "$pipeline_version" != "$pf_version_want" {
    di as err _n "{hline 78}"
    di as err "Version mismatch."
    di as err "  proccm_00_setup.do says : $pipeline_version"
    di as err "  this master expects     : $pf_version_want"
    di as err ""
    di as err "Two different vintages of the pipeline are mixed in"
    di as err `"  `after'"'
    di as err "Replace the whole set rather than picking files out of it."
    di as err "{hline 78}"
    global pf_ok = 0
    exit
}
di as txt "Pipeline version $pipeline_version — ok"


*------------------------------------------------------------------------------
* 3. Every do-file this master will call
*------------------------------------------------------------------------------
local gone ""
foreach f of global pf_need {
    capture confirm file "`f'.do"
    if _rc local gone "`gone' `f'.do"
}
if "`gone'" != "" {
    di as err _n "{hline 78}"
    di as err "These files are missing from"
    di as err `"  `after'"'
    foreach f of local gone {
        di as err "    `f'"
    }
    di as err ""
    di as err "The run would stop partway through. Put the whole set in one"
    di as err "folder and start again."
    di as err "{hline 78}"
    global pf_ok = 0
    exit
}
di as txt "All do-files present — ok"


*------------------------------------------------------------------------------
* 4. Data
*------------------------------------------------------------------------------
if "$pf_data" != "" {
    local gone ""
    foreach f of global pf_data {
        capture confirm file "`f'"
        if _rc local gone "`gone' `f'"
    }
    if "`gone'" != "" {
        di as err _n "{hline 78}"
        di as err "These data files are missing from"
        di as err `"  `after'"'
        foreach f of local gone {
            di as err "    `f'"
        }
        di as err "{hline 78}"
        global pf_ok = 0
        exit
    }
    di as txt "All data files present — ok"
}

di as res _n "Preflight passed."
