# SDGSIM Guinea (Julia version)

Self-contained SDGSIM (MAMS with the SDG module) package for Guinea, base year 2017: model code (Julia, JuMP + PATH),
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
| `docs/` | Model Summary of Guinea, the Julia User Manual and Technical Manual (PDF) |

## Build log of the dataset

```
Guinea SDGSIM dataset (base year 2017) - build log

GTAP 11b SAM gin: GDP at market prices 10129 US$ million (2017), 804 cells
government education split from WDI SE.XPD.PRIM/SECO/TERT.ZS: edupg 0.406, edusg 0.227, edutg 0.367
split admn: government share of output 0.999
split educ: government share of output 0.992
split heal: government share of output 0.999
households: rural population share 0.644 (WDI 2017); urban/rural per-capita consumption 2.00 (assumption); rural share of consumption 0.475
h-rur: income 4046, consumption 2707, savings 1323 (32.7% of income)
h-urb: income 4539, consumption 2991, savings 1484 (32.7% of income)
SDGSIM SAM: 99 accounts, 1236 cells, max imbalance 0.000000
SDG u5mr: base 109.5 (2017), goal 54.8 (illustrative)
SDG matmr: base 582.0 (2017), goal 291.0 (illustrative)
SDG watar: base 65.6 (2017), goal 82.8 (illustrative)
SDG sanar: base 25.3 (2017), goal 62.6 (illustrative)

ASSUMPTIONS (shown in red in the workbooks)
- Robust build: second attempt: sectors below 0.3% of GDP dropped and long-run growth capped at 5% (the first build did not solve over the whole period)
- Simulation period: the model is solved 2017-2035 (it did not solve up to 2040 with this dataset); use Simulation years to try a later final year after improving the data
- Sectors: a-chem dropped (value added below 0.30% of GDP in GTAP); its supply is imported
- Sectors: a-ogas dropped (value added below 0.30% of GDP in GTAP); its supply is imported
- Sectors: a-omnf dropped (value added below 0.30% of GDP in GTAP); its supply is imported
- Sectors: a-petr dropped (value added below 0.30% of GDP in GTAP); its supply is imported
- Re-exports: c-chem: exports reduced by 68.3 US$ mn (re-exports netted against imports)
- Re-exports: c-ogas: exports reduced by 1.2 US$ mn (re-exports netted against imports)
- Re-exports: c-omnf: exports reduced by 19.8 US$ mn (re-exports netted against imports)
- Government services by function: public administration (GTAP osg) bought by government split into transport 0.10, water 0.03, agriculture 0.05, energy 0.04 and other government 0.78 (no functional budget data)
- Labour: a-fish has (almost) no labour payments in GTAP: labour set to 5% of value added
- Labour: a-real has (almost) no labour payments in GTAP: labour set to 5% of value added
- Labour by education: GTAP skilled labour split into f-labs (secondary) and f-labt (tertiary): tertiary share 0.55 in government, education, health, finance, communication and business services, 0.30 elsewhere; GTAP unskilled labour = f-labn (no or primary education)
- Transfers: remittances = WDI BX.TRF.PWKR.CD.DT 2017 (45 US$ mn); budget grants = 30% of net ODA (WDI DT.ODA.ODAT.CD 2017) = 142; government transfers to households = 1% of GDP (101) - illustrative
- Direct taxes: no WDI tax revenue data: GTAP taxes kept
- Rural / urban households: urban per-capita consumption = 2.0 x rural; food budget shares 0.60 rural, 0.45 urban (no household survey)
- Rural / urban households: factor income shares of rural households: land 0.90, unskilled labour 0.71, secondary labour 0.25, tertiary labour 0.10, capital 0.39 (capital share solved so that both groups save the same share of income); remittances 40% rural; direct taxes 20% rural
- Government investment: public investment = 45% of total investment (901 US$ mn, 8.9% of GDP), financed by government savings 812, foreign project loans 50 and domestic borrowing 40
- Public investment by function: shares: inftrns 0.38, infenr 0.14, infwat 0.07, infagr 0.06, healthg 0.07, edupg 0.06, edusg 0.05, edutg 0.03, ogov 0.14 (typical African public investment programmes; replace with the country's capital budget)
- Exports: c-chem: exports without domestic output removed
- Exports: c-metl: exports reduced by 73.3 US$ mn to 90% of domestic output
- Poverty: no household survey: WDI SI.POV.NAHC (national line) 2018; rural = 1.3 x national, urban residual; Gini WDI SI.POV.GINI 2018 (rural 0.9 x) - replace with survey values
- Labour by education: employment by type from GTAP wage bills with relative wages 1 / 2.5 / 5 (none-primary / secondary / tertiary) and the WDI labour force 3841 thousand; unemployment rates from WDI SL.UEM.TOTL.ZS 4.9% scaled 0.8 / 1.3 / 1.1 by type
```
