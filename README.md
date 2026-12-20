# SDGSIM-Africa-Julia

Julia version of SDGSIM (MAMS with the SDG module) for 39 African countries: the 38 African regions of GTAP 11b plus
Sierra Leone. The model is solved as a mixed complementarity problem with **JuMP + PATH** (PATHSolver.jl).
**SDGSIM Studio** is a Genie web application that replaces the Excel/VBA app.

## Use one country

Every folder under `countries/` is self-contained: model code, data and app.

```
countries\Kenya\
    start_app.bat        double-click: starts SDGSIM Studio for Kenya in the browser (http://127.0.0.1:8050)
    run_base.bat         calibration + base run without the app
    src\  app\           model (module SDGSIM) and Genie app
    datasets\            input workbooks (SAM and data; red = assumptions) and build log
    scenarios.json       scenarios (base, health+50, agtfp+1 - the last two inactive)
    settings.json        simulation and report years (written by the app)
    results\calib\       calibration (reference path) - already computed
    results\<run_id>\    simulation runs (CSV tables + run.json)
    reference\           GAMS results used to validate the Julia model
    Project.toml, Manifest.toml
```

Requirement: Julia 1.12. The first start installs the packages once (internet needed) and compiles (1-2 minutes); a
calibration then takes about 20 s and a scenario run to 2040 about 10 s per scenario (longer from the app on the first run).

## Shock matrix (by-year shocks)

The Shock Designer has an editable **shock matrix** (items x years), as in the Excel app: choose a scenario, a parameter
and a mode, type or fill the size of the shock per item and year (empty cell = base path), and press SAVE MATRIX.
Saving replaces the scenario's shocks of that parameter and mode. Constant rows become ordinary shocks
(`value`, `from`, `to`); rows whose size changes over time get a `profile`:

    {"param": "pwm", "items": ["c-cere"], "mode": "pct", "from": 2022, "to": 2026, "value": 10,
     "profile": {"2022": 10, "2023": 25, "2025": 10, "2026": 10}}

The model uses the profile value in each listed year and the base path in the other years; for mode `growth` the
yearly rates are compounded from the year before the first profile year. Shocks without a profile work as before.

## Microsimulation

Every simulation run is followed by a top-down microsimulation with behaviour (Julia port of the Excel version's TDB engine,
`src/microsim.jl`; app page **Microsimulation**). The CGE results (population, wages and employment by labour type, value added
per worker in agriculture and informal activities, non-labour income, commodity prices, real per-capita consumption) are written
to `results/<run_id>/microlink.csv` and applied to household survey microdata as ratios to the survey year. Outputs:
`results/<run_id>/microsim/` (poverty FGT0-2, Gini, Theil by national / rural / urban / region, deciles, growth-incidence curves,
labour market, income sources, CGE shocks, Excel report).

| tier | countries | micro database (`countries/<C>/microsim/`) |
|---|---|---|
| persons | Benin, Burkina Faso, Cote d'Ivoire, Mali, Niger, Senegal, Togo (EHCVM 2018/19); Uganda (UNPS 2019/20); Sierra Leone (SLIHS 2018) | occupational choice (multinomial logit + job queuing), wages, farm / self-employment / other income, prices |
| households | Malawi (IHS4), Tanzania (NPS4), Nigeria (NLSS 2018/19), Ethiopia (ESS4) | survey consumption and budget shares; CGE per-capita income of rural / urban households |
| synthetic | all other countries (no survey microdata on disk) | lognormal households of the poverty module (close to the poverty module) |

Micro databases: `julia --project=. builder/microbase.jl <extracted-survey-root>` (see the header of the file).
Runs made before the microsimulation was added have no microlink.csv: run the simulations again.

## Distributive analysis (DASP)

After every microsimulation the simulated households are analysed with the methods of DASP (Distributive Analysis Stata Package, Araar and Duclos; R port `daspr` 0.1.0, GPL-3): 47 analyses in 12 modules - inequality, poverty, curves, decomposition, dominance, polarization, pro-poor growth, targeting, poverty elasticities, progressivity and incidence, tools, multidimensional - each with chart, table, standard errors where the method provides them, and an Excel report. App page **Distribution (DASP)**; code `src/dasp.jl`, `src/dasp_report.jl`; functions `run_dasp`, `dasp_results`. Files `dasp_*.csv` and `SDGSIM-DASP-<run>.xlsx` in `results/<run_id>/microsim/`. Analyses that need regions, income sources or a second scenario are listed only where these exist. Standard errors cover sampling only, without survey clusters and model uncertainty. See [docs/SDGSIM-DASP-Guide.pdf](docs/SDGSIM-DASP-Guide.pdf).

## Validation against GAMS

`test/validation_summary.csv`: for all 38 GTAP countries the Julia reference path reproduces the GAMS reference path (ref0)
in every year to 2040 (2035 for Guinea, Central African Rep., Congo, Malawi): real GDP, household and government
consumption, investment, exports, imports and the SDG indicators. Largest deviations: Kenya 0.05% (its SAM is balanced by
cross-entropy; the Julia solution of that problem differs slightly from GAMS), Madagascar 0.001%, all others < 0.0005%.
All solves optimal; base-year equations hold at the calibrated values (max residual 2e-7).
Sierra Leone has no GAMS reference for the current dataset (calibrates and runs).
Not validated: the lognormal poverty module (GAMS reports not in the reference files).

## Master copy and rebuilding

The master code is in `src/` (model), `app/` (Genie app) and `builder/` (data pipeline). After a change:

```
julia --project=. test/validate.jl Kenya            # model against GAMS (needs C:\GAMS\43\gdxdump.exe)
julia --project=. builder/pipeline.jl all           # input workbooks from GTAP / WDI / surveys (Julia port of the Python builder)
julia --project=. builder/finalize.jl all           # starter scenarios + calibration of every country
julia --project=. builder/package_countries.jl all  # copy src/, app/ and the project files into every country folder
```

`app/run.jl` without a country folder serves all countries with a country selector; `SDGSIM_MOCK=1` uses a mock model
(app development only). Interface between app and model: `API.md`.

## What differs from the GAMS/Excel version

* Not ported (absent from these datasets; the model stops with an UnsupportedFeature error if a dataset needs them):
  VAT on factors/commodities, commodity subsidies, NGOs, interest accounts, export demand elasticities, GHG, home
  consumption, SAM aggregation, irrigation, poverty approach 1 (survey records), the SDG-targeting closures.
* App features of the Excel version not replicated: GAMS file tools (LST/log, model files, user GAMS code, compile),
  change log and versions, cell editor, scenario workbook import/export, editing the input workbooks.
* Starting points: every year of a scenario starts from the base-path solution (as GAMS var-init-0); the year models can
  have more than one solution, so watch scenarios with very large shocks.
