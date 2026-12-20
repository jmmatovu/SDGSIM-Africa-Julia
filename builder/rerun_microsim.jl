# Re-run the microsimulation for the latest run (with the example scenarios) of each country.
# usage: julia --project=. builder/rerun_microsim.jl [countries...]
include(joinpath(@__DIR__, "..", "src", "SDGSIM.jl")); using .SDGSIM
import JSON3
root = joinpath(@__DIR__, "..", "countries")
cs = isempty(ARGS) ? sort(filter(c -> isdir(joinpath(root, c, "datasets")), readdir(root))) : ARGS
for c in cs
    try
        rd = joinpath(root, c, "results")
        runs = sort(filter(r -> isfile(joinpath(rd, r, "run.json")), readdir(rd)))
        runs = filter(r -> "sdg-package" in String.(JSON3.read(read(joinpath(rd, r, "run.json"), String)).scenarios), runs)
        isempty(runs) && (println("$c: no example run"); continue)
        t = time(); SDGSIM.microsim(c, runs[end])
        println("$c: microsim ", runs[end], " ", round(time() - t, digits = 1), " s"); flush(stdout)
    catch e
        println("$c: ERROR ", sprint(showerror, e)[1:min(end, 300)]); flush(stdout)
    end
end
println("ALL DONE")
