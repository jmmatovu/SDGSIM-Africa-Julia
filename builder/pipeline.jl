# SDGSIM-Africa data pipeline: builds the input workbooks of one, several or all countries.
#
#   julia --project=. builder/pipeline.jl <gtapcode[,gtapcode...]|all|SierraLeone> [--robust] [--short] [--download] [--out <dir>]
#
#   <gtapcode>   GTAP region code (ken), ISO3 (KEN) or folder name (Kenya); 'all' = the 38 GTAP countries + Sierra Leone
#   --robust     drop sectors below 0.3% of GDP and cap long-run growth at 5%
#   --short      model solved 2017-2035 instead of 2017-2040
#                (without --robust/--short each country uses its options of the published build: BUILD_OPTIONS in
#                 countries.jl - Guinea and Malawi robust+short, CentralAfricanRep and Congo short)
#   --download   download the WDI indicators first (default: the cached data/wdi/wdi_long.csv)
#   --out <dir>  country folder to build into (files go to <dir>/datasets/); with several countries <dir> is the parent
#                of the country folders (<dir>/<Country>/datasets/). Default: countries/<Country>/datasets/.
#
# Writes <iso>-general-data.xlsx, <iso>-sdg-data.xlsx and <iso>-build-log.txt. Nothing else is written to the country folder.
# Sierra Leone is built by builder/sierraleone.jl (IFPRI SAM and budget data).

include(joinpath(@__DIR__, "AfricaBuilder.jl"))
include(joinpath(@__DIR__, "sierraleone.jl"))
using .AfricaBuilder
using .SierraLeoneBuilder
using Printf

function main(args)
    isempty(args) && (println("usage: pipeline.jl <gtapcode|all> [--robust] [--short] [--download] [--out <dir>]"); return 1)
    arg = args[1]
    robust, short = "--robust" in args, "--short" in args
    i = findfirst(==("--out"), args)
    out = i === nothing ? nothing : abspath(args[i+1])
    "--download" in args && AfricaBuilder.download_wdi()
    todo = arg == "all" ? vcat(first.(COUNTRIES), ["SierraLeone"]) : String.(split(arg, ","))
    single = length(todo) == 1
    failed = String[]
    for c in todo
        try
            if lowercase(c) in ("sierraleone", "sle", "sln")
                dir = out === nothing ? joinpath(AfricaBuilder.ROOT, "countries", "SierraLeone", "datasets") :
                      single ? joinpath(out, "datasets") : joinpath(out, "SierraLeone", "datasets")
                mkpath(dir)
                build_sierraleone(dir)
                println("OK SierraLeone -> $dir")
                continue
            end
            g = gtapcode(c)
            opt = (robust || short) ? (robust=robust, short=short) : build_options(g)
            name = COUNTRY[g][2]
            dir = out === nothing ? nothing : single ? joinpath(out, "datasets") : joinpath(out, name, "datasets")
            t = @elapsed ctx = AfricaBuilder.build(g; robust=opt.robust, short=opt.short, outdir=dir)
            @printf("OK %s %s (robust=%s, short=%s) %d notes, %d assumptions, %.1f s\n", g, ctx.name, opt.robust, opt.short,
                    length(ctx.notes), length(ctx.assump), t)
        catch e
            push!(failed, c)
            println("FAILED $c: ", sprint(showerror, e))
        end
    end
    isempty(failed) || println("failed: ", join(failed, ", "))
    return isempty(failed) ? 0 : 1
end

if abspath(PROGRAM_FILE) == @__FILE__
    exit(main(ARGS))
end
