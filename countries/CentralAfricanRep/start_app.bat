@echo off
title SDGSIM Studio - CentralAfricanRep
cd /d "%~dp0"
set "SDGSIM_COUNTRY_DIR=%~dp0"
set "SDGSIM_COUNTRY_DIR=%SDGSIM_COUNTRY_DIR:~0,-1%"
echo ============================================================
echo  SDGSIM Studio - CentralAfricanRep   (Julia / Genie)
echo  The first start installs and compiles the Julia packages
echo  and can take several minutes. The app then opens in your
echo  browser. Keep this window open while you use the app.
echo ============================================================
where julia >nul 2>&1
if errorlevel 1 goto nojulia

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
:nojulia
echo.
echo ERROR: Julia was not found on this computer.
echo Install Julia 1.12 from https://julialang.org/downloads/ - tick "Add Julia to PATH" - then start this file again.
pause
exit /b 1
