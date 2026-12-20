# SDGSIM-Africa-Julia — architecture and interface contract

Julia re-implementation of SDGSIM (MAMS with the SDG module) for 39 African countries (38 GTAP countries + Sierra Leone),
with a Genie web application replacing the Excel app (SDGSIM Studio). Solver: PATH via JuMP (`PATHSolver.Optimizer`).

## Folders

```
SDGSIM-Africa-Julia/
  Project.toml / Manifest.toml   one Julia environment for everything (julia --project=.)
  src/SDGSIM.jl                  module SDGSIM (model, data, scenarios, reports) - the ONLY interface the app uses
  src/...                        data.jl, calib.jl, model.jl, dynamics.jl, sdg.jl, scenarios.jl, reports.jl, path.jl ...
  builder/                       data pipeline in Julia (GTAP SAM -> SDGSIM SAM, WDI download, surveys, input workbooks)
  app/                           Genie / Stipple web application (app/app.jl, started with app/run.jl)
  countries/<Country>/
      datasets/                  <iso>-general-data.xlsx, <iso>-sdg-data.xlsx (SDGSIM Studio input layout: Index sheet,
                                 one sheet per symbol; same files as the GAMS version), <iso>-build-log.txt
      reference/gams-mod.gdx     GAMS calibration results (mod.gdx) for validation (not for Sierra Leone)
      scenarios.json             scenario definitions (see below); created with a single 'base' scenario if missing
      settings.json              {"final_year": 2040, "rep_first": 2022, "rep_last": 2030, "pov_years": [..]} (optional)
      results/<run_id>/          results of one run (see below)
  docs/                          user guide of the Julia version
```

Country folder names = dataset names without "2017": Algeria, Benin, ..., SierraLeone. The ISO prefix of the files is the
lower-case ISO3 code (sln for Sierra Leone).

## PATH licence

`PATHSolver.c_api_License_SetString(SDGSIM.PATH_LICENSE)` is called in `SDGSIM.__init__`; the string (free licence of the
PATH authors for the Julia interface, valid to 31 Dec 2035) is
`1259252040&Courtesy&&&USR&GEN2035&5_1_2026&1000&PATH&GEN&31_12_2035&0_0_0&6000&0_0`.

## Public API of module SDGSIM (used by the app; keep these signatures)

```julia
SDGSIM.ROOT                                   # path of SDGSIM-Africa-Julia
SDGSIM.countries()::Vector{String}            # folder names under countries/
SDGSIM.country_info(c)::Dict                  # "name","iso","dataset","base_year","years"=>Vector{Int} (t2 of the data),
                                              # "survey"=>String|nothing, "gdp_usd_mn", "population", "n_accounts"
SDGSIM.load_data(c)::SDGData                  # reads the two input workbooks (all symbols of the Index sheets)
SDGSIM.sam(c)::DataFrame                      # columns row, col, value (US$ million)
SDGSIM.settings(c)::Dict / SDGSIM.save_settings(c, d)
SDGSIM.scenarios(c)::Vector{Dict}             # parsed scenarios.json
SDGSIM.save_scenarios(c, v::Vector{Dict})
SDGSIM.shock_catalog()::Vector{Dict}          # shockable parameters: "id","label","domain"(e.g. "a","c","gov","tax","h","f",""),
                                              # "unit","modes"(subset of ["abs","pct","add","growth"]),"description"
SDGSIM.domain_items(c, domain)::Vector{String}# elements of a domain for the country (activities, commodities, ...)
SDGSIM.calibrate(c; progress=(msg,frac)->nothing)::Dict      # base run / calibration; writes countries/<c>/results/calib/
SDGSIM.run(c, scenario_names::Vector{String}; final_year=nothing, progress=(msg,frac)->nothing)::String  # returns run_id
SDGSIM.runs(c)::Vector{Dict}                  # run.json of every run, newest first
SDGSIM.results(c, run_id, table::Symbol)::DataFrame   # table in (:macro, :meso, :gov, :sdg, :education, :poverty, :labour, :solve)
SDGSIM.indicators(table)::DataFrame           # catalogue: indicator id, label, unit, group
SDGSIM.microsim_info(c)::Dict                 # "available","tier"(persons/households/synthetic),"survey","survey_year","households","persons","welfare_unit","notes"
SDGSIM.microsim(c, run_id; iterations, seed, occupational_choice, wage_recalibration, price_effects, macro_consistency, years, progress)::Dict
                                              # writes results/<run_id>/microsim/ (needs results/<run_id>/microlink.csv)
SDGSIM.microsim_results(c, run_id, table)     # table in (:summary,:deciles,:gic,:labour,:income,:shocks) -> DataFrame, :info -> Dict
SDGSIM.has_microsim(c, run_id), SDGSIM.can_microsim(c, run_id)
SDGSIM.run_dasp(c, run_id; options = Dict(), progress)   # distributive analysis (DASP); runs by itself after microsim (dasp = false: not)
                                              # options: line_factor, year, relative_line, partition, transfer_pct, cutoff_k, modules
SDGSIM.dasp_results(c, run_id, table)         # table in (:index,:tables,:curves,:notes) -> DataFrame, :info -> Dict
SDGSIM.has_dasp(c, run_id), SDGSIM.can_dasp(c, run_id)
```

`progress` is called with a message and a fraction in [0,1]; the app shows it in the run monitor. Runs are synchronous;
the app calls them from a task (`@async` / `Threads.@spawn`).

## scenarios.json

```json
[ {"name": "base", "description": "business as usual", "active": true, "shocks": []},
  {"name": "health+", "description": "...", "active": true,
   "shocks": [ {"param": "govspnd_gdp", "items": ["c-healthg"], "from": 2020, "to": 2040, "mode": "pct", "value": 50} ] } ]
```
Modes: `abs` = set the value, `pct` = % change from the base path, `add` = add to the base value (e.g. percentage points
of TFP growth), `growth` = annual growth rate (%) applied from `from`. `base` always exists and has no shocks.
Optional `"profile": {"<year>": value, ...}` gives a different size per year (shock matrix): the shock then applies only in
the listed years (with that year's value); for `growth` the yearly rates are compounded from the year before the first one.

## Results of a run: countries/<c>/results/<run_id>/

`run_id` = "yyyymmdd-HHMMSS". Files:
- `run.json`  {"run_id","country","scenarios":[...],"years":[first,last],"started","finished","status":"OK"|"FAILED",
              "message","solves":{"total":n,"optimal":n}}
- `macro.csv` long format: scenario, year, indicator, value      (e.g. gdp_real, gdp_growth, cons_real, inv_real, gov_cons,
              exports, imports, exr_real, cpi, tfp_avg, unemployment, gov_rev_gdp, gov_debt_gdp, foreign_debt_gdp, ...)
- `meso.csv`  scenario, year, group, item, indicator, value      (group: activity/commodity/factor/household/institution;
              indicators: output, va, employment, price, exports, imports, wage, income, consumption, ...)
- `gov.csv`, `sdg.csv` (u5mr, matmr, watar, sanar, poverty p0), `education.csv`, `poverty.csv` (household, p0, gini,
  by year), `labour.csv`, `solve.csv` (scenario, year, status, iterations, residual, seconds)
All values in base-year US$ million (real) or index / % as stated in SDGSIM.indicators().

## Validation target

For each country with reference/gams-mod.gdx: the Julia base path reproduces the base-year SAM exactly and the GAMS
reference path (ref0) for real GDP, household consumption, government consumption, exports, imports and the SDG
indicators within 0.5% (report the deviations in test/validation_<country>.csv).
