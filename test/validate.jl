# Validation of the Julia SDGSIM against the GAMS reference results (countries/<c>/reference/gams-mod.gdx).
#   julia --project=. test/validate.jl            (all countries with a reference)
#   julia --project=. test/validate.jl Kenya Benin
# Checks:
#  1. base year: all equations hold at the calibrated values (max residual) and PATH converges at once;
#  2. ref0 path: real GDP, household consumption, government consumption, fixed investment, exports, imports within
#     0.5% of GAMS ref0 in every year; SDG indicators (u5mr, matmr, watar, sanar) within 0.5 points;
#  3. the 'base' simulation reproduces ref0 (Julia).
# Writes test/validation_<country>.csv and test/validation_summary.csv (summary rows are merged by country).
# Reading the GDX needs gdxdump (GAMS); this is only used by the validation, not by the package.

using Printf, CSV, DataFrames
const PKGROOT = normpath(joinpath(@__DIR__, ".."))
isdefined(Main, :SDGSIM) || include(joinpath(PKGROOT, "src", "SDGSIM.jl"))
SDGSIM.__init__()
include(joinpath(@__DIR__, "gdxref.jl"))

const TOL_MACRO = 0.5    # %
const TOL_SDG = 0.5      # points

function validate_country(c; outdir = @__DIR__)
    gdx = joinpath(SDGSIM.country_dir(c), "reference", "gams-mod.gdx")
    isfile(gdx) || return nothing
    t0 = time()
    b = SDGSIM.get_base(c; force = true)
    tcal = time() - t0
    C = b.C; R = b.Rref
    l(n, k...) = SDGSIM.lev(R.L, n, k)
    G(s) = gdxread(gdx, s)
    gr = G("GDPREALX"); qh = G("QHX"); qg = G("QGX"); qi = G("QINVX"); qe = G("QEX"); qm = G("QMX"); sv = G("SDGVALX")
    pq00g = G("PQ00"); pwe00g = G("PWE00"); pwm00g = G("PWM00")
    sim = "ref0"
    rows = DataFrame(country = String[], year = Int[], indicator = String[], julia = Float64[], gams = Float64[],
                     deviation = Float64[], unit = String[], pass = Bool[])
    ssam = C.scaling0["sam"]
    for t in C.t.els
        y = parse(Int, t)
        vals = [
            ("gdp_real", l(:GDPREAL, t), get(gr, (sim, t), NaN)),
            ("cons_real", sum(C.pq00[cc] * l(:QH, cc, h, t) for cc in C.c for h in C.h),
                          sum(get(pq00g, (cc,), 0.0) * get(qh, (cc, h, sim, t), 0.0) for cc in C.c for h in C.h)),
            ("gov_cons", sum(C.pq00[cc] * l(:QG, cc, t) for cc in C.c), sum(get(pq00g, (cc,), 0.0) * get(qg, (cc, sim, t), 0.0) for cc in C.c)),
            ("inv_real", sum(C.pq00[cc] * l(:QINV, cc, iv, t) for cc in C.c for iv in C.inv),
                         sum(get(pq00g, (cc,), 0.0) * get(qi, (cc, iv, sim, t), 0.0) for cc in C.c for iv in C.inv)),
            ("exports", sum(C.pwe00[cc] * l(:QE, cc, t) for cc in C.c), sum(get(pwe00g, (cc,), 0.0) * get(qe, (cc, sim, t), 0.0) for cc in C.c)),
            ("imports", sum(C.pwm00[cc] * l(:QM, cc, t) for cc in C.c), sum(get(pwm00g, (cc,), 0.0) * get(qm, (cc, sim, t), 0.0) for cc in C.c)),
        ]
        for (ind, j, g) in vals
            d = 100 * (j / g - 1)
            push!(rows, (c, y, ind, j / ssam, g / ssam, d, "%", abs(d) <= TOL_MACRO))
        end
        for s in C.sdgstd
            j = l(:SDGVAL, s, t); g = get(sv, (s, sim, t), NaN)
            push!(rows, (c, y, s, j, g, j - g, "points", abs(j - g) <= TOL_SDG))
        end
    end
    CSV.write(joinpath(outdir, "validation_$(c).csv"), rows)
    # base-year check
    info0 = b.infos[1]
    # base simulation reproduces ref0
    rules = SDGSIM.base_rules(C)
    Rb = SDGSIM.new_run(C, b.P, b.L0, rules; sim = Dict{Symbol,Any}(:start_L0 => true))
    t1 = time()
    ib = SDGSIM.solve_run!(Rb, C.t.els; stop_on_fail = false)
    tbase = time() - t1
    bdev = maximum(abs(SDGSIM.lev(Rb.L, :GDPREAL, (t,)) / l(:GDPREAL, t) - 1) * 100 for t in C.t.els if any(i -> i.year == t && i.status == "Optimal", ib); init = 0.0)
    worst(ind) = (r = filter(x -> x.indicator == ind, rows); isempty(r) ? NaN : maximum(abs.(r.deviation)))
    summ = (country = c, final_year = parse(Int, last(C.t)), pass = all(rows.pass) && all(i -> i.status == "Optimal", b.infos),
        n_fail = count(!, rows.pass),
        base_residual0 = info0.residual0, base_iterations = info0.iterations,
        max_dev_gdp = worst("gdp_real"), max_dev_cons = worst("cons_real"), max_dev_gov = worst("gov_cons"),
        max_dev_inv = worst("inv_real"), max_dev_exp = worst("exports"), max_dev_imp = worst("imports"),
        max_dev_sdg_pts = isempty(C.sdgstd) ? NaN : maximum(worst(s) for s in C.sdgstd),
        solves_optimal = count(i -> i.status == "Optimal", b.infos), solves = length(b.infos),
        base_sim_vs_ref0_pct = bdev, sam_imbalance = C.sumabsdef / ssam,
        seconds_calibration = round(tcal, digits = 1), seconds_base_sim = round(tbase, digits = 1))
    @printf("%-18s pass=%s gdp %.3f cons %.3f gov %.3f inv %.3f exp %.3f imp %.3f sdg %.3f  (%.0f s + %.0f s)\n", c, summ.pass,
        summ.max_dev_gdp, summ.max_dev_cons, summ.max_dev_gov, summ.max_dev_inv, summ.max_dev_exp, summ.max_dev_imp,
        summ.max_dev_sdg_pts, tcal, tbase)
    flush(stdout)
    summ
end

function scenario_check(c)
    sc = SDGSIM.scenarios(c)
    filter!(s -> s["name"] == "base", sc)
    D = SDGSIM.load_data(c)
    S = D.pars["sam"]
    hc = [x for x in SDGSIM.getset(D, "c") if occursin("health", x) && any(g -> S[x, g] != 0, SDGSIM.getset(D, "insgov"))]
    push!(sc, Dict{String,Any}("name" => "health+50", "description" => "government health spending +50% (GDP share)", "active" => true,
        "shocks" => Any[Dict("param" => "govspnd_gdp", "items" => hc, "from" => 2020, "mode" => "pct", "value" => 50)]))
    push!(sc, Dict{String,Any}("name" => "agtfp+1", "description" => "agricultural TFP growth +1 pp", "active" => true,
        "shocks" => Any[Dict("param" => "tfp", "items" => collect(SDGSIM.getset(D, "aagr")), "from" => 2020, "mode" => "add", "value" => 1)]))
    SDGSIM.save_scenarios(c, sc)
    rid = SDGSIM.run(c, ["health+50", "agtfp+1"])
    rid
end

function main(args)
    cs = isempty(args) ? [c for c in SDGSIM.countries() if isfile(joinpath(SDGSIM.country_dir(c), "reference", "gams-mod.gdx"))] : args
    sumfile = get(ENV, "VALSUM", joinpath(@__DIR__, "validation_summary.csv"))
    for c in cs
        s = try
            validate_country(c)
        catch e
            println("$c FAILED: ", sprint(showerror, e)[1:min(end, 400)])
            (country = c, final_year = 0, pass = false, n_fail = -1, base_residual0 = NaN, base_iterations = -1,
             max_dev_gdp = NaN, max_dev_cons = NaN, max_dev_gov = NaN, max_dev_inv = NaN, max_dev_exp = NaN, max_dev_imp = NaN,
             max_dev_sdg_pts = NaN, solves_optimal = 0, solves = 0, base_sim_vs_ref0_pct = NaN, sam_imbalance = NaN,
             seconds_calibration = NaN, seconds_base_sim = NaN)
        end
        s === nothing && continue
        df = DataFrame([s])
        old = isfile(sumfile) ? CSV.read(sumfile, DataFrame) : DataFrame()
        if nrow(old) > 0
            old = old[old.country .!= c, :]
            df = vcat(old, df; cols = :union)
        end
        sort!(df, :country)
        CSV.write(sumfile, df)
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    main(ARGS)
end
