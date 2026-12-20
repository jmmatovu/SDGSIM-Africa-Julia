# Example scenarios (the same set as in the SDGSIM-Africa Excel apps and the manuals).
#   julia --project=. builder/examples.jl add [Country ...]      add the examples (inactive) to scenarios.json
#   julia --project=. builder/examples.jl run [Country ...]      add them and run base + all examples (results/<run_id>)
# Definitions: builder/examples.json.  Items that do not exist in a country are dropped; a scenario without any
# remaining shock is skipped.  Existing scenarios with the same names are replaced, all other scenarios are kept.
include(joinpath(@__DIR__, "..", "src", "SDGSIM.jl"))
using .SDGSIM, JSON3
const S = SDGSIM

const EXAMPLES = joinpath(@__DIR__, "examples.json")

"Example scenarios for country c (items filtered to the country's domains)."
function example_scenarios(c)
    cat = Dict(string(x["id"]) => x for x in S.shock_catalog())
    out = Dict{String,Any}[]
    for s in JSON3.read(read(EXAMPLES, String))
        shocks = Any[]
        for x in s["shocks"]
            p = string(x["param"])
            dom = string(cat[p]["domain"])
            want = String[string(i) for i in x["items"]]
            its = isempty(dom) ? String[] : filter(in(Set(S.domain_items(c, dom))), want)
            !isempty(want) && isempty(its) && continue
            d = Dict{String,Any}("param" => p, "items" => its, "mode" => string(x["mode"]), "value" => x["value"],
                                 "from" => x["from"], "to" => x["to"])
            haskey(x, "profile") && (d["profile"] = Dict{String,Any}(string(k) => v for (k, v) in pairs(x["profile"])))
            push!(shocks, d)
        end
        isempty(shocks) && (println("  $c: $(s["name"]) skipped (no items)"); continue)
        push!(out, Dict{String,Any}("name" => string(s["name"]), "active" => false,
                                    "description" => "example: " * string(s["description"]), "shocks" => shocks))
    end
    out
end

"Add (or replace) the example scenarios in scenarios.json of country c; returns their names."
function add_examples!(c)
    ex = example_scenarios(c)
    names = Set(s["name"] for s in ex)
    v = Any[s for s in S.scenarios(c) if !(string(s["name"]) in names)]
    append!(v, ex)
    S.save_scenarios(c, v)
    [s["name"] for s in ex]
end

function main_examples(args)
    cmd = isempty(args) ? "add" : args[1]
    cs = length(args) > 1 ? args[2:end] : S.countries()
    cs = [c isa AbstractDict ? string(c["name"]) : string(c) for c in cs]
    for c in cs
        try
            nm = add_examples!(c)
            println("$c: $(length(nm)) example scenarios added")
            if cmd == "run"
                t0 = time()
                rid = S.run(c, vcat(["base"], nm); progress = (m, f) -> nothing)
                println("$c: run $rid finished in $(round((time() - t0) / 60, digits = 1)) min")
            end
        catch e
            println("$c: ERROR ", sprint(showerror, e))
        end
        flush(stdout)
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    main_examples(ARGS)
end
