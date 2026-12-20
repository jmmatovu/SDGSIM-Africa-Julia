# Compare the Julia builder/surveys.jl outputs with the Python estimate_les_africa.py outputs, value by value.
#   julia --project=. test/survey_validation.jl <python-surveys-dir> <julia-surveys-dir> [out.csv]
using CSV, DataFrames, Printf

function validate(pydir, jldir; out=joinpath(@__DIR__, "survey_validation.csv"))
    isos = ["ben", "bfa", "civ", "mli", "ner", "sen", "tgo", "mwi", "tza", "uga", "nga", "eth", "gha"]
    res = DataFrame(iso3=String[], file=String[], area=String[], field=String[], python=String[], julia=String[],
                    reldiff=Float64[], ok=Bool[])
    for iso in isos, kind in ("les-parameters", "survey-summary")
        sub = iso == "gha" ? "flagged" : ""
        fn = "$iso-$kind.csv"
        p = CSV.read(joinpath(pydir, sub, fn), DataFrame; types=String)
        j = CSV.read(joinpath(jldir, sub, fn), DataFrame; types=String)
        names(p) == names(j) && nrow(p) == nrow(j) || error("$fn: shape/columns differ")
        for r in 1:nrow(p), c in names(p)
            c == "area" && continue
            kind == "les-parameters" && c == "group" && continue
            field = kind == "les-parameters" ? "$(p[r, "group"]).$c" : c
            pv, jv = p[r, c], j[r, c]
            px, jx = tryparse(Float64, pv), tryparse(Float64, jv)
            rd = px === nothing || jx === nothing ? (pv == jv ? 0.0 : NaN) :
                 px == jx ? 0.0 : abs(jx - px) / max(abs(px), eps())
            push!(res, (uppercase(iso), fn, p[r, "area"], field, pv, jv, rd, pv == jv))
        end
    end
    CSV.write(out, res)
    return res
end

if abspath(PROGRAM_FILE) == @__FILE__
    r = validate(ARGS[1], ARGS[2]; (length(ARGS) > 2 ? (out=ARGS[3],) : (;))...)
    for g in groupby(r, :iso3)
        @printf("%s  values=%d  all_ok=%s  max_reldiff=%.3g\n", g.iso3[1], nrow(g), all(g.ok), maximum(g.reldiff))
    end
end
