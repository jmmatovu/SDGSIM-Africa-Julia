# SDGSIM SouthAfrica (Julia version)

Self-contained SDGSIM (MAMS with the SDG module) package for SouthAfrica, base year 2017: model code (Julia, JuMP + PATH),
data and the SDGSIM Studio web application (Genie).

## Start

* Double-click `start_app.bat` (or `julia --project=. app/run.jl`) and open the address it prints (http://127.0.0.1:8050).
* Without the app: `run_base.bat` calibrates the model and runs the base scenario.
* Every simulation run is followed by the microsimulation (page Microsimulation; results in `results/<run_id>/microsim/`).

Requirements: Julia 1.12. The first start installs the packages listed in Project.toml / Manifest.toml (internet needed once).

## Folders

| folder / file | content |
|---|---|
| `src/` | the SDGSIM model (module SDGSIM) |
| `app/` | the Genie application |
| `datasets/` | input workbooks (general data with the SAM, SDG data); values in red are assumptions |
| `scenarios.json`, `settings.json` | scenarios and simulation years (edited in the app) |
| `results/` | one folder per run (CSV tables, run.json) |
| `reference/` | GAMS results used to validate the Julia model |
| `microsim/` | micro database of the microsimulation (survey households / persons; absent = synthetic) |
| `docs/` | Model Summary of SouthAfrica, the Julia User Manual and Technical Manual (PDF) |

## Build log of the dataset

```
SouthAfrica SDGSIM dataset (base year 2017) - build log

GTAP 11b SAM zaf: GDP at market prices 381466 US$ million (2017), 945 cells
government education split from WDI SE.XPD.PRIM/SECO/TERT.ZS: edupg 0.470, edusg 0.356, edutg 0.174
split admn: government share of output 0.603
split educ: government share of output 0.420
split heal: government share of output 0.008
tax revenue GTAP 25.2% of GDP; WDI GC.TAX.TOTL.GD.ZS 2017 24.8%
households: rural population share 0.367 (WDI 2017); urban/rural per-capita consumption 2.00 (assumption); rural share of consumption 0.225
h-rur: income 74887, consumption 50706, savings 14145 (18.9% of income)
h-urb: income 265429, consumption 175149, savings 50136 (18.9% of income)
SDGSIM SAM: 102 accounts, 1325 cells, max imbalance 0.000000
SDG u5mr: base 35.7 (2017), goal 17.9 (illustrative)
SDG matmr: base 134.0 (2017), goal 67.0 (illustrative)
SDG watar: base 91.8 (2017), goal 95.9 (illustrative)
SDG sanar: base 73.0 (2017), goal 86.5 (illustrative)

ASSUMPTIONS (shown in red in the workbooks)
- Government services by function: public administration (GTAP osg) bought by government split into transport 0.10, water 0.03, agriculture 0.05, energy 0.04 and other government 0.78 (no functional budget data)
- Government services: government health services raised from 0.1% to 2.3% of GDP (half of WDI SH.XPD.GHED.GD.ZS 2017 4.6%), moved from other government services (GTAP books part of public health spending under public administration)
- Labour by education: GTAP skilled labour split into f-labs (secondary) and f-labt (tertiary): tertiary share 0.55 in government, education, health, finance, communication and business services, 0.30 elsewhere; GTAP unskilled labour = f-labn (no or primary education)
- Transfers: remittances = WDI BX.TRF.PWKR.CD.DT 2017 (874 US$ mn); budget grants = 30% of net ODA (WDI DT.ODA.ODAT.CD 2017) = 304; government transfers to households = 1% of GDP (3815) - illustrative
- Rural / urban households: urban per-capita consumption = 2.0 x rural; food budget shares 0.60 rural, 0.45 urban (no household survey)
- Rural / urban households: factor income shares of rural households: land 0.90, unskilled labour 0.40, secondary labour 0.25, tertiary labour 0.10, capital 0.08 (capital share solved so that both groups save the same share of income); remittances 40% rural; direct taxes 20% rural
- Government investment: public investment = 45% of total investment (26220 US$ mn, 6.9% of GDP), financed by government savings 23576, foreign project loans 1469 and domestic borrowing 1175
- Public investment by function: shares: inftrns 0.38, infenr 0.14, infwat 0.07, infagr 0.06, healthg 0.07, edupg 0.06, edusg 0.05, edutg 0.03, ogov 0.14 (typical African public investment programmes; replace with the country's capital budget)
- Poverty: no household survey: WDI SI.POV.NAHC (national line) 2014; rural = 1.3 x national, urban residual; Gini WDI SI.POV.GINI 2014 (rural 0.9 x) - replace with survey values
- GDP growth: 2020: WDI growth -6.2% bounded to -3.0% (the TFP calibration cannot follow large one-year shocks)
- Labour by education: employment by type from GTAP wage bills with relative wages 1 / 2.5 / 5 (none-primary / secondary / tertiary) and the WDI labour force 22888 thousand; unemployment rates from WDI SL.UEM.TOTL.ZS 27.0% scaled 0.8 / 1.3 / 1.1 by type
```
