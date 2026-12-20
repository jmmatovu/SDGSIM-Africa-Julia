# Overview of all country datasets (port of summarize.py, without the GAMS calibration / Excel app columns):
#   julia --project=. builder/summarize.jl      -> docs/datasets-overview.xlsx and docs/datasets-overview.md

include(joinpath(@__DIR__, "AfricaBuilder.jl"))
using .AfricaBuilder
using CSV, DataFrames
const AB = AfricaBuilder

function summarize()
    rows = Vector{Any}[]
    for (g, (iso, name)) in vcat(COUNTRIES, ["sle" => ("SLE", "SierraLeone")])
        pfx = name == "SierraLeone" ? "sln" : lowercase(iso)
        logp = joinpath(AB.ROOT, "countries", name, "datasets", "$pfx-build-log.txt")
        log = isfile(logp) ? read(logp, String) : ""
        gdp = match(r"GDP at market prices (\d+)", log)
        acc = match(r"SDGSIM SAM: (\d+) accounts", log)
        nas = count("\n- ", log)
        sv = joinpath(AB.DATA, "surveys", "$pfx-survey-summary.csv")
        svname = ""
        if isfile(joinpath(AB.DATA, "surveys", "$pfx-les-parameters.csv")) && isfile(sv)
            s = CSV.read(sv, DataFrame)
            svname = strip(("survey" in names(s) ? string(s.survey[1]) : "") * " " * ("year" in names(s) ? string(s.year[1]) : ""))
        end
        opt = name == "SierraLeone" ? "IFPRI SAM builder" : (o = build_options(g); o.robust || o.short ?
              strip((o.robust ? "robust " : "") * (o.short ? "short (to 2035)" : "")) : "default")
        push!(rows, Any[name, iso, name == "SierraLeone" ? "-" : g, gdp === nothing ? nothing : parse(Int, gdp[1]),
                        acc === nothing ? nothing : parse(Int, acc[1]), isempty(svname) ? "none (GTAP CDE / WDI)" : svname, nas, opt])
    end
    hdr = ["Country", "ISO3", "GTAP region", "GDP 2017 (US\$ mn, SAM)", "SAM accounts", "Household survey", "Assumptions (red)", "Build options"]
    ws = AB.XSheet("Countries")
    AB.setcell!(ws, 1, 1, "SDGSIM-Africa: country datasets (base year 2017)", AB.ST_CTITLE)
    ws.maxrow = 2
    AB.appendrow!(ws, Any[hdr...], AB.ST_HDR)
    foreach(r -> AB.appendrow!(ws, r), rows)
    for (j, w) in enumerate([20, 7, 8, 14, 9, 30, 10, 20])
        push!(ws.widths, j => Float64(w))
    end
    mkpath(joinpath(AB.ROOT, "docs"))
    AB.save_xlsx(joinpath(AB.ROOT, "docs", "datasets-overview.xlsx"), [ws])
    md = ["# SDGSIM-Africa datasets", "",
          "Input workbooks of $(length(rows)) countries (base year 2017), built by `builder/pipeline.jl`.", "",
          "| " * join(hdr, " | ") * " |", "|" * repeat("---|", length(hdr))]
    for r in rows
        push!(md, "| " * join([x === nothing ? "" : string(x) for x in r], " | ") * " |")
    end
    write(joinpath(AB.ROOT, "docs", "datasets-overview.md"), join(md, "\n") * "\n")
    println("written docs/datasets-overview.xlsx and docs/datasets-overview.md ($(length(rows)) countries)")
end

if abspath(PROGRAM_FILE) == @__FILE__
    summarize()
end
