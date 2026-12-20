# SDGSIM Togo (Julia version)

Self-contained SDGSIM (MAMS with the SDG module) package for Togo, base year 2017: model code (Julia, JuMP + PATH),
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
| `docs/` | Model Summary of Togo, the Julia User Manual and Technical Manual (PDF) |

## Build log of the dataset

```
Togo SDGSIM dataset (base year 2017) - build log

GTAP 11b SAM tgo: GDP at market prices 6275 US$ million (2017), 771 cells
government education split from WDI SE.XPD.PRIM/SECO/TERT.ZS: edupg 0.655, edusg 0.164, edutg 0.181
split admn: government share of output 0.954
split educ: government share of output 0.768
split heal: government share of output 0.861
tax revenue GTAP 28.1% of GDP; WDI GC.TAX.TOTL.GD.ZS 2017 13.1%
households: rural population share 0.594 (WDI 2017); urban/rural per-capita consumption 2.30 (survey EHCVM 2018/19 2018); rural share of consumption 0.389
NOTE capital share of rural households at its bound (0.05): savings rates differ by group
h-rur: income 2822, consumption 2625, savings 162 (5.7% of income)
h-urb: income 4371, consumption 4132, savings 102 (2.3% of income)
SDGSIM SAM: 101 accounts, 1165 cells, max imbalance 0.000000
SDG u5mr: base 70.4 (2017), goal 35.2 (illustrative)
SDG matmr: base 443.0 (2017), goal 221.5 (illustrative)
SDG watar: base 60.6 (2017), goal 80.3 (illustrative)
SDG sanar: base 19.6 (2017), goal 59.8 (illustrative)

ASSUMPTIONS (shown in red in the workbooks)
- Sectors: a-ogas dropped (value added below 0.05% of GDP in GTAP); its supply is imported
- Sectors: a-petr dropped (value added below 0.05% of GDP in GTAP); its supply is imported
- Re-exports: c-ogas: exports reduced by 0.5 US$ mn (re-exports netted against imports)
- Re-exports: c-petr: exports reduced by 4.3 US$ mn (re-exports netted against imports)
- Government services by function: public administration (GTAP osg) bought by government split into transport 0.10, water 0.03, agriculture 0.05, energy 0.04 and other government 0.78 (no functional budget data)
- Labour: a-real has (almost) no labour payments in GTAP: labour set to 5% of value added
- Labour by education: GTAP skilled labour split into f-labs (secondary) and f-labt (tertiary): tertiary share 0.55 in government, education, health, finance, communication and business services, 0.30 elsewhere; GTAP unskilled labour = f-labn (no or primary education)
- Transfers: remittances = WDI BX.TRF.PWKR.CD.DT 2017 (404 US$ mn); budget grants = 30% of net ODA (WDI DT.ODA.ODAT.CD 2017) = 103; government transfers to households = 1% of GDP (63) - illustrative
- Transfers: household savings below 5% of income: additional private transfers from abroad of 1924 US$ mn (30.7% of GDP) instead of foreign savings
- Rural / urban households: factor income shares of rural households: land 0.90, unskilled labour 0.65, secondary labour 0.25, tertiary labour 0.10, capital 0.05 (capital share solved so that both groups save the same share of income); remittances 40% rural; direct taxes 20% rural
- Government investment: public investment = 49% of total investment (737 US$ mn, 11.7% of GDP), financed by government savings 670, foreign project loans 37 and domestic borrowing 30
- Public investment by function: shares: inftrns 0.38, infenr 0.14, infwat 0.07, infagr 0.06, healthg 0.07, edupg 0.06, edusg 0.05, edutg 0.03, ogov 0.14 (typical African public investment programmes; replace with the country's capital budget)
- Labour by education: employment by type from GTAP wage bills with relative wages 1 / 2.5 / 5 (none-primary / secondary / tertiary) and the WDI labour force 2534 thousand; unemployment rates from WDI SL.UEM.TOTL.ZS 3.7% scaled 0.8 / 1.3 / 1.1 by type
```
