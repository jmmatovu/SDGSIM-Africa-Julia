# SDGSIM Mozambique (Julia version)

Self-contained SDGSIM (MAMS with the SDG module) package for Mozambique, base year 2017: model code (Julia, JuMP + PATH),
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
| `docs/` | Model Summary of Mozambique, the Julia User Manual and Technical Manual (PDF) |

## Build log of the dataset

```
Mozambique SDGSIM dataset (base year 2017) - build log

GTAP 11b SAM moz: GDP at market prices 13201 US$ million (2017), 817 cells
government education split from WDI SE.XPD.PRIM/SECO/TERT.ZS: edupg 0.526, edusg 0.327, edutg 0.146
split admn: government share of output 0.971
split educ: government share of output 0.728
split heal: government share of output 0.971
tax revenue GTAP 20.8% of GDP; WDI GC.TAX.TOTL.GD.ZS 2017 22.1%
households: rural population share 0.674 (WDI 2017); urban/rural per-capita consumption 2.00 (assumption); rural share of consumption 0.508
h-rur: income 5715, consumption 4847, savings 530 (9.3% of income)
h-urb: income 6667, consumption 4695, savings 618 (9.3% of income)
SDGSIM SAM: 102 accounts, 1246 cells, max imbalance 0.000000
SDG u5mr: base 72.0 (2017), goal 36.0 (illustrative)
SDG matmr: base 187.0 (2017), goal 93.5 (illustrative)
SDG watar: base 52.2 (2017), goal 76.1 (illustrative)
SDG sanar: base 29.5 (2017), goal 64.8 (illustrative)

ASSUMPTIONS (shown in red in the workbooks)
- Sectors: a-petr dropped (value added below 0.05% of GDP in GTAP); its supply is imported
- Re-exports: c-ogas: exports reduced by 0.3 US$ mn (re-exports netted against imports)
- Re-exports: c-petr: exports reduced by 1.3 US$ mn (re-exports netted against imports)
- Government services by function: public administration (GTAP osg) bought by government split into transport 0.10, water 0.03, agriculture 0.05, energy 0.04 and other government 0.78 (no functional budget data)
- Labour: a-real has (almost) no labour payments in GTAP: labour set to 5% of value added
- Capital: a-healthng has (almost) no capital payments in GTAP: capital set to 5% of value added
- Capital: a-osrv has (almost) no capital payments in GTAP: capital set to 5% of value added
- Labour by education: GTAP skilled labour split into f-labs (secondary) and f-labt (tertiary): tertiary share 0.55 in government, education, health, finance, communication and business services, 0.30 elsewhere; GTAP unskilled labour = f-labn (no or primary education)
- Transfers: remittances = WDI BX.TRF.PWKR.CD.DT 2017 (258 US$ mn); budget grants = 30% of net ODA (WDI DT.ODA.ODAT.CD 2017) = 542; government transfers to households = 1% of GDP (132) - illustrative
- Direct taxes: household direct taxes raised by 173 US$ mn (1.3% of GDP) so that total tax revenue matches WDI (GTAP covers few income taxes)
- Transfers: government savings below 1% of GDP: additional budget support from abroad of 436 US$ mn (3.3% of GDP) instead of foreign savings
- Rural / urban households: urban per-capita consumption = 2.0 x rural; food budget shares 0.60 rural, 0.45 urban (no household survey)
- Rural / urban households: factor income shares of rural households: land 0.90, unskilled labour 0.74, secondary labour 0.25, tertiary labour 0.10, capital 0.15 (capital share solved so that both groups save the same share of income); remittances 40% rural; direct taxes 20% rural
- Government investment: public investment = 27% of total investment (909 US$ mn, 6.9% of GDP), financed by government savings 132, foreign project loans 710 and domestic borrowing 67
- Public investment by function: shares: inftrns 0.38, infenr 0.14, infwat 0.07, infagr 0.06, healthg 0.07, edupg 0.06, edusg 0.05, edutg 0.03, ogov 0.14 (typical African public investment programmes; replace with the country's capital budget)
- Poverty: no household survey: WDI SI.POV.NAHC (national line) 2019; rural = 1.3 x national, urban residual; Gini WDI SI.POV.GINI 2019 (rural 0.9 x) - replace with survey values
- Labour by education: employment by type from GTAP wage bills with relative wages 1 / 2.5 / 5 (none-primary / secondary / tertiary) and the WDI labour force 12130 thousand; unemployment rates from WDI SL.UEM.TOTL.ZS 3.9% scaled 0.8 / 1.3 / 1.1 by type
```
