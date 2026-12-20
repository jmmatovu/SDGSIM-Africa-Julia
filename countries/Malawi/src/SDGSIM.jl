"""
    module SDGSIM

Julia version of SDGSIM (MAMS with the SDG module). Public API: see API.md.
"""
module SDGSIM

using JuMP
using PATHSolver
using XLSX
using DataFrames
using CSV
using JSON3
using Dates
using Printf
using Statistics
using LinearAlgebra
using Random

const ROOT = normpath(joinpath(@__DIR__, ".."))
const PATH_LICENSE = "1259252040&Courtesy&&&USR&GEN2035&5_1_2026&1000&PATH&GEN&31_12_2035&0_0_0&6000&0_0"

function __init__()
    r = get(ENV, "SDGSIM_ROOT", "")
    r != "" && set_root!(r)
    try
        PATHSolver.c_api_License_SetString(PATH_LICENSE)
    catch e
        @warn "PATH licence could not be set" exception = e
    end
end

include("gams.jl")
include("data.jl")
include("calib.jl")
include("calib2.jl")
include("calib_sdg.jl")
include("model.jl")
include("closure.jl")
include("dynamics.jl")
include("scenarios.jl")
include("reports.jl")
include("poverty.jl")
include("api.jl")
include("dasp.jl")
include("dasp_report.jl")
include("microsim.jl")

end # module
