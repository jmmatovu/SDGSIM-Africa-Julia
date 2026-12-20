@echo off
rem SDGSIM Studio - double-click to start the app of this folder (country folder or shared root).
rem The browser opens when the server is ready (first start: compilation takes 1-3 minutes).
cd /d "%~dp0"
where julia >/dev/null 2>&1
if errorlevel 1 (
  echo ERROR: Julia was not found - install Julia 1.12 from https://julialang.org/downloads/
  pause
  exit /b 1
)
julia --project=.. -e "import Pkg; Pkg.instantiate()"
julia --project=.. --threads=2 --depwarn=no run.jl
echo The app has stopped.
pause
