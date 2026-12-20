# SDGSIM DRCongo (Julia version)

Self-contained SDGSIM (MAMS with the SDG module) package for DRCongo, base year 2017: model code (Julia, JuMP + PATH),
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
| `docs/` | Model Summary of DRCongo, the Julia User Manual and Technical Manual (PDF) |

## Build log of the dataset

```
DRCongo SDGSIM dataset (base year 2017) - build log

GTAP 11b SAM cod: GDP at market prices 37949 US$ million (2017), 764 cells
government education split from WDI SE.XPD.PRIM/SECO/TERT.ZS: edupg 0.617, edusg 0.144, edutg 0.239
split admn: government share of output 0.788
split educ: government share of output 0.588
split heal: government share of output 0.144
tax revenue GTAP 10.7% of GDP; WDI GC.TAX.TOTL.GD.ZS 2017 6.7%
households: rural population share 0.579 (WDI 2017); urban/rural per-capita consumption 2.00 (assumption); rural share of consumption 0.407
h-rur: income 14542, consumption 10242, savings 4107 (28.2% of income)
h-urb: income 21842, consumption 14902, savings 6169 (28.2% of income)
SDGSIM SAM: 102 accounts, 1186 cells, max imbalance 0.000000
SDG u5mr: base 91.5 (2017), goal 45.8 (illustrative)
SDG matmr: base 519.0 (2017), goal 259.5 (illustrative)
SDG watar: base 36.0 (2017), goal 68.0 (illustrative)
SDG sanar: base 17.0 (2017), goal 58.5 (illustrative)

ASSUMPTIONS (shown in red in the workbooks)
- Sectors: a-petr dropped (value added below 0.05% of GDP in GTAP); its supply is imported
- Re-exports: c-petr: exports reduced by 1.2 US$ mn (re-exports netted against imports)
- Government services by function: public administration (GTAP osg) bought by government split into transport 0.10, water 0.03, agriculture 0.05, energy 0.04 and other government 0.78 (no functional budget data)
- Labour: a-real has (almost) no labour payments in GTAP: labour set to 5% of value added
- Labour by education: GTAP skilled labour split into f-labs (secondary) and f-labt (tertiary): tertiary share 0.55 in government, education, health, finance, communication and business services, 0.30 elsewhere; GTAP unskilled labour = f-labn (no or primary education)
- Transfers: remittances = WDI BX.TRF.PWKR.CD.DT 2017 (1076 US$ mn); budget grants = 30% of net ODA (WDI DT.ODA.ODAT.CD 2017) = 688; government transfers to households = 1% of GDP (379) - illustrative
- Rural / urban households: urban per-capita consumption = 2.0 x rural; food budget shares 0.60 rural, 0.45 urban (no household survey)
- Rural / urban households: factor income shares of rural households: land 0.90, unskilled labour 0.64, secondary labour 0.25, tertiary labour 0.10, capital 0.26 (capital share solved so that both groups save the same share of income); remittances 40% rural; direct taxes 20% rural
- Government investment: public investment = 34% of total investment (2878 US$ mn, 7.6% of GDP), financed by government savings 2495, foreign project loans 213 and domestic borrowing 170
- Public investment by function: shares: inftrns 0.38, infenr 0.14, infwat 0.07, infagr 0.06, healthg 0.07, edupg 0.06, edusg 0.05, edutg 0.03, ogov 0.14 (typical African public investment programmes; replace with the country's capital budget)
- Poverty: no household survey: WDI SI.POV.NAHC (national line) 2020; rural = 1.3 x national, urban residual; Gini WDI SI.POV.GINI 2020 (rural 0.9 x) - replace with survey values
- Labour by education: employment by type from GTAP wage bills with relative wages 1 / 2.5 / 5 (none-primary / secondary / tertiary) and the WDI labour force 30552 thousand; unemployment rates from WDI SL.UEM.TOTL.ZS 4.6% scaled 0.8 / 1.3 / 1.1 by type
```
