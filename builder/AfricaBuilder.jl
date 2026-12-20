# SDGSIM-Africa data pipeline (Julia port of SDGSIM-Africa/builder): GTAP SAM -> SDGSIM SAM, WDI, surveys -> input workbooks.
module AfricaBuilder

using CSV, DataFrames, Printf, LinearAlgebra

const ROOT = normpath(joinpath(@__DIR__, ".."))
const DATA = joinpath(ROOT, "data")

include("wbwriter.jl")
include("countries.jl")
include("gtap_sam.jl")
include("build_country.jl")
include("workbooks.jl")
include("download_wdi.jl")

export build, COUNTRIES, COUNTRY, BUILD_OPTIONS, build_options, gtapcode, download_wdi, read_wb, write_wb

end
