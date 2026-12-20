# Public API of module SDGSIM (API.md). All file paths go through country_dir(c) (data.jl).

"""
    countries() -> Vector{String}

Country folders (multi-country layout) or the single country (single-country mode).
"""
function countries()
    sc = single_country_dir()
    sc !== nothing && return [basename(sc)]
    d = joinpath(ROOT_DIR[], "countries")
    isdir(d) || return String[]
    sort([x for x in readdir(d) if isdir(joinpath(d, x)) && !startswith(x, ".") && isdir(joinpath(d, x, "datasets"))])
end

const _NAMES = Dict("CotedIvoire" => "Cote d'Ivoire", "DRCongo" => "DR Congo", "CentralAfricanRep" => "Central African Republic",
    "SierraLeone" => "Sierra Leone", "SouthAfrica" => "South Africa", "BurkinaFaso" => "Burkina Faso",
    "EquatorialGuinea" => "Equatorial Guinea")

"""
    country_info(c) -> Dict

name, iso, dataset, base_year, years, survey, gdp_usd_mn, population, n_accounts.
"""
function country_info(c::AbstractString)
    D = load_data(c)
    t2 = collect(getset(D, "t2"))
    S = D.pars["sam"]
    accs = unique(vcat([k[1] for k in keys(S.d)], [k[2] for k in keys(S.d)]))
    h = collect(getset(D, "h")); c_ = collect(getset(D, "c")); gov = collect(getset(D, "insgov")); row = collect(getset(D, "insrow"))
    inv = vcat(collect(getset(D, "inv")), collect(getset(D, "dstk")))
    sm(r, cc) = sum((S[i, j] for i in r for j in cc); init = 0.0)
    gdp = sm(c_, h) + sm(c_, gov) + sm(c_, inv) + sm(c_, row) - sm(row, c_)
    by = isempty(t2) ? 0 : parse(Int, t2[1])
    pop = haskey(D.pars, "pop0") ? D.pars["pop0"]["total", string(by)] : NaN
    hs = haskey(D.pars, "hhsurvey") && !isempty(D.pars["hhsurvey"]) ? "household survey" : nothing
    Dict{String,Any}("name" => get(_NAMES, c, c), "iso" => D.iso, "dataset" => "$(c)$(by)", "base_year" => by,
        "years" => parse.(Int, t2), "survey" => hs, "gdp_usd_mn" => round(gdp, digits = 1), "population" => pop,
        "n_accounts" => length(accs))
end

_todict(x) = x isa JSON3.Object ? Dict{String,Any}(string(k) => _todict(v) for (k, v) in pairs(x)) :
             x isa JSON3.Array ? Any[_todict(v) for v in x] : x

function _default_settings(c)
    D = load_data(c)
    t2 = parse.(Int, collect(getset(D, "t2")))
    rf = isempty(getset(D, "tminrep")) ? t2[1] : parse(Int, first(getset(D, "tminrep")))
    rl = isempty(getset(D, "tmaxrep")) ? t2[end] : parse(Int, first(getset(D, "tmaxrep")))
    Dict{String,Any}("final_year" => t2[end], "rep_first" => rf, "rep_last" => rl,
        "pov_years" => unique([t2[1], rl, t2[end]]), "microsim_after_run" => true,
        "microsim" => Dict{String,Any}("iterations" => 5, "seed" => 20240101, "occupational_choice" => true,
            "wage_recalibration" => true, "price_effects" => true, "macro_consistency" => true, "years" => "default"))
end

"Keyword options of microsim() from the settings of a country."
function microsim_options(st)
    m = get(st, "microsim", Dict{String,Any}())
    yrs = get(m, "years", "default")
    (iterations = Int(get(m, "iterations", 5)), seed = Int(get(m, "seed", 20240101)),
        occupational_choice = get(m, "occupational_choice", true) == true, wage_recalibration = get(m, "wage_recalibration", true) == true,
        price_effects = get(m, "price_effects", true) == true, macro_consistency = get(m, "macro_consistency", true) == true,
        years = yrs == "default" || yrs === nothing ? nothing : yrs == "all" ? "all" : [Int(y) for y in yrs],
        dasp = get(m, "dasp", true) == true, dasp_options = get(m, "dasp_options", nothing))
end

"Settings of a country (settings.json merged over the defaults)."
function settings(c::AbstractString)
    d = _default_settings(c)
    f = joinpath(country_dir(c), "settings.json")
    if isfile(f)
        merge!(d, _todict(JSON3.read(read(f, String))))
    end
    d
end

save_settings(c::AbstractString, d) = (open(io -> JSON3.pretty(io, JSON3.write(d)), joinpath(country_dir(c), "settings.json"), "w"); nothing)

const _BASE_SCEN = Dict{String,Any}("name" => "base", "description" => "business as usual", "active" => true, "shocks" => Any[])

"Scenarios of a country (scenarios.json; created with a single 'base' scenario if missing)."
function scenarios(c::AbstractString)
    f = joinpath(country_dir(c), "scenarios.json")
    if !isfile(f)
        v = [deepcopy(_BASE_SCEN)]
        save_scenarios(c, v)
        return v
    end
    v = Dict{String,Any}[_todict(x) for x in JSON3.read(read(f, String))]
    any(s -> get(s, "name", "") == "base", v) || pushfirst!(v, deepcopy(_BASE_SCEN))
    v
end

function save_scenarios(c::AbstractString, v::Vector)
    any(s -> s["name"] == "base", v) || error("scenario 'base' is required")
    open(io -> JSON3.pretty(io, JSON3.write(v)), joinpath(country_dir(c), "scenarios.json"), "w")
    nothing
end

# ------------------------------------------------------------------ calibration cache (per Julia session)
mutable struct CountryBase
    C::NS
    Rref::Run
    infos::Vector{SolveInfo}
    P::NS          # simulation base parameters
    L0::LevStore   # base levels (ref0 after the redefinitions of mod.gms)
    PC::Any        # poverty calibration
    stamp::Float64
end
const _CACHE = Dict{String,CountryBase}()

_datastamp(c) = maximum(mtime(joinpath(datadir(c), f)) for f in readdir(datadir(c)))

"Calibrate (or take from the session cache) country c."
function get_base(c::AbstractString; progress = (m, f) -> nothing, force = false)
    st = _datastamp(c)
    if !force && haskey(_CACHE, c) && _CACHE[c].stamp == st
        return _CACHE[c]
    end
    progress("Reading data of $c", 0.0)
    D = load_data(c)
    C = prepare(D)
    calibrate_params!(C)
    C.sdgmodel && calibrate_sdg!(C)
    Rref, R1, infos = calibrate_model(C; progress = (m, f) -> progress(m, 0.02 + 0.9f))
    P, L0 = base_from_ref0(Rref)
    P.mpcapgov = copy(C.mpcapgov0); P.mtfp = copy(C.mtfp0)
    PC = poverty_calib(C, Rref.L)
    b = CountryBase(C, Rref, infos, P, L0, PC, st)
    _CACHE[c] = b
    b
end

_years_to(C, fy) = [t for t in C.t.els if parse(Int, t) <= fy]

function _write_tables(dir, tabs)
    for (n, df) in tabs
        CSV.write(joinpath(dir, "$(n).csv"), df)
    end
end
_writejson(f, d) = open(io -> JSON3.pretty(io, JSON3.write(d)), f, "w")

"""
    calibrate(c; progress) -> Dict

Base run / calibration (TFP calibrated to the GDP growth targets, then the reference path with fixed TFP);
writes countries/<c>/results/calib/ (tables of the reference path ref0, run.json).
"""
function calibrate(c::AbstractString; progress = (msg, frac) -> nothing)
    t0 = now()
    dir = joinpath(country_dir(c), "results", "calib")
    mkpath(dir)
    d = Dict{String,Any}("run_id" => "calib", "country" => c, "scenarios" => ["base"], "started" => string(t0))
    try
        b = get_base(c; progress = progress, force = true)
        C = b.C
        yrs = C.t.els
        tabs = report_tables("base", b.Rref, yrs, b.infos[end-length(yrs)+1:end], b.PC; gdptarget = true)
        tabs[:solve] = vcat(DataFrame(scenario = "calibration", year = parse.(Int, [i.year for i in b.infos[1:end-length(yrs)]]),
            status = [i.status for i in b.infos[1:end-length(yrs)]], iterations = [i.iterations for i in b.infos[1:end-length(yrs)]],
            residual = [i.residual for i in b.infos[1:end-length(yrs)]], seconds = [i.seconds for i in b.infos[1:end-length(yrs)]]), tabs[:solve])
        _write_tables(dir, tabs)
        nopt = count(i -> i.status == "Optimal", b.infos)
        merge!(d, Dict("years" => [parse(Int, yrs[1]), parse(Int, yrs[end])], "finished" => string(now()), "status" => "OK",
            "message" => "calibration: base-year residual $(@sprintf("%.1e", b.infos[1].residual0)); SAM balancing sumabsdef $(@sprintf("%.1e", C.sumabsdef))",
            "solves" => Dict("total" => length(b.infos), "optimal" => nopt)))
        progress("Calibration finished", 1.0)
    catch e
        merge!(d, Dict("finished" => string(now()), "status" => "FAILED", "message" => sprint(showerror, e), "solves" => Dict("total" => 0, "optimal" => 0)))
        _writejson(joinpath(dir, "run.json"), d)
        rethrow()
    end
    _writejson(joinpath(dir, "run.json"), d)
    d
end

"""
    run(c, scenario_names; final_year, progress) -> run_id

Solve the base and the chosen scenarios year by year; writes countries/<c>/results/<run_id>/.
"""
function run(c::AbstractString, scenario_names::Vector{String}; final_year = nothing, progress = (msg, frac) -> nothing)
    st = settings(c)
    allsc = scenarios(c)
    names = unique(vcat(["base"], scenario_names))
    sel = Dict{String,Any}[]
    for n in names
        i = findfirst(s -> s["name"] == n, allsc)
        i === nothing && error("unknown scenario $n")
        push!(sel, allsc[i])
    end
    rid = Dates.format(now(), "yyyymmdd-HHMMSS")
    dir = joinpath(country_dir(c), "results", rid)
    while isdir(dir)
        sleep(1)
        rid = Dates.format(now(), "yyyymmdd-HHMMSS"); dir = joinpath(country_dir(c), "results", rid)
    end
    mkpath(dir)
    t0 = now()
    d = Dict{String,Any}("run_id" => rid, "country" => c, "scenarios" => names, "started" => string(t0), "finished" => "",
        "status" => "RUNNING", "message" => "", "solves" => Dict("total" => 0, "optimal" => 0))
    _writejson(joinpath(dir, "run.json"), d)
    ntot = 0; nopt = 0
    try
        b = get_base(c; progress = (m, f) -> progress(m, 0.3f))
        C = b.C
        fy = final_year === nothing ? Int(st["final_year"]) : Int(final_year)
        fy = min(fy, parse(Int, last(C.t)))
        yrs = _years_to(C, fy)
        d["years"] = [parse(Int, yrs[1]), fy]
        tabs = Dict{Symbol,DataFrame}()
        rules0 = base_rules(C)
        for (si, s) in enumerate(sel)
            nm = string(s["name"])
            P, rules, sim = apply_shocks(C, b.P, b.L0, rules0, get(s, "shocks", Any[]), fy)
            R = new_run(C, P, b.L0, rules; sim = sim)
            frac0 = 0.3 + 0.7 * (si - 1) / length(sel)
            infos = solve_run!(R, yrs; label = "Scenario $nm:", stop_on_fail = false,
                progress = (m, f) -> progress(m, frac0 + 0.7f / length(sel)))
            ntot += length(infos); nopt += count(i -> i.status == "Optimal", infos)
            solved = [i.year for i in infos if i.status == "Optimal"]
            # years after a failed solve are not reported
            k = findfirst(i -> i.status != "Optimal", infos)
            ry = k === nothing ? yrs : yrs[1:k-1]
            tb = report_tables(nm, R, ry, infos, b.PC)
            for (n, df) in tb
                tabs[n] = haskey(tabs, n) ? vcat(tabs[n], df) : df
            end
        end
        _write_tables(dir, tabs)
        d["status"] = nopt == ntot ? "OK" : "FAILED"
        d["message"] = nopt == ntot ? "all solves optimal" : "$(ntot - nopt) solve(s) failed; results reported up to the year before the first failure"
        if get(st, "microsim_after_run", true) == true
            try
                microsim(c, rid; microsim_options(st)..., progress = (m, f) -> progress("Microsimulation: " * m, 0.99))
                d["microsim"] = "OK"
            catch e
                d["microsim"] = "FAILED: " * sprint(showerror, e)
            end
        end
    catch e
        d["status"] = "FAILED"; d["message"] = sprint(showerror, e)
        d["finished"] = string(now()); d["solves"] = Dict("total" => ntot, "optimal" => nopt)
        _writejson(joinpath(dir, "run.json"), d)
        rethrow()
    end
    d["finished"] = string(now()); d["solves"] = Dict("total" => ntot, "optimal" => nopt)
    _writejson(joinpath(dir, "run.json"), d)
    progress("Run $rid finished", 1.0)
    rid
end

"run.json of every run of country c, newest first."
function runs(c::AbstractString)
    rd = joinpath(country_dir(c), "results")
    isdir(rd) || return Dict{String,Any}[]
    out = Dict{String,Any}[]
    for r in readdir(rd)
        f = joinpath(rd, r, "run.json")
        isfile(f) || continue
        try
            push!(out, _todict(JSON3.read(read(f, String))))
        catch
        end
    end
    sort!(out, by = d -> string(get(d, "started", "")), rev = true)
end

"Result table of a run (:macro, :meso, :gov, :sdg, :education, :poverty, :labour, :solve)."
function results(c::AbstractString, run_id::AbstractString, table::Symbol)
    f = joinpath(country_dir(c), "results", run_id, "$(table).csv")
    isfile(f) || error("no table $table in run $run_id of $c")
    CSV.read(f, DataFrame; stringtype = String)
end
