# Mock of module SDGSIM with exactly the public API of API.md.
# Reads the real country folders (sets, SAM, GDP growth, population, poverty data from the input workbooks),
# writes scenarios.json / settings.json as specified and produces SYNTHETIC but plausible results in the
# documented result format (countries/<c>/results/<run_id>/*.csv + run.json).
# Used by app/run.jl when SDGSIM_MOCK=1 or when src/SDGSIM.jl cannot be loaded.
module SDGSIM

using DataFrames, CSV, JSON3, Dates, Printf, Statistics

include(joinpath(@__DIR__, "workbooks.jl"))
using .SDGWorkbooks: symbol_list, symbol_block, read_sets, sam_matrix, iso_code, workbook_files

const MOCK = true
# Two layouts:
#  shared      ROOT/countries/<Country>/{datasets, scenarios.json, settings.json, results}
#  single      ROOT = the country folder itself: ROOT/{datasets, scenarios.json, settings.json, results, src, app}
#              (packaged copy, or SDGSIM_COUNTRY_DIR set)
const ROOT = normpath(rstrip(get(ENV, "SDGSIM_COUNTRY_DIR", joinpath(@__DIR__, "..")), ['\\', '/']))
single_country() = !isdir(joinpath(ROOT, "countries")) && isdir(joinpath(ROOT, "datasets"))
const PATH_LICENSE = ""

"""Container returned by load_data (mock): sets, SAM and the raw symbol blocks."""
struct SDGData
    country::String
    sets::Dict{String,Vector{String}}
    accounts::Vector{String}
    sam::Matrix{Float64}
    symbols::Dict{String,Any}
end

cdir(c) = single_country() ? ROOT : SDGWorkbooks.country_dir(ROOT, c)

"""Folder of a country (datasets/, scenarios.json, settings.json, results/). Not in API.md; the app uses it when present."""
country_dir(c) = cdir(c)

function countries()
    single_country() && return [last(splitpath(ROOT))]
    d = joinpath(ROOT, "countries")
    isdir(d) || return String[]
    sort(filter(x -> isdir(joinpath(d, x)) && !startswith(x, "."), readdir(d)))
end

const _NAMES = Dict("CotedIvoire" => "Cote d'Ivoire", "DRCongo" => "DR Congo", "CentralAfricanRep" => "Central African Republic")
pretty_name(c) = get(_NAMES, c, replace(c, r"(?<=[a-z])(?=[A-Z])" => " "))

function _base_year(sets)
    t2 = get(sets, "t2", String[])
    isempty(t2) ? 2017 : parse(Int, first(t2))
end
_years(sets) = (t2 = get(sets, "t2", String[]); isempty(t2) ? collect(2017:2040) : parse.(Int, t2))

function _series(c, sym)          # 1-dim parameter year => value
    b = symbol_block(cdir(c), sym)
    d = Dict{Int,Float64}()
    b === nothing && return d
    for r in b["rows"]
        y = tryparse(Int, string(r[1])); (y === nothing || length(r) < 2 || !(r[2] isa Number)) && continue
        d[y] = Float64(r[2])
    end
    d
end

function _row(c, sym, label)      # row `label` of a 2-dim parameter, header => value
    b = symbol_block(cdir(c), sym)
    d = Dict{String,Float64}()
    b === nothing && return d
    for r in b["rows"]
        string(r[1]) == label || continue
        for (k, h) in enumerate(b["header"])
            k > 1 && k <= length(r) && r[k] isa Number && (d[h] = Float64(r[k]))
        end
    end
    d
end

function country_info(c)
    d = cdir(c)
    sets = read_sets(d)
    accs, M, unit = sam_matrix(d)
    yrs = _years(sets)
    gdp = _aggregates(accs, M)[:gdp]
    pop = _row(c, "pop0", "total")
    by = _base_year(sets)
    survey = nothing
    hb = symbol_block(d, "hhsurvey")
    if hb !== nothing && !isempty(hb["rows"])
        survey = "household survey"
    end
    ds = "$(c)$(by)"
    Dict{String,Any}("name" => pretty_name(c), "iso" => iso_code(d), "dataset" => ds, "base_year" => by,
        "years" => yrs, "survey" => survey, "gdp_usd_mn" => round(gdp, digits = 1),
        "population" => round(get(pop, string(by), NaN) * 1000), "n_accounts" => length(accs), "sam_unit" => unit)
end

function load_data(c)
    d = cdir(c)
    accs, M, _ = sam_matrix(d)
    syms = Dict{String,Any}()
    for s in symbol_list(d)
        syms[s["symbol"]] = s
    end
    SDGData(c, read_sets(d), accs, M, syms)
end

function sam(c)
    accs, M, _ = sam_matrix(cdir(c))
    rows = String[]; cols = String[]; vals = Float64[]
    for i in eachindex(accs), j in eachindex(accs)
        M[i, j] == 0 && continue
        push!(rows, accs[i]); push!(cols, accs[j]); push!(vals, M[i, j])
    end
    DataFrame(row = rows, col = cols, value = vals)
end

# ------------------------------------------------------------------ settings / scenarios
function _default_settings(c)
    sets = read_sets(cdir(c))
    yrs = _years(sets)
    rf = parse(Int, first(get(sets, "tminrep", [string(yrs[1])])))
    rl = parse(Int, first(get(sets, "tmaxrep", [string(yrs[end])])))
    Dict{String,Any}("final_year" => yrs[end], "rep_first" => rf, "rep_last" => rl,
        "pov_years" => filter(y -> y <= yrs[end], unique([yrs[1], rl, yrs[end]])),
        "ineq_years" => filter(y -> y <= yrs[end], unique([yrs[1], rl, yrs[end]])))
end

_todict(x) = x isa JSON3.Object ? Dict{String,Any}(string(k) => _todict(v) for (k, v) in pairs(x)) :
             x isa JSON3.Array ? Any[_todict(v) for v in x] : x

function settings(c)
    d = _default_settings(c)
    f = joinpath(cdir(c), "settings.json")
    if isfile(f)
        try
            merge!(d, _todict(JSON3.read(read(f, String))))
        catch e
            @warn "settings.json unreadable" e
        end
    end
    d
end

function save_settings(c, d)
    open(joinpath(cdir(c), "settings.json"), "w") do io
        JSON3.pretty(io, JSON3.write(d))
    end
    nothing
end

function scenarios(c)
    f = joinpath(cdir(c), "scenarios.json")
    if !isfile(f)
        v = [Dict{String,Any}("name" => "base", "description" => "business as usual", "active" => true, "shocks" => Any[])]
        save_scenarios(c, v)
        return v
    end
    v = Dict{String,Any}[_todict(x) for x in JSON3.read(read(f, String))]
    if !any(s -> get(s, "name", "") == "base", v)
        pushfirst!(v, Dict{String,Any}("name" => "base", "description" => "business as usual", "active" => true, "shocks" => Any[]))
    end
    v
end

function save_scenarios(c, v::Vector)
    any(s -> s["name"] == "base", v) || error("scenario 'base' is required")
    open(joinpath(cdir(c), "scenarios.json"), "w") do io
        JSON3.pretty(io, JSON3.write(v))
    end
    nothing
end

# ------------------------------------------------------------------ shock catalogue
_sh(id, label, domain, unit, modes, desc) = Dict{String,Any}("id" => id, "label" => label, "domain" => domain,
    "unit" => unit, "modes" => modes, "description" => desc)

shock_catalog() = [
    _sh("pwm", "World import price", "c", "index", ["pct", "growth"], "World (border) price of imports of the chosen commodities."),
    _sh("pwe", "World export price", "c", "index", ["pct", "growth"], "World (border) price of exports of the chosen commodities."),
    _sh("tfp", "TFP growth", "a", "% per year", ["add", "abs"], "Exogenous total factor productivity growth of the chosen activities (percentage points)."),
    _sh("govspnd_gdp", "Government spending as % of GDP", "gov", "% of GDP", ["abs", "pct", "add"], "GDP share of government spending on the item (consumption, investment, transfers)."),
    _sh("govspnd_grw", "Government spending growth", "gov", "% per year", ["growth", "add"], "Real growth rate of government spending on the item."),
    _sh("taxrate", "Tax rate", "tax", "%", ["abs", "add", "pct"], "Rate of the chosen tax instruments (import tariffs, sales, activity, export and direct taxes)."),
    _sh("trnsfr_row_h", "Remittances (rest of world to households)", "h", "US\$ mn", ["pct", "growth"], "Transfers from the rest of the world to households."),
    _sh("trnsfr_gov_h", "Social transfers (government to households)", "h", "% of GDP", ["abs", "pct", "add"], "Transfers from the government to households."),
    _sh("aid", "Foreign grants to government", "", "% of GDP", ["abs", "pct", "add"], "Foreign grants received by the government."),
    _sh("fborr", "Foreign borrowing by government", "", "% of GDP", ["abs", "add"], "Government foreign borrowing (closure: financing of the deficit)."),
    _sh("qfacgrw", "Factor supply growth", "f", "% per year", ["add", "abs"], "Growth of the supply of the chosen factors (labour types, private capital)."),
    _sh("pop", "Population growth", "", "% per year", ["add", "pct"], "Population growth (all households)."),
    _sh("qe", "Export demand", "c", "index", ["pct", "growth"], "Shift of the export demand for the chosen commodities."),
]

function domain_items(c, domain)
    sets = read_sets(cdir(c))
    domain == "" && return String[]
    domain == "gov" && begin
        cs = get(sets, "c", String[])
        g = filter(x -> occursin(r"^c-(ogov|inf[a-z]+|edu[pst]g|healthg|admn)$", x), cs)
        return vcat(["qgz", "dkgovz"], g, filter(x -> startswith(x, "f-cap") && x != "f-capprv", get(sets, "f", String[])), ["trngovh"])
    end
    domain == "f" && return filter(x -> x != "f-lab", get(sets, "f", String[]))
    return get(sets, domain, String[])
end

# ------------------------------------------------------------------ synthetic model
function _aggregates(accs, M)
    isempty(accs) && return Dict(:gdp => 1000.0, :cons => 700.0, :gov => 150.0, :inv => 200.0, :exp => 250.0, :imp => 300.0)
    ix(p) = findall(a -> p(a), accs)
    A = ix(a -> startswith(a, "a-")); C = ix(a -> startswith(a, "c-")); F = ix(a -> startswith(a, "f-"))
    H = ix(a -> startswith(a, "h-")); G = ix(a -> a == "gov"); R = ix(a -> a == "row")
    I = ix(a -> startswith(a, "inv") || a == "dstk"); T = ix(a -> startswith(a, "tax"))
    s(r, c) = (isempty(r) || isempty(c)) ? 0.0 : sum(M[r, c])
    va = s(F, A) + s(T, A)
    cons = s(C, H); gov = s(C, G); inv = s(C, I); ex = s(C, R); im = s(R, C)
    gdp = max(va, cons + gov + inv + ex - im, 1.0)
    Dict(:gdp => gdp, :cons => max(cons, 0.6gdp), :gov => max(gov, 0.12gdp), :inv => max(inv, 0.15gdp),
         :exp => max(ex, 0.2gdp), :imp => max(im, 0.25gdp))
end

_h(x...) = (hash(x) % 10_000) / 10_000            # deterministic pseudo-random in [0,1)

const EFFECT = Dict("pwm" => -0.04, "pwe" => 0.05, "tfp" => 1.2, "govspnd_gdp" => 0.03, "govspnd_grw" => 0.4,
    "taxrate" => -0.15, "trnsfr_row_h" => 0.01, "trnsfr_gov_h" => 0.2, "aid" => 0.3, "fborr" => 0.15,
    "qfacgrw" => 0.8, "pop" => 0.5, "qe" => 0.03)

"""% deviation of real GDP from base in year y caused by the shocks of a scenario (synthetic)."""
function _effect(shocks, y; key = "gdp")
    e = 0.0
    for s in shocks
        p = string(get(s, "param", "")); v = Float64(get(s, "value", 0.0))
        f = Int(get(s, "from", 0)); t = get(s, "to", nothing); t = t === nothing ? 9999 : Int(t)
        y < f && continue
        mode = string(get(s, "mode", "pct"))
        k = get(EFFECT, p, 0.05)
        yrs_on = min(y, t) - f + 1
        ramp = min(1.0, yrs_on / 4)
        sz = mode in ("growth", "add") ? v * min(yrs_on, 12) / 4 : mode == "abs" ? v / 10 : v
        nitems = length(get(s, "items", Any[])); w = nitems == 0 ? 1.0 : min(1.0, 0.3 + 0.1nitems)
        e += k * sz * ramp * w * (key == "gdp" ? 1.0 : 0.6 + 0.8_h(p, key))
        y > t && (e *= 0.85)  # partial persistence after the end year
    end
    clamp(e, -25.0, 25.0)
end

struct StopRequested <: Exception end

function _write_results(c, dir, scen_list, years; calib = false)
    d = cdir(c)
    sets = read_sets(d)
    accs, M, _ = sam_matrix(d)
    ag = _aggregates(accs, M)
    grw = _series(c, "gdpgrw")
    popd = _row(c, "pop0", "total")
    by = years[1]
    pop0 = get(popd, string(by), 5000.0)
    acts = get(sets, "a", String[]); coms = get(sets, "c", String[]); facs = filter(x -> x != "f-lab", get(sets, "f", String[]))
    hhs = get(sets, "h", String[])
    povb = symbol_block(d, "povdata")
    p0h = Dict{String,Float64}(); ginih = Dict{String,Float64}()
    if povb !== nothing
        hdr = povb["header"]
        ip = findfirst(==("p0"), hdr); ig = findfirst(==("gini"), hdr)
        for r in povb["rows"]
            ip !== nothing && r[ip] isa Number && (p0h[string(r[1])] = r[ip] > 1 ? r[ip] / 100 : r[ip])
            ig !== nothing && r[ig] isa Number && (ginih[string(r[1])] = r[ig] > 1 ? r[ig] / 100 : r[ig])
        end
    end
    sdg0 = Dict("u5mr" => 80.0, "matmr" => 400.0, "watar" => 60.0, "sanar" => 30.0)
    kb = symbol_block(d, "sdgkeyindic")
    if kb !== nothing
        for r in kb["rows"], (k, h) in enumerate(kb["header"])
            (k > 1 && k <= length(r) && r[k] isa Number && string(r[1]) in keys(sdg0) && occursin(string(by), h)) && (sdg0[string(r[1])] = r[k])
        end
    end
    mac = DataFrame(scenario = String[], year = Int[], indicator = String[], value = Float64[])
    mes = DataFrame(scenario = String[], year = Int[], group = String[], item = String[], indicator = String[], value = Float64[])
    gov = DataFrame(scenario = String[], year = Int[], indicator = String[], value = Float64[])
    sdg = DataFrame(scenario = String[], year = Int[], indicator = String[], value = Float64[])
    edu = DataFrame(scenario = String[], year = Int[], cycle = String[], indicator = String[], value = Float64[])
    pov = DataFrame(scenario = String[], year = Int[], household = String[], indicator = String[], value = Float64[])
    lab = DataFrame(scenario = String[], year = Int[], factor = String[], indicator = String[], value = Float64[])
    sol = DataFrame(scenario = String[], year = Int[], status = String[], iterations = Int[], residual = Float64[], seconds = Float64[])
    for sc in scen_list
        nm = string(sc["name"]); shocks = get(sc, "shocks", Any[])
        lvl = 1.0; popl = pop0; prevgdp = ag[:gdp]
        for (ti, y) in enumerate(years)
            g = y == by ? 0.0 : get(grw, y, 0.045)
            lvl *= (1 + g)
            dev = _effect(shocks, y) / 100
            popl = y == by ? pop0 : popl * (1.024 - 0.0004(y - by))
            gdp = ag[:gdp] * lvl * (1 + dev)
            cons = ag[:cons] * lvl * (1 + _effect(shocks, y; key = "cons") / 100)
            govc = ag[:gov] * lvl * (1 + _effect(shocks, y; key = "gov") / 100 * 2)
            inv = ag[:inv] * lvl * (1 + _effect(shocks, y; key = "inv") / 100 * 1.5)
            ex = ag[:exp] * lvl^1.05 * (1 + _effect(shocks, y; key = "exp") / 100)
            im = ag[:imp] * lvl^1.02 * (1 + _effect(shocks, y; key = "imp") / 100)
            push!(mac, (nm, y, "gdp_real", gdp)); push!(mac, (nm, y, "gdp_growth", ti == 1 ? 0.0 : 100(gdp / prevgdp - 1)))
            calib && push!(mac, (nm, y, "gdp_growth_target", 100g))
            push!(mac, (nm, y, "cons_real", cons)); push!(mac, (nm, y, "inv_real", inv)); push!(mac, (nm, y, "gov_cons", govc))
            push!(mac, (nm, y, "exports", ex)); push!(mac, (nm, y, "imports", im))
            push!(mac, (nm, y, "exr_real", 100 * (1 + 0.004(y - by)) * (1 - 0.3dev)))
            push!(mac, (nm, y, "cpi", 100.0))
            push!(mac, (nm, y, "tfp_avg", 100 * (1.008)^(y - by) * (1 + 0.5dev)))
            push!(mac, (nm, y, "unemployment", clamp(8.0 - 0.05(y - by) - 20dev, 1.0, 40.0)))
            push!(mac, (nm, y, "gov_rev_gdp", 18.0 + 0.05(y - by) + 3dev))
            debt = 45.0 + 0.6(y - by) - 30dev + _effect(shocks, y; key = "debt") / 2
            push!(mac, (nm, y, "gov_debt_gdp", debt)); push!(mac, (nm, y, "foreign_debt_gdp", 0.55debt))
            push!(mac, (nm, y, "population", popl))
            push!(mac, (nm, y, "gdp_per_capita", gdp / popl))
            push!(mac, (nm, y, "absorption", cons + govc + inv))
            prevgdp = gdp
            # government
            push!(gov, (nm, y, "revenue_gdp", 18.0 + 0.05(y - by) + 3dev)); push!(gov, (nm, y, "spending_gdp", 22.0 + 4dev))
            push!(gov, (nm, y, "deficit_gdp", 4.0 + dev)); push!(gov, (nm, y, "debt_gdp", debt))
            push!(gov, (nm, y, "consumption", govc)); push!(gov, (nm, y, "investment", 0.35inv))
            # meso
            for a in acts
                w = 0.5 + _h(a); out0 = max(sum(M[findfirst(==(a), accs), :]), ag[:gdp] / max(length(acts), 1) * w)
                q = out0 * lvl^(0.8 + 0.4_h(a, 1)) * (1 + dev * (0.5 + _h(a, nm)))
                push!(mes, (nm, y, "activity", a, "output", q)); push!(mes, (nm, y, "activity", a, "va", 0.45q))
                push!(mes, (nm, y, "activity", a, "employment", q / out0 * 100 * (1 - 0.01(y - by))))
                push!(mes, (nm, y, "activity", a, "price", 100 * (1 + 0.002(y - by) * (_h(a, 2) - 0.5))))
            end
            for cc in coms
                w = 0.3 + _h(cc)
                push!(mes, (nm, y, "commodity", cc, "exports", ag[:exp] / max(length(coms), 1) * w * lvl^1.05 * (1 + dev)))
                push!(mes, (nm, y, "commodity", cc, "imports", ag[:imp] / max(length(coms), 1) * w * lvl * (1 + 0.7dev)))
                push!(mes, (nm, y, "commodity", cc, "price", 100 * (1 + 0.003(y - by) * (_h(cc, 3) - 0.5) - 0.2dev)))
                push!(mes, (nm, y, "commodity", cc, "consumption", ag[:cons] / max(length(coms), 1) * w * lvl * (1 + dev)))
            end
            for f in facs
                push!(mes, (nm, y, "factor", f, "wage", 100 * lvl^0.6 * (1 + 1.2dev * (0.5 + _h(f)))))
                push!(mes, (nm, y, "factor", f, "employment", 100 * lvl^0.4 * (1 + 0.6dev)))
                if startswith(f, "f-lab")
                    push!(lab, (nm, y, f, "employment", 1000 * (0.3 + _h(f)) * lvl^0.4 * (1 + 0.6dev)))
                    push!(lab, (nm, y, f, "unemployment_rate", clamp(9 * (0.5 + _h(f)) - 0.08(y - by) - 25dev, 0.5, 50)))
                    push!(lab, (nm, y, f, "wage", 100 * lvl^0.6 * (1 + dev)))
                end
            end
            for h in vcat(hhs, ["gov", "row"])
                hh = startswith(h, "h-")
                push!(mes, (nm, y, hh ? "household" : "institution", h, "income", ag[:cons] * (hh ? (0.3 + _h(h)) : 0.2) * lvl * (1 + dev)))
                hh && push!(mes, (nm, y, "household", h, "consumption", ag[:cons] * (0.3 + _h(h)) * lvl * (1 + 1.1dev)))
                hh && push!(mes, (nm, y, "household", h, "consumption_pc", ag[:cons] * (0.3 + _h(h)) * lvl * (1 + 1.1dev) / popl * 1000))
            end
            # poverty
            cpc = lvl * (1 + 1.1dev) / (popl / pop0)
            p0tot = 0.0; ginitot = 0.0
            for h in hhs
                p = clamp(get(p0h, h, 0.4) * cpc^(-1.6), 0.005, 0.99); gi = clamp(get(ginih, h, 0.38) * (1 - 0.002(y - by)), 0.2, 0.7)
                push!(pov, (nm, y, h, "p0", 100p)); push!(pov, (nm, y, h, "p1", 100p * 0.35)); push!(pov, (nm, y, h, "gini", gi))
                p0tot += p / max(length(hhs), 1); ginitot += gi / max(length(hhs), 1)
            end
            push!(pov, (nm, y, "total", "p0", 100p0tot)); push!(pov, (nm, y, "total", "gini", ginitot))
            # SDGs
            heal = _effect(filter(s -> occursin(r"health|hlth", join(string.(get(s, "items", Any[])), ",")), shocks), y; key = "sdg") / 100
            wat = _effect(filter(s -> occursin(r"wat|san", join(string.(get(s, "items", Any[])), ",")), shocks), y; key = "sdg") / 100
            push!(sdg, (nm, y, "u5mr", sdg0["u5mr"] * cpc^(-0.6) * (1 - 2heal)))
            push!(sdg, (nm, y, "matmr", sdg0["matmr"] * cpc^(-0.7) * (1 - 2heal)))
            push!(sdg, (nm, y, "watar", min(100.0, sdg0["watar"] * cpc^0.25 * (1 + 2wat))))
            push!(sdg, (nm, y, "sanar", min(100.0, sdg0["sanar"] * cpc^0.35 * (1 + 2wat))))
            push!(sdg, (nm, y, "p0", 100p0tot))
            edp = _effect(filter(s -> occursin("edu", join(string.(get(s, "items", Any[])), ",")), shocks), y; key = "edu") / 100
            for (cy, b0) in (("primary", 85.0), ("secondary", 45.0), ("tertiary", 10.0))
                push!(edu, (nm, y, cy, "gross_enrolment", min(120.0, b0 * cpc^0.2 * (1 + 2edp))))
                push!(edu, (nm, y, cy, "completion_rate", min(100.0, 0.8b0 * cpc^0.25 * (1 + 2edp))))
                push!(edu, (nm, y, cy, "graduates", popl * b0 / 2000 * (1 + edp)))
            end
            push!(sol, (nm, y, "Optimal", 8 + Int(round(10_h(nm, y))), 1e-9 * (1 + _h(y, nm)), 0.05 + 0.2_h(nm, y, 1)))
        end
    end
    for (n, df) in (("macro", mac), ("meso", mes), ("gov", gov), ("sdg", sdg), ("education", edu), ("poverty", pov),
                    ("labour", lab), ("solve", sol))
        CSV.write(joinpath(dir, "$n.csv"), df)
    end
end

function _run_json(dir, d)
    open(joinpath(dir, "run.json"), "w") do io
        JSON3.pretty(io, JSON3.write(d))
    end
end

function calibrate(c; progress = (msg, frac) -> nothing)
    st = settings(c)
    by = country_info(c)["base_year"]
    yrs = collect(by:Int(st["final_year"]))
    dir = joinpath(cdir(c), "results", "calib"); mkpath(dir)
    t0 = now()
    progress("Calibration of $c: reading data", 0.0)
    sleep(0.3)
    progress("Base-year SAM check: max imbalance 0.000000", 0.05)
    for (i, y) in enumerate(yrs)
        progress("Calibration solve $y (TFP to GDP target)", 0.05 + 0.85i / length(yrs))
        sleep(0.08)
    end
    base = [Dict{String,Any}("name" => "base", "shocks" => Any[])]
    _write_results(c, dir, base, yrs; calib = true)
    d = Dict{String,Any}("run_id" => "calib", "country" => c, "scenarios" => ["base"], "years" => [yrs[1], yrs[end]],
        "started" => string(t0), "finished" => string(now()), "status" => "OK", "message" => "mock calibration (synthetic)",
        "solves" => Dict("total" => length(yrs), "optimal" => length(yrs)), "settings" => st, "mock" => true)
    _run_json(dir, d)
    progress("Calibration finished", 1.0)
    d
end

function run(c, scenario_names::Vector{String}; final_year = nothing, progress = (msg, frac) -> nothing)
    st = settings(c)
    by = country_info(c)["base_year"]
    fy = final_year === nothing ? Int(st["final_year"]) : Int(final_year)
    yrs = collect(by:fy)
    allsc = scenarios(c)
    names = unique(vcat(["base"], scenario_names))
    sel = [s for s in allsc if s["name"] in names]
    rid = Dates.format(now(), "yyyymmdd-HHMMSS")
    dir = joinpath(cdir(c), "results", rid)
    while isdir(dir)
        sleep(1); rid = Dates.format(now(), "yyyymmdd-HHMMSS"); dir = joinpath(cdir(c), "results", rid)
    end
    mkpath(dir)
    t0 = now()
    d = Dict{String,Any}("run_id" => rid, "country" => c, "scenarios" => [s["name"] for s in sel], "years" => [yrs[1], yrs[end]],
        "started" => string(t0), "finished" => "", "status" => "RUNNING", "message" => "", "solves" => Dict("total" => 0, "optimal" => 0),
        "mock" => true)
    _run_json(dir, d)
    n = length(sel) * length(yrs); k = 0
    try
        for s in sel, y in yrs
            k += 1
            progress("Scenario $(s["name"]): solving $y", k / (n + 1))
            sleep(0.04)
        end
        _write_results(c, dir, sel, yrs)
        d["status"] = "OK"; d["message"] = "mock run (synthetic results)"
    catch e
        d["status"] = "FAILED"; d["message"] = sprint(showerror, e)
        d["finished"] = string(now()); _run_json(dir, d)
        rethrow()
    end
    d["finished"] = string(now()); d["solves"] = Dict("total" => n, "optimal" => n)
    _run_json(dir, d)
    progress("Run $rid finished", 1.0)
    rid
end

function runs(c)
    rd = joinpath(cdir(c), "results")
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

function results(c, run_id, table::Symbol)
    f = joinpath(cdir(c), "results", run_id, "$(table).csv")
    isfile(f) || error("no table $table in run $run_id")
    CSV.read(f, DataFrame; stringtype = String)
end

const _IND = Dict(
    :macro => [("gdp_real", "Real GDP", "base-year mn", "GDP"), ("gdp_growth", "Real GDP growth", "%", "GDP"),
        ("gdp_growth_target", "GDP growth target (calibration)", "%", "GDP"),
        ("gdp_per_capita", "GDP per capita", "base-year mn / '000 persons", "GDP"),
        ("cons_real", "Household consumption", "base-year mn", "Demand"), ("inv_real", "Investment", "base-year mn", "Demand"),
        ("gov_cons", "Government consumption", "base-year mn", "Demand"), ("absorption", "Absorption", "base-year mn", "Demand"),
        ("exports", "Exports", "base-year mn", "Trade"), ("imports", "Imports", "base-year mn", "Trade"),
        ("exr_real", "Real exchange rate", "index", "Prices"), ("cpi", "Consumer price index", "index", "Prices"),
        ("tfp_avg", "Average TFP", "index", "Productivity"), ("unemployment", "Unemployment rate", "%", "Labour"),
        ("gov_rev_gdp", "Government revenue", "% of GDP", "Government"), ("gov_debt_gdp", "Government debt", "% of GDP", "Government"),
        ("foreign_debt_gdp", "Foreign debt", "% of GDP", "Government"), ("population", "Population", "'000", "Population")],
    :meso => [("output", "Output", "base-year mn", "activity"), ("va", "Value added", "base-year mn", "activity"),
        ("employment", "Employment", "index", "activity"), ("price", "Price", "index", "activity"),
        ("exports", "Exports", "base-year mn", "commodity"), ("imports", "Imports", "base-year mn", "commodity"),
        ("consumption", "Consumption", "base-year mn", "commodity"), ("wage", "Wage", "index", "factor"),
        ("income", "Income", "base-year mn", "household"), ("consumption_pc", "Consumption per capita", "base-year '000", "household")],
    :gov => [("revenue_gdp", "Revenue", "% of GDP", "Government"), ("spending_gdp", "Spending", "% of GDP", "Government"),
        ("deficit_gdp", "Deficit", "% of GDP", "Government"), ("debt_gdp", "Debt", "% of GDP", "Government"),
        ("consumption", "Consumption", "base-year mn", "Government"), ("investment", "Investment", "base-year mn", "Government")],
    :sdg => [("u5mr", "Under-five mortality", "per 1000 births", "SDG 3"), ("matmr", "Maternal mortality", "per 100000 births", "SDG 3"),
        ("watar", "Access to drinking water", "% of population", "SDG 6"), ("sanar", "Access to sanitation", "% of population", "SDG 6"),
        ("p0", "Poverty headcount", "%", "SDG 1")],
    :education => [("gross_enrolment", "Gross enrolment rate", "%", "SDG 4"), ("completion_rate", "Completion rate", "%", "SDG 4"),
        ("graduates", "Graduates", "'000", "SDG 4")],
    :poverty => [("p0", "Poverty headcount", "%", "Poverty"), ("p1", "Poverty gap", "%", "Poverty"), ("gini", "Gini coefficient", "index", "Inequality")],
    :labour => [("employment", "Employment", "'000", "Labour"), ("unemployment_rate", "Unemployment rate", "%", "Labour"), ("wage", "Wage", "index", "Labour")],
    :solve => [("status", "Solve status", "", "Solve"), ("iterations", "Iterations", "", "Solve"), ("residual", "Residual", "", "Solve")])

function indicators(table)
    v = get(_IND, Symbol(table), Tuple{String,String,String,String}[])
    DataFrame(indicator = first.(v), label = getindex.(v, 2), unit = getindex.(v, 3), group = getindex.(v, 4))
end

end # module
