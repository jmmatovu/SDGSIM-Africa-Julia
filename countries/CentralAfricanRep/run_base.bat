@echo off
title SDGSIM CentralAfricanRep - calibration and base run
cd /d "%~dp0"
set "SDGSIM_COUNTRY_DIR=%~dp0"
set "SDGSIM_COUNTRY_DIR=%SDGSIM_COUNTRY_DIR:~0,-1%"
where julia >nul 2>&1
if errorlevel 1 goto nojulia

julia --project=. -e "import Pkg; Pkg.instantiate()"
if errorlevel 1 goto pkgerror
julia --project=. -e "include(\"src/SDGSIM.jl\"); using .SDGSIM; SDGSIM.calibrate(\"CentralAfricanRep\"; progress=(m,f)->println(m)); println(\"run \", SDGSIM.run(\"CentralAfricanRep\", [\"base\"]; progress=(m,f)->println(m)))"
echo.
echo Finished - results are in the results folder.
pause
exit /b 0
:pkgerror
echo ERROR: the Julia packages could not be installed - see the messages above.
pause
exit /b 1
:nojulia
echo.
echo ERROR: Julia was not found on this computer.
echo Install Julia 1.12 from https://julialang.org/downloads/ - tick "Add Julia to PATH" - then start this file again.
pause
exit /b 1
