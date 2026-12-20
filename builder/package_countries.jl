# Makes every country folder a self-contained SDGSIM package: model code, data and the Genie app.
#
#     julia --project=. builder/package_countries.jl [Country,Country,...|all]
#
# countries/<Country>/
#     Project.toml, Manifest.toml   Julia environment (same packages as the master project)
#     src/                          SDGSIM model (copy of the master src/)
#     app/                          Genie application (copy of the master app/)
#     datasets/                     input workbooks of the country (built by builder/pipeline.jl)
#     reference/                    GAMS results used for validation (if available)
#     scenarios.json, settings.json, results/
#     start_app.bat                 double-click: starts the app of this country in the browser
#     run_base.bat                  calibration + base run without the app
#     README.md
const ROOT = normpath(joinpath(@__DIR__, ".."))

function copytree(src, dst)
    isdir(dst) && rm(dst; recursive=true, force=true)
    cp(src, dst)
end

function package(c::AbstractString)
    cdir = joinpath(ROOT, "countries", c)
    isdir(joinpath(cdir, "datasets")) || error("$c: no datasets folder")
    for d in ("src", "app")
        copytree(joinpath(ROOT, d), joinpath(cdir, d))
    end
    for f in ("Project.toml", "Manifest.toml")
        cp(joinpath(ROOT, f), joinpath(cdir, f); force=true)
    end
    mkpath(joinpath(cdir, "results"))
    # batch files need Windows line endings
    crlf(t) = replace(replace(t, "\r\n" => "\n"), "\n" => "\r\n")
    juliacheck = """
where julia >nul 2>&1
if errorlevel 1 goto nojulia
"""
    nojulia = """
:nojulia
echo.
echo ERROR: Julia was not found on this computer.
echo Install Julia 1.12 from https://julialang.org/downloads/ - tick "Add Julia to PATH" - then start this file again.
pause
exit /b 1
"""
    write(joinpath(cdir, "start_app.bat"), crlf("""
@echo off
title SDGSIM Studio - $c
cd /d "%~dp0"
set "SDGSIM_COUNTRY_DIR=%~dp0"
set "SDGSIM_COUNTRY_DIR=%SDGSIM_COUNTRY_DIR:~0,-1%"
echo ============================================================
echo  SDGSIM Studio - $c   (Julia / Genie)
echo  The first start installs and compiles the Julia packages
echo  and can take several minutes. The app then opens in your
echo  browser. Keep this window open while you use the app.
echo ============================================================
$juliacheck
echo [1/2] Checking the Julia packages ...
julia --project=. -e "import Pkg; Pkg.instantiate()"
if errorlevel 1 goto pkgerror
echo [2/2] Starting the app ...
julia --project=. --threads=2 --depwarn=no app/run.jl
echo.
echo The app has stopped.
pause
exit /b 0
:pkgerror
echo.
echo ERROR: the Julia packages could not be installed - see the messages above.
echo An internet connection is needed the first time.
pause
exit /b 1
$nojulia"""))
    write(joinpath(cdir, "run_base.bat"), crlf("""
@echo off
title SDGSIM $c - calibration and base run
cd /d "%~dp0"
set "SDGSIM_COUNTRY_DIR=%~dp0"
set "SDGSIM_COUNTRY_DIR=%SDGSIM_COUNTRY_DIR:~0,-1%"
$juliacheck
julia --project=. -e "import Pkg; Pkg.instantiate()"
if errorlevel 1 goto pkgerror
julia --project=. -e "include(\\"src/SDGSIM.jl\\"); using .SDGSIM; SDGSIM.calibrate(\\"$c\\"; progress=(m,f)->println(m)); println(\\"run \\", SDGSIM.run(\\"$c\\", [\\"base\\"]; progress=(m,f)->println(m)))"
echo.
echo Finished - results are in the results folder.
pause
exit /b 0
:pkgerror
echo ERROR: the Julia packages could not be installed - see the messages above.
pause
exit /b 1
$nojulia"""))
    logf = filter(f -> endswith(f, "-build-log.txt"), readdir(joinpath(cdir, "datasets")))
    log = isempty(logf) ? "" : read(joinpath(cdir, "datasets", logf[1]), String)
    write(joinpath(cdir, "README.md"), """
# SDGSIM $c (Julia version)

Self-contained SDGSIM (MAMS with the SDG module) package for $c, base year 2017: model code (Julia, JuMP + PATH),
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
| `docs/` | Model Summary of $c, the Julia User Manual and Technical Manual (PDF) |

## Build log of the dataset

```
$(strip(log))
```
""")
    return cdir
end

todo = length(ARGS) == 0 || ARGS[1] == "all" ? sort(filter(d -> isdir(joinpath(ROOT, "countries", d)), readdir(joinpath(ROOT, "countries")))) :
       split(ARGS[1], ",")
for c in todo
    try
        package(c)
        println("OK ", c)
    catch e
        println("FAILED ", c, ": ", e)
    end
end
