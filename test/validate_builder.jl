# Validation of the Julia data pipeline against the Python output (the workbooks in countries/<Country>/datasets/).
#
#   julia --project=. test/validate_builder.jl [Country,Country,...|all] [--replace] [--pyref <dir>]
#
# --pyref <dir>: second reference = output of the CURRENT Python builder (SDGSIM-Africa/builder, imported read-only and
# redirected to <dir>/<Country>/ by test/run_py_current.py). Used for countries whose published workbooks were made by
# an older version of build_country.py / workbooks.py.
#
# For each country the Julia builder writes into a temporary folder; then both workbooks are compared with the existing
# ones: symbols (and their order), records (keys and order), values (relative tolerance 1e-6, absolute 1e-9), red-cell
# flags, and the raw layout of every sheet (all cells, values and red fonts); the build log text is compared too.
# Result: test/builder_validation.csv.  With --replace, the datasets of countries that validate are replaced by the
# Julia output (identical content).

include(joinpath(@__DIR__, "..", "builder", "AfricaBuilder.jl"))
include(joinpath(@__DIR__, "..", "builder", "sierraleone.jl"))
using .AfricaBuilder, .SierraLeoneBuilder
using CSV, DataFrames, Printf

const RW = AfricaBuilder
const RTOL, ATOL = 1e-6, 1e-9

close_enough(a, b) = a == b || (a isa Real && b isa Real && abs(a - b) <= max(ATOL, RTOL * max(abs(a), abs(b))))
reldiff(a, b) = (a isa Real && b isa Real) ? (a == b ? 0.0 : abs(a - b) / max(abs(a), abs(b), 1e-300)) : (a == b ? 0.0 : Inf)

"""compares two workbooks; returns a NamedTuple of counts and the first difference messages"""
function compare_wb(pyf, jlf)
    P, pn = RW.read_wb(pyf)
    J, jn = RW.read_wb(jlf)
    msgs = String[]
    note(m) = length(msgs) < 8 && push!(msgs, m)
    pn == jn || note("symbol list differs: only python $(setdiff(pn, jn)), only julia $(setdiff(jn, pn))" * (Set(pn) == Set(jn) ? " (order)" : ""))
    nrec = 0; vdiff = 0; rdiff = 0; kdiff = 0; maxrel = 0.0
    for nm in pn
        haskey(J, nm) || continue
        p, j = P[nm], J[nm]
        (p.typ == j.typ && p.dim == j.dim) || note("$nm: type/dim $(p.typ)/$(p.dim) vs $(j.typ)/$(j.dim)")
        nrec += length(p.order)
        if p.order != j.order
            kdiff += length(symdiff(Set(p.order), Set(j.order))) + (Set(p.order) == Set(j.order) ? 1 : 0)
            note("$nm: records differ: only python $(first(collect(setdiff(Set(p.order), Set(j.order))), 3)), only julia $(first(collect(setdiff(Set(j.order), Set(p.order))), 3))" *
                 (Set(p.order) == Set(j.order) ? " (order)" : ""))
        end
        for k in p.order
            haskey(j.recs, k) || continue
            a, b = p.recs[k], j.recs[k]
            maxrel = max(maxrel, reldiff(a, b))
            if !close_enough(a, b)
                vdiff += 1
                note("$nm$(k): python $a, julia $b")
            end
            if (k in p.red) != (k in j.red)
                rdiff += 1
                note("$nm$(k): red python $(k in p.red), julia $(k in j.red)")
            end
        end
    end
    # raw layout of every sheet
    PS, JS = RW.read_xlsx_cells(pyf), RW.read_xlsx_cells(jlf)
    ldiff = 0
    keys(PS) == keys(JS) || (ldiff += 1; note("sheets differ: $(symdiff(Set(keys(PS)), Set(keys(JS))))"))
    nonempty(d) = Dict(k => v for (k, v) in d if !(v[1] === nothing || v[1] == ""))
    for sh in intersect(keys(PS), keys(JS))
        a, b = nonempty(PS[sh]), nonempty(JS[sh])
        for k in union(keys(a), keys(b))
            x, y = get(a, k, (nothing, false)), get(b, k, (nothing, false))
            if !(close_enough(x[1], y[1]) && x[2] == y[2])
                ldiff += 1
                note("cell $(sh)!$(RW.collet(k[2]))$(k[1]): python $(x), julia $(y)")
            end
        end
    end
    return (symbols=length(pn), records=nrec, keydiffs=kdiff, valdiffs=vdiff, reddiffs=rdiff, layoutdiffs=ldiff, maxrel=maxrel, msgs=msgs)
end

function compare_log(pyf, jlf)
    norm(s) = [l for l in split(replace(s, "\r\n" => "\n"), "\n") if !startswith(l, "written ")]
    isfile(pyf) || return "no python log"
    norm(read(pyf, String)) == norm(read(jlf, String)) ? "identical" : "differs"
end

function main(args)
    sel = isempty(args) || args[1] == "all" ? vcat([c[2][2] for c in COUNTRIES], ["SierraLeone"]) : String.(split(args[1], ","))
    replace_ok = "--replace" in args
    ip = findfirst(==("--pyref"), args)
    pyref = ip === nothing ? nothing : args[ip+1]
    rows = []
    csvp = joinpath(@__DIR__, "builder_validation.csv")
    for name in sel
        ds = joinpath(RW.ROOT, "countries", name, "datasets")
        tmp = mktempdir()
        local iso, opt
        try
            if name == "SierraLeone"
                iso, opt = "sln", "IFPRI SAM builder"
                build_sierraleone(tmp)
            else
                g = gtapcode(name)
                iso = lowercase(COUNTRY[g][1])
                o = build_options(g)
                opt = (o.robust ? "robust " : "") * (o.short ? "short" : "")
                opt = isempty(opt) ? "default" : strip(opt)
                redirect_stdout(devnull) do
                    RW.build(g; robust=o.robust, short=o.short, outdir=tmp)
                end
            end
        catch e
            push!(rows, (country=name, workbook="(build)", options="", symbols=0, records=0, keydiffs=0, valdiffs=0, reddiffs=0,
                         layoutdiffs=0, max_reldiff=NaN, build_log="", status="BUILD FAILED", notes=sprint(showerror, e)[1:min(end, 300)],
vs_current_python="", current_python_notes=""))
            println("$name: BUILD FAILED ", sprint(showerror, e))
            continue
        end
        lg = compare_log(joinpath(ds, "$iso-build-log.txt"), joinpath(tmp, "$iso-build-log.txt"))
        allok = true
        for kind in ("general", "sdg")
            f = "$iso-$kind-data.xlsx"
            r = compare_wb(joinpath(ds, f), joinpath(tmp, f))
            ok = r.keydiffs == 0 && r.valdiffs == 0 && r.reddiffs == 0 && r.layoutdiffs == 0 && isempty(r.msgs)
            allok &= ok
            push!(rows, (country=name, workbook=kind, options=opt, symbols=r.symbols, records=r.records, keydiffs=r.keydiffs,
                         valdiffs=r.valdiffs, reddiffs=r.reddiffs, layoutdiffs=r.layoutdiffs, max_reldiff=r.maxrel, build_log=lg,
                         status=ok ? (r.maxrel == 0 ? "identical" : "identical within 1e-6") : "DIFFERENT", notes=join(r.msgs, " | ")))
            @printf("%-18s %-7s %-12s syms %3d recs %5d keydiff %d valdiff %d reddiff %d layout %d maxrel %.2e log %s %s\n",
                    name, kind, opt, r.symbols, r.records, r.keydiffs, r.valdiffs, r.reddiffs, r.layoutdiffs, r.maxrel, lg, ok ? "OK" : "DIFFERENT")
            ok || foreach(m -> println("    ", m), r.msgs)
            # optional second reference: the CURRENT Python builder run into <pyref>/<Country>/ (see header)
            cur, curnote = "not run", ""
            if pyref !== nothing && isfile(joinpath(pyref, name, f))
                q = compare_wb(joinpath(pyref, name, f), joinpath(tmp, f))
                qok = q.keydiffs == 0 && q.valdiffs == 0 && q.reddiffs == 0 && q.layoutdiffs == 0 && isempty(q.msgs)
                qlog = compare_log(joinpath(pyref, name, "$iso-build-log.txt"), joinpath(tmp, "$iso-build-log.txt"))
                cur = (qok ? (q.maxrel == 0 ? "identical" : "identical within 1e-6") : "DIFFERENT") * ", log " * qlog
                curnote = join(q.msgs, " | ")
                println("    vs current Python code: ", cur)
            end
            rows[end] = merge(rows[end], (vs_current_python=cur, current_python_notes=curnote))
        end
        if allok && replace_ok
            for f in readdir(tmp)
                cp(joinpath(tmp, f), joinpath(ds, f); force=true)
            end
            println("    replaced $ds with the Julia output")
        end
        rm(tmp; recursive=true, force=true)
    end
    df = DataFrame(rows)
    if isfile(csvp) && !(isempty(args) || args[1] == "all")       # partial run: update the rows of these countries
        old = CSV.read(csvp, DataFrame; types=String)
        old = old[.!in.(old.country, Ref(Set(sel))), :]
        new = DataFrame([n => string.(df[!, n]) for n in names(df)])
df = vcat(old, new; cols=:union)
        order = Dict(n => i for (i, n) in enumerate(vcat([c[2][2] for c in COUNTRIES], ["SierraLeone"])))
        sort!(df, :country; by=c -> get(order, c, 999))
    end
    CSV.write(csvp, df)
    println("written $csvp")
end

main(ARGS)
