# Prepares every country for packaging: starter scenarios, removal of test results, calibration with the Julia model.
#     julia --project=. builder/finalize.jl [Country,...|all]
include(joinpath(@__DIR__, "..", "src", "SDGSIM.jl"))
using .SDGSIM
SDGSIM.__init__()

const AGR = ("a-cere", "a-vegf", "a-ocrp", "a-lvst", "a-frst", "a-fish")

function starter(c)
    info = SDGSIM.country_info(c)
    last = maximum(info["years"])
    acts = SDGSIM.domain_items(c, "a")
    agr = [a for a in acts if a in AGR]
    sc = Dict{String,Any}[
        Dict("name" => "base", "description" => "business as usual", "active" => true, "shocks" => Any[]),
        Dict("name" => "health+50", "active" => false,
             "description" => "government health spending +50% (share of GDP) from 2020",
             "shocks" => Any[Dict("param" => "govspnd_gdp", "items" => ["c-healthg"], "mode" => "pct", "value" => 50,
                                  "from" => 2020, "to" => last)]),
    ]
    isempty(agr) || push!(sc, Dict("name" => "agtfp+1", "active" => false,
             "description" => "agricultural TFP growth +1 percentage point from 2020",
             "shocks" => Any[Dict("param" => "tfp", "items" => agr, "mode" => "add", "value" => 1, "from" => 2020, "to" => last)]))
    SDGSIM.save_scenarios(c, sc)
end

todo = length(ARGS) == 0 || ARGS[1] == "all" ? SDGSIM.countries() : split(ARGS[1], ",")
open(joinpath(@__DIR__, "..", "test", "finalize_status.csv"), "w") do io
    println(io, "country,status,seconds,message")
    for c in todo
        t0 = time()
        try
            rd = joinpath(SDGSIM.country_dir(c), "results")
            isdir(rd) && rm(rd; recursive = true, force = true)
            mkpath(rd)
            st = joinpath(SDGSIM.country_dir(c), "settings.json")
            isfile(st) && rm(st)
            starter(c)
            r = SDGSIM.calibrate(c)
            println(io, c, ",OK,", round(time() - t0, digits = 1), ",", replace(string(get(r, "status", "")), "," => ";"))
            println("OK ", c, " ", round(time() - t0, digits = 1), " s")
        catch e
            println(io, c, ",FAILED,", round(time() - t0, digits = 1), ",", replace(sprint(showerror, e)[1:min(end, 200)], "," => ";", "\n" => " "))
            println("FAILED ", c, " ", e)
        end
        flush(io)
    end
end
