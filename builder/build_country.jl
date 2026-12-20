# Builds the SDGSIM/MAMS dataset of one African country (base year 2017).  Port of build_country.py.
#   * GTAP 11b SAM (gtap_sam.jl)                         -> SAM (US$ million, 2017)
#   * GTAP parameters ESBD, ESBV, INCP, SUBP             -> trade / production elasticities, LES fallback elasticities
#   * WDI (data/wdi/wdi_long.csv, download_wdi.jl)       -> population, labour, growth, fiscal, education, health, WASH
#   * household surveys (data/surveys/<iso>-*.csv)       -> LES elasticities, Frisch, poverty, Gini, rural/urban consumption
# Output: <out>/<iso>-general-data.xlsx, <iso>-sdg-data.xlsx, <iso>-build-log.txt (assumptions in RED / in the log).

using Printf

const BASE = 2017
const YEARS = collect(BASE:2050)
const T11 = collect(1991:2050)
const GOV = ["ogov", "inftrns", "infwat", "infagr", "infenr", "edupg", "edusg", "edutg", "healthg"]

pys(x) = x === nothing ? "None" : string(x)          # Python "%s"
truthy(x) = x !== nothing && x != 0                  # Python "if x:"

# ----------------------------------------------------------------------------- WDI
const _WDI = Ref{Any}(nothing)
"""iso3 => indicator => year => value (data/wdi/wdi_long.csv)"""
function wdi_all()
    if _WDI[] === nothing
        df = CSV.read(joinpath(DATA, "wdi", "wdi_long.csv"), DataFrame; types=Dict(:iso3 => String, :indicator_code => String,
                                                                                  :year => Int, :value => Float64))
        d = Dict{String,Dict{String,Dict{Int,Float64}}}()
        for r in eachrow(df)
            get!(get!(d, r.iso3, Dict{String,Dict{Int,Float64}}()), r.indicator_code, Dict{Int,Float64}())[r.year] = r.value
        end
        _WDI[] = d
    end
    return _WDI[]
end

mutable struct Ctx
    g::String
    iso::String
    name::String
    pfx::String
    w::Dict{String,Dict{Int,Float64}}
    assump::Vector{Tuple{String,String}}
    notes::Vector{String}
    survey::Any
    drop_va::Float64
    lt_cap::Float64
    t2end::Int
    # set during the build
    gdp::Float64
    rur_share_pop::Float64
    rur::Float64
    pov::Any
    pov_src::String
    pov_red::Bool
    povyear::Int
    frisch::Any
    frisch_src::String
    les_src::String
    p0_nat::Float64
    pop17::Float64
    frisch_np::Bool
    Ctx(g) = begin
        iso, name = COUNTRY[g]
        c = new(g, iso, name, lowercase(iso), get(wdi_all(), iso, Dict{String,Dict{Int,Float64}}()),
                Tuple{String,String}[], String[], nothing, 5e-4, 7.0, 2040)
        c.survey = load_survey(c.pfx)
        c
    end
end

series(ctx::Ctx, code) = get(ctx.w, code, Dict{Int,Float64}())

"""value of the year nearest to `year` (ties: the later year) within maxgap, else (default, nothing)"""
function near(ctx::Ctx, code, year=BASE, maxgap=5, default=nothing)
    ser = series(ctx, code)
    isempty(ser) && return default, nothing
    best = first(sort!(collect(keys(ser)); by=y -> (abs(y - year), -y)))
    abs(best - year) <= maxgap && return ser[best], best
    return default, nothing
end

A!(ctx::Ctx, topic, text) = push!(ctx.assump, (topic, text))

function load_survey(pfx)
    p = joinpath(DATA, "surveys", "$pfx-survey-summary.csv")
    q = joinpath(DATA, "surveys", "$pfx-les-parameters.csv")
    if isfile(p) && isfile(q)
        try
            s, l = CSV.read(p, DataFrame), CSV.read(q, DataFrame)
            if issubset(["rural", "urban"], Set(string.(s.area))) && nrow(l) >= 8
                return Dict("summary" => s, "les" => l)
            end
        catch
        end
    end
    return nothing
end
srow(s::DataFrame, area) = s[findfirst(==(area), string.(s.area)), :]

# ----------------------------------------------------------------------------- GTAP parameters
const _GPAR = Dict{String,DataFrame}()
function gpar(name)
    get!(_GPAR, name) do
        d = CSV.read(joinpath(DATA, "gtap", "default", name * ".csv"), DataFrame; types=[String, String, Float64])
        rename!(d, [:k, :reg, :v])
    end
end
function gpardict(name, reg)
    d = gpar(name)
    out = Dict{String,Float64}()
    for r in eachrow(d)
        r.reg == reg && (out[r.k] = r.v)
    end
    return out
end

"""sum by key in sorted key order (pandas groupby(...).sum())"""
function groupsum(keys_, vals)
    d = Dict{String,Float64}()
    for (k, v) in zip(keys_, vals)
        d[k] = get(d, k, 0.0) + v
    end
    return d
end

wavg(x, w) = sum(x .* w) / sum(w)

"""value-weighted Armington (ESBD) and VA substitution (ESBV) elasticities by aggregated sector"""
function gtap_elas(ctx::Ctx)
    esbd, esbv = gpardict("ESBD", ctx.g), gpardict("ESBV", ctx.g)
    k = gsam(ctx.g)
    im = startswith.(k.r, "m_")
    imp = groupsum([x[3:end] for x in k.r[im]], k.v[im])
    iv = in.(k.r, Ref(Set(["Land", "NatRes", "UnSkLab", "SkLab", "Capital"]))) .& startswith.(k.c, "a_")
    va = groupsum([x[3:end] for x in k.c[iv]], k.v[iv])
    sq, pe = Dict{String,Float64}(), Dict{String,Float64}()
    for (s, _, _, gs) in AGG
        gl = split(gs)
        wq = [max(get(imp, x, 0.0), 1e-9) for x in gl]
        sq[s] = wavg([get(esbd, x, 2.0) for x in gl], wq)
        wv = [max(get(va, x, 0.0), 1e-9) for x in gl]
        pe[s] = wavg([get(esbv, x, 0.5) for x in gl], wv)
    end
    return sq, pe
end

"""Income elasticities implied by the GTAP CDE demand system (INCPAR e, SUBPAR b) at the 2017 budget shares:
eta_i = [e_i (1 - a_i) + sum_k s_k e_k a_k] / sum_k s_k e_k + a_i - sum_k s_k a_k,  a = 1 - b"""
function cde_income_elasticities(ctx::Ctx)
    e, b = gpardict("INCP", ctx.g), gpardict("SUBP", ctx.g)
    k = gsam(ctx.g)
    sel = (k.c .== "PRIV") .& occursin.(r"^[dm]_", k.r)
    cons = groupsum([x[3:end] for x in k.r[sel]], k.v[sel])
    idx = sort!([i for (i, v) in cons if v > 0])
    tot = sum(cons[i] for i in idx)
    s = Dict(i => cons[i] / tot for i in idx)
    E = psum(s[i] * get(e, i, 1.0) for i in idx)
    a = Dict(i => 1 - get(b, i, 0.5) for i in idx)
    SA = psum(s[i] * a[i] for i in idx)
    SEA = psum(s[i] * get(e, i, 1.0) * a[i] for i in idx)
    out, wt = Dict{String,Float64}(), Dict{String,Float64}()
    for i in idx
        eta = (get(e, i, 1.0) * (1 - a[i]) + SEA) / E + a[i] - SA
        sc = G2S[i]
        out[sc] = get(out, sc, 0.0) + cons[i] * eta
        wt[sc] = get(wt, sc, 0.0) + cons[i]
    end
    return Dict(sc => out[sc] / wt[sc] for sc in keys(out) if wt[sc] > 0)
end

# ----------------------------------------------------------------------------- SAM
function build_sam(ctx::Ctx)
    N0, info = raw_sam(ctx.g)
    for k in sort!([k for (k, v) in N0 if k[2] == "INV" && v < 0])
        pop!(N0, k)
        A!(ctx, "Investment", "negative investment demand $(k[1]) set to zero (GTAP stock changes)")
    end
    N0 = clean_and_balance(N0)
    tot0 = psum(v for ((r, c), v) in N0 if startswith(r, "f-"))
    drop = String[]
    for a in sort!(unique([c for (r, c) in keys(N0) if startswith(c, "a-")]))
        va = psum(v for ((r, c), v) in N0 if c == a && startswith(r, "f-"))
        out = psum(v for ((r, c), v) in N0 if r == a)
        (va <= ctx.drop_va * tot0 || out <= 1e-4 * tot0) && push!(drop, a)
    end
    for a in drop
        for (r, c) in collect(keys(N0))
            if r == a
                N0[("row", c)] = get(N0, ("row", c), 0.0) + pop!(N0, (r, c))
            elseif c == a
                pop!(N0, (r, c))
            end
        end
        A!(ctx, "Sectors", @sprintf("%s dropped (value added below %.2f%% of GDP in GTAP); its supply is imported", a, 100 * ctx.drop_va))
    end
    for c in sort!(unique([r for (r, cc) in keys(N0) if startswith(r, "c-")]))
        X = psum(v for ((r, cc), v) in N0 if cc == c && startswith(r, "a-"))
        E = get(N0, (c, "row"), 0.0)
        tx = get(N0, ("tax-exp", c), 0.0)
        if E - tx > 0.98 * X
            d = E - tx - 0.98 * X
            M = get(N0, ("row", c), 0.0)
            d = M > 0 ? min(d, M) : 0.0
            # (> 1e-9, not > 0: an activity balanced to +-1e-14 output must not trigger this; with the opposite sign
            #  of that rounding noise the Python code would have stopped with a KeyError)
            if d > 1e-9
                N0[(c, "row")] -= d
                N0[("row", c)] -= d
                A!(ctx, "Re-exports", @sprintf("%s: exports reduced by %.1f US\$ mn (re-exports netted against imports)", c, d))
                push!(drop, c)
            end
        end
    end
    isempty(drop) || (N0 = clean_and_balance(N0; rel=0))
    N = copy(N0)
    add(r, c, v) = (abs(v) > 1e-12 && acc!(N, (r, c), v); nothing)
    gdp0 = psum(v for ((r, c), v) in N if startswith(r, "f-")) + psum(v for ((r, c), v) in N if r in ("tax-com", "tax-imp", "tax-act"))
    ctx.gdp = gdp0
    push!(ctx.notes, @sprintf("GTAP 11b SAM %s: GDP at market prices %.0f US\$ million (2017), %d cells", ctx.g, gdp0, length(N0)))
    sectors = [s for (s, _, _, _) in AGG]
    # ---- 1. split government sectors (admn, educ, heal)
    ed_sh = [near(ctx, c, BASE, 6)[1] for c in ("SE.XPD.PRIM.ZS", "SE.XPD.SECO.ZS", "SE.XPD.TERT.ZS")]
    local eshare
    if all(x -> x !== nothing && x > 0, ed_sh)
        t = ed_sh[1] + ed_sh[2] + ed_sh[3]
        eshare = ["edupg" => ed_sh[1] / t, "edusg" => ed_sh[2] / t, "edutg" => ed_sh[3] / t]
        push!(ctx.notes, "government education split from WDI SE.XPD.PRIM/SECO/TERT.ZS: " *
                         join([@sprintf("%s %.3f", k, v) for (k, v) in eshare], ", "))
    else
        eshare = ["edupg" => 0.45, "edusg" => 0.35, "edutg" => 0.20]
        A!(ctx, "Education split", "government education spending by level 0.45/0.35/0.20 (no WDI data)")
    end
    ashare = ["inftrns" => 0.10, "infwat" => 0.03, "infagr" => 0.05, "infenr" => 0.04]
    push!(ashare, "ogov" => 1 - psum(last.(ashare)))
    A!(ctx, "Government services by function", "public administration (GTAP osg) bought by government split into transport " *
       "0.10, water 0.03, agriculture 0.05, energy 0.04 and other government 0.78 (no functional budget data)")
    parts = Dict("educ" => eshare, "heal" => ["healthg" => 1.0], "admn" => ashare)
    privmap = ["admn" => "osrv", "educ" => "edung", "heal" => "healthng"]
    for s in ("admn", "educ", "heal")
        a, c = "a-" * s, "c-" * s
        X = get(N, (a, c), 0.0)
        G = get(N, (c, "gov"), 0.0)
        X <= 0 && continue
        E = get(N, (c, "row"), 0.0) - get(N, ("tax-exp", c), 0.0)
        gov_out = max(min(G, X * 0.999, X - E / 0.85), 0.0)
        sg = gov_out / X
        col = [(r, v) for ((r, cc), v) in N if cc == a]
        labs = [(r, v) for (r, v) in col if r in ("f-labn", "f-labsk")]
        labtot = psum(v for (r, v) in labs)
        mix = labtot != 0 ? [(f, v / labtot) for (f, v) in labs] : [("f-labn", 0.5), ("f-labsk", 0.5)]
        va_other = psum(v for (r, v) in col if r in ("f-capprv", "f-land", "tax-act"))
        for (part, sh) in parts[s]
            ga, gc = "a-" * part, "c-" * part
            w = sg * sh
            for (r, v) in col
                startswith(r, "c-") && add(r, ga, w * v)
            end
            for (f, m) in mix
                add(f, ga, w * (labtot + va_other) * m)
            end
            add(ga, gc, w * X)
            add(gc, "gov", w * X)
        end
        for (r, v) in col
            N[(r, a)] = v * (1 - sg)
        end
        N[(a, c)] = X * (1 - sg)
        N[(c, "gov")] = G - gov_out
        push!(ctx.notes, @sprintf("split %s: government share of output %.3f", s, sg))
    end
    govout(p) = get(N, ("a-" * p, "c-" * p), 0.0)
    function shift(src, dst, amt)
        Xs = govout(src)
        (Xs <= 0 || amt <= 0) && return 0.0
        f = min(amt / Xs, 0.6)
        for (r, c) in collect(keys(N))
            if c == "a-" * src
                v = N[(r, c)] * f
                N[(r, c)] -= v
                add(r, "a-" * dst, v)
            end
        end
        v = Xs * f
        N[("a-" * src, "c-" * src)] -= v
        add("a-" * dst, "c-" * dst, v)
        N[("c-" * src, "gov")] -= v
        add("c-" * dst, "gov", v)
        return v
    end
    for (code, prts, lab) in (("SH.XPD.GHED.GD.ZS", ["healthg" => 1.0], "health"), ("SE.XPD.TOTL.GD.ZS", eshare, "education"))
        r_, y_ = near(ctx, code, BASE, 5)
        truthy(r_) || continue
        tgt = 0.5 * r_ / 100 * gdp0
        cur = psum(govout(p) for (p, _) in prts)
        if cur < tgt
            moved = psum(shift("ogov", p, (tgt - cur) * sh) for (p, sh) in prts)
            A!(ctx, "Government services", @sprintf("government %s services raised from %.1f%% to %.1f%% of GDP (half of WDI %s %s %.1f%%), moved from other government services (GTAP books part of public %s spending under public administration)",
                                                   lab, 100 * cur / gdp0, 100 * (cur + moved) / gdp0, code, pys(y_), r_, lab))
        end
    end
    for (s, p) in privmap
        for (old, new) in (("a-" * s, "a-" * p), ("c-" * s, "c-" * p))
            for (r, c) in collect(keys(N))
                if r == old || c == old
                    v = pop!(N, (r, c))
                    add(r == old ? new : r, c == old ? new : c, v)
                end
            end
        end
    end
    filter!(kv -> abs(kv[2]) >= 1e-9, N)
    # ---- 2. skilled labour -> f-labs / f-labt
    tert55 = Set(vcat(["a-" * p for p in GOV], ["a-edung", "a-healthng", "a-finc", "a-comm", "a-busi"]))
    tert(c) = c in tert55 ? 0.55 : 0.30
    for (r, c) in collect(keys(N))
        if r == "f-labsk"
            v = pop!(N, (r, c))
            add("f-labt", c, v * tert(c))
            add("f-labs", c, v * (1 - tert(c)))
        end
    end
    pop!(N, ("HH", "f-labsk"), nothing)
    for a in sort!(unique([c for (r, c) in keys(N) if startswith(c, "a-")]))
        lab = psum(get(N, (f, a), 0.0) for f in ("f-labn", "f-labs", "f-labt"))
        oth = [(f, get(N, (f, a), 0.0)) for f in ("f-capprv", "f-land") if get(N, (f, a), 0.0) > 0]
        so = psum(v for (f, v) in oth)
        va = lab + so
        if va > 0 && lab < 0.05 * va && !isempty(oth)
            x = 0.05 * va - lab
            for (f, v) in oth
                N[(f, a)] -= x * v / so
            end
            add("f-labn", a, x)
            A!(ctx, "Labour", "$a has (almost) no labour payments in GTAP: labour set to 5% of value added")
        end
    end
    for a in sort!(unique([c for (r, c) in keys(N) if startswith(c, "a-") && !(c[3:end] in GOV)]))
        cap = get(N, ("f-capprv", a), 0.0)
        oth = [(f, get(N, (f, a), 0.0)) for f in ("f-land", "f-labn", "f-labs", "f-labt") if get(N, (f, a), 0.0) > 0]
        so = psum(v for (f, v) in oth)
        va = cap + so
        if va > 0 && cap < 0.05 * va && !isempty(oth)
            x = 0.05 * va - cap
            for (f, v) in oth
                N[(f, a)] -= x * v / so
            end
            add("f-capprv", a, x)
            A!(ctx, "Capital", "$a has (almost) no capital payments in GTAP: capital set to 5% of value added")
        end
    end
    rt, ct = totals(N)
    for (accn, payee) in vcat([(f, "HH") for f in ("f-labn", "f-labs", "f-labt", "f-capprv", "f-land")],
                              [(t, "gov") for t in ("tax-com", "tax-imp", "tax-act", "tax-exp")])
        any(r == accn for (r, c) in keys(N)) || continue
        others = psum(v for ((r, c), v) in N if c == accn && r != payee)
        N[(payee, accn)] = tget(rt, accn) - others
    end
    rt, ct = totals(N)
    for inst in ("HH", "gov")
        add("SAV", inst, tget(rt, inst) - tget(ct, inst))
    end
    rt, ct = totals(N)
    add("INV", "SAV", tget(rt, "SAV") - tget(ct, "SAV"))
    A!(ctx, "Labour by education", "GTAP skilled labour split into f-labs (secondary) and f-labt (tertiary): tertiary share 0.55 " *
       "in government, education, health, finance, communication and business services, 0.30 elsewhere; GTAP unskilled " *
       "labour = f-labn (no or primary education)")
    # ---- 3. remittances, budget grants, social transfers, tax revenue
    rem, ry = near(ctx, "BX.TRF.PWKR.CD.DT", BASE, 3)
    rem = (truthy(rem) ? rem : 0.0) / 1e6
    rem = min(rem, 0.15 * gdp0)
    oda, oy = near(ctx, "DT.ODA.ODAT.CD", BASE, 3)
    grant = max(truthy(oda) ? oda : 0.0, 0.0) / 1e6 * 0.30
    grant = min(grant, 0.05 * gdp0)
    soc = 0.01 * gdp0
    A!(ctx, "Transfers", @sprintf("remittances = WDI BX.TRF.PWKR.CD.DT %s (%.0f US\$ mn); budget grants = 30%% of net ODA (WDI DT.ODA.ODAT.CD %s) = %.0f; government transfers to households = 1%% of GDP (%.0f) - illustrative",
                                  pys(ry), rem, pys(oy), grant, soc))
    add("HH", "row", rem); add("SAV", "HH", rem); add("SAV", "row", -rem)
    add("gov", "row", grant); add("SAV", "gov", grant); add("SAV", "row", -grant)
    add("HH", "gov", soc); add("SAV", "gov", -soc); add("SAV", "HH", soc)
    taxes = psum(v for ((r, c), v) in N if r == "gov" && startswith(c, "tax-"))
    trat, ty = near(ctx, "GC.TAX.TOTL.GD.ZS", BASE, 4)
    top = 0.0
    if truthy(trat)
        top = max(0.0, trat / 100 * gdp0 - taxes)
        push!(ctx.notes, @sprintf("tax revenue GTAP %.1f%% of GDP; WDI GC.TAX.TOTL.GD.ZS %s %.1f%%", 100 * taxes / gdp0, pys(ty), trat))
    else
        A!(ctx, "Direct taxes", "no WDI tax revenue data: GTAP taxes kept")
    end
    if top > 0
        add("tax-dir", "HH", top); add("gov", "tax-dir", top); add("SAV", "HH", -top); add("SAV", "gov", top)
        A!(ctx, "Direct taxes", @sprintf("household direct taxes raised by %.0f US\$ mn (%.1f%% of GDP) so that total tax revenue matches WDI (GTAP covers few income taxes)",
                                         top, 100 * top / gdp0))
    end
    rt, ct = totals(N)
    hhinc = tget(rt, "HH")
    hhsav = get(N, ("SAV", "HH"), 0.0)
    if hhsav < 0.05 * hhinc
        x = 0.05 * hhinc - hhsav
        add("HH", "row", x); add("SAV", "HH", x); add("SAV", "row", -x)
        A!(ctx, "Transfers", @sprintf("household savings below 5%% of income: additional private transfers from abroad of %.0f US\$ mn (%.1f%% of GDP) instead of foreign savings",
                                      x, 100 * x / gdp0))
    end
    govsav = get(N, ("SAV", "gov"), 0.0)
    if govsav < 0.01 * gdp0
        x = 0.01 * gdp0 - govsav
        add("gov", "row", x); add("SAV", "gov", x); add("SAV", "row", -x)
        A!(ctx, "Transfers", @sprintf("government savings below 1%% of GDP: additional budget support from abroad of %.0f US\$ mn (%.1f%% of GDP) instead of foreign savings",
                                      x, 100 * x / gdp0))
    end
    # ---- 4. households: rural / urban
    hh_split!(ctx, N, add)
    # ---- 5. capital accounts
    hsav = Dict(h => popk!(N, ("SAV", h)) for h in ("h-rur", "h-urb"))
    govsav = popk!(N, ("SAV", "gov"))
    rowsav = popk!(N, ("SAV", "row"))
    pop!(N, ("INV", "SAV"), nothing)
    invcol = [(r, v) for ((r, c), v) in N if c == "INV"]
    invtot = psum(v for (r, v) in invcol)
    for (r, _) in invcol
        pop!(N, (r, "INV"))
    end
    pshare = 0.25
    G0 = pshare * invtot
    F_row = max(0.10 * G0, min(0.4 * max(rowsav, 0), G0 - govsav))
    D_dom = max(0.02 * invtot, G0 - govsav - F_row)
    G_inv = govsav + F_row + D_dom
    if G_inv > 0.6 * invtot
        x = G_inv - 0.6 * invtot
        sh = ["h-rur" => ctx.rur_share_pop, "h-urb" => 1 - ctx.rur_share_pop]
        for (h, s_) in sh
            add(h, "gov", x * s_)
            hsav[h] += x * s_
        end
        govsav -= x
        G_inv = 0.6 * invtot
        A!(ctx, "Government investment", @sprintf("government savings exceed 60%% of total investment: %.0f US\$ mn (%.1f%% of GDP) transferred to households instead",
                                                  x, 100 * x / gdp0))
    end
    A!(ctx, "Government investment", @sprintf("public investment = %.0f%% of total investment (%.0f US\$ mn, %.1f%% of GDP), financed by government savings %.0f, foreign project loans %.0f and domestic borrowing %.0f",
                                              100 * G_inv / invtot, G_inv, 100 * G_inv / gdp0, govsav, F_row, D_dom))
    gshare = ["inftrns" => 0.38, "infenr" => 0.14, "infwat" => 0.07, "infagr" => 0.06, "healthg" => 0.07,
              "edupg" => 0.06, "edusg" => 0.05, "edutg" => 0.03, "ogov" => 0.14]
    A!(ctx, "Public investment by function", "shares: " * join([@sprintf("%s %.2f", k, v) for (k, v) in gshare], ", ") *
       " (typical African public investment programmes; replace with the country's capital budget)")
    for (r, v) in invcol
        for (k, sh) in gshare
            add(r, "inv-" * k, v * G_inv / invtot * sh)
        end
        add(r, "inv-prv", v * (1 - G_inv / invtot))
    end
    add("cap-gov", "gov", govsav)
    add("cap-gov", "cap-row", F_row)
    add("cap-gov", "cap-ngov", D_dom)
    for (k, sh) in gshare
        add("inv-" * k, "cap-gov", G_inv * sh)
    end
    add("cap-row", "row", rowsav)
    add("cap-ngov", "cap-row", rowsav - F_row)
    for h in ("h-rur", "h-urb")
        add("cap-ngov", h, hsav[h])
    end
    add("inv-prv", "cap-ngov", invtot - G_inv)
    # ---- 6. exports at most 90% of domestic output
    changed = false
    for c in sort!(unique([r for (r, cc) in keys(N) if startswith(r, "c-")]))
        X = psum(v for ((r, cc), v) in N if cc == c && startswith(r, "a-"))
        E = get(N, (c, "row"), 0.0)
        tx = get(N, ("tax-exp", c), 0.0)
        if (E != 0 || tx != 0) && (X <= 0 || E - tx <= 1e-6 * max(X, 1.0))
            pop!(N, (c, "row"), nothing)
            pop!(N, ("tax-exp", c), nothing)
            changed = true
            A!(ctx, "Exports", "$c: exports without domestic output removed")
            continue
        end
        if E > 0 && E - tx > 0.90 * X
            d = E - tx - 0.90 * X
            d = min(d, E)
            N[(c, "row")] = E - d
            M = get(N, ("row", c), 0.0)
            dm = min(d, M)
            dm > 0 && (N[("row", c)] = M - dm)
            changed = true
            A!(ctx, "Exports", @sprintf("%s: exports reduced by %.1f US\$ mn to 90%% of domestic output", c, d))
        end
    end
    if changed
        filter!(kv -> abs(kv[2]) >= 1e-9, N)
        N = clean_and_balance(N; rel=0)
    end
    # ---- 7. check
    filter!(kv -> abs(kv[2]) >= 1e-9, N)
    imb = imbalance(N)
    gap = isempty(imb) ? 0.0 : maximum(abs, values(imb))
    nacc = length(union(Set(r for (r, c) in keys(N)), Set(c for (r, c) in keys(N))))
    push!(ctx.notes, @sprintf("SDGSIM SAM: %d accounts, %d cells, max imbalance %.6f", nacc, length(N), gap))
    gap > 1e-4 * gdp0 && error("SAM not balanced: $(first(sort(collect(imb); by=x -> -abs(x[2])), 6))")
    priv = [s for s in sectors if !(s in ("admn", "educ", "heal")) && haskey(N, ("a-" * s, "c-" * s))]
    return N, priv
end

function hh_split!(ctx::Ctx, N, add)
    rur, ry = near(ctx, "SP.RUR.TOTL.ZS", BASE, 2, 50.0)
    rur /= 100
    ctx.rur_share_pop = rur
    sv = ctx.survey
    local ratio, fs, src
    if sv !== nothing
        sm = sv["summary"]
        ratio = Float64(srow(sm, "urban").pc_consumption_usd / srow(sm, "rural").pc_consumption_usd)
        les = sv["les"]
        fs = Dict(a => Float64(les[findfirst((string.(les.area) .== a) .& (string.(les.group) .== "food")), :budget_share])
                  for a in ("rural", "urban"))
        sname = "survey" in names(sm) ? string(sm.survey[1]) : "?"
        syear = "year" in names(sm) ? string(sm.year[1]) : "?"
        src = "survey $sname $syear"
    else
        ratio = 2.0
        fs = Dict("rural" => 0.60, "urban" => 0.45)
        src = "assumption"
        A!(ctx, "Rural / urban households", "urban per-capita consumption = 2.0 x rural; food budget shares 0.60 rural, " *
           "0.45 urban (no household survey)")
    end
    ratio = min(max(ratio, 1.1), 4.0)
    thC = rur / (rur + (1 - rur) * ratio)
    push!(ctx.notes, @sprintf("households: rural population share %.3f (WDI %s); urban/rural per-capita consumption %.2f (%s); rural share of consumption %.3f",
                              rur, pys(ry), ratio, src, thC))
    food = Set(["c-cere", "c-vegf", "c-ocrp", "c-lvst", "c-fish", "c-food"])
    consl = sort!([(r, v) for ((r, c), v) in N if c == "HH" && startswith(r, "c-")])
    cons = Dict(consl)
    C = psum(v for (r, v) in consl)
    Cfood = psum(v for (r, v) in consl if r in food)
    seed = Dict{String,Vector{Float64}}()
    for (r, v) in consl
        fr = r in food ? fs["rural"] / max(Cfood / C, 1e-6) : (1 - fs["rural"]) / max(1 - Cfood / C, 1e-6)
        fu = r in food ? fs["urban"] / max(Cfood / C, 1e-6) : (1 - fs["urban"]) / max(1 - Cfood / C, 1e-6)
        seed[r] = [v * thC * fr, v * (1 - thC) * fu]
    end
    rs_ = first.(consl)
    tgt = [thC * C, (1 - thC) * C]
    for it in 1:200
        for r in rs_
            s = seed[r][1] + seed[r][2]
            abs(s) > 1e-12 && (seed[r] = [x * cons[r] / s for x in seed[r]])
        end
        for j in 1:2
            s = psum(seed[r][j] for r in rs_)
            sc = tgt[j] / s
            for r in rs_
                seed[r][j] *= sc
            end
        end
    end
    facs = ("f-labn", "f-labs", "f-labt", "f-capprv", "f-land")
    fac = Dict(f => popk!(N, ("HH", f)) for f in facs)
    Y = psum(fac[f] for f in facs)
    other = Dict(c => popk!(N, ("HH", c)) for c in ("gov", "row"))
    tax = popk!(N, ("tax-dir", "HH"))
    sav = popk!(N, ("SAV", "HH"))
    for r in rs_
        pop!(N, (r, "HH"))
    end
    rs = Dict("f-land" => 0.90, "f-labn" => min(0.95, rur * 1.10), "f-labs" => 0.25, "f-labt" => 0.10)
    s_avg = sav / (Y + (other["gov"] + other["row"]))
    target = (thC * C + 0.2 * tax) / (1 - s_avg)
    rem_r = target - psum(fac[f] * rs[f] for f in ("f-land", "f-labn", "f-labs", "f-labt")) - other["row"] * 0.4 - other["gov"] * rur
    kr = fac["f-capprv"] > 0 ? rem_r / fac["f-capprv"] : 0.3
    kr = min(max(kr, 0.05), 0.80)
    rs["f-capprv"] = kr
    A!(ctx, "Rural / urban households", @sprintf("factor income shares of rural households: land 0.90, unskilled labour %.2f, secondary labour 0.25, tertiary labour 0.10, capital %.2f (capital share solved so that both groups save the same share of income); remittances 40%% rural; direct taxes 20%% rural",
                                                 rs["f-labn"], kr))
    (kr == 0.05 || kr == 0.80) && push!(ctx.notes, @sprintf("NOTE capital share of rural households at its bound (%.2f): savings rates differ by group", kr))
    inc = Dict("h-rur" => 0.0, "h-urb" => 0.0)
    for f in facs
        v = fac[f]
        add("h-rur", f, v * rs[f])
        add("h-urb", f, v * (1 - rs[f]))
        inc["h-rur"] += v * rs[f]
        inc["h-urb"] += v * (1 - rs[f])
    end
    for c in ("gov", "row")
        v = other[c]
        sh = c == "row" ? 0.4 : rur
        add("h-rur", c, v * sh)
        add("h-urb", c, v * (1 - sh))
        inc["h-rur"] += v * sh
        inc["h-urb"] += v * (1 - sh)
    end
    for (j, h) in enumerate(("h-rur", "h-urb"))
        for r in rs_
            add(r, h, seed[r][j])
        end
        th = h == "h-rur" ? 0.2 : 0.8
        add("tax-dir", h, tax * th)
        cs = psum(seed[r][j] for r in rs_)
        s = inc[h] - tax * th - cs
        add("SAV", h, s)
        push!(ctx.notes, @sprintf("%s: income %.0f, consumption %.0f, savings %.0f (%.1f%% of income)", h, inc[h], cs, s, 100 * s / inc[h]))
        s < 0 && push!(ctx.notes, "WARNING $h savings negative")
    end
end

"""rural share, poverty, Gini, Frisch and the source texts used by the workbooks"""
function household_params!(ctx::Ctx, N)
    rur, _ = near(ctx, "SP.RUR.TOTL.ZS", BASE, 2, 50.0)
    ctx.rur = rur / 100
    sv = ctx.survey
    pop = near(ctx, "SP.POP.TOTL", BASE, 1)[1] / 1000
    cons = Dict(h => psum(v for ((r, c), v) in N if c == h && startswith(r, "c-")) for h in ("h-rur", "h-urb"))
    pc = ["h-rur" => cons["h-rur"] * 1e6 / (pop * 1000 * ctx.rur), "h-urb" => cons["h-urb"] * 1e6 / (pop * 1000 * (1 - ctx.rur))]
    if sv !== nothing
        sm = sv["summary"]
        sname = @sprintf("%s %s", "survey" in names(sm) ? string(sm.survey[1]) : "survey", "year" in names(sm) ? string(sm.year[1]) : "")
        yr = "year" in names(sm) ? parse(Int, first(string(sm.year[1]), 4)) : 2018
        ctx.pov = ["h-rur" => Dict{String,Any}("p0" => Float64(srow(sm, "rural").poverty_p0), "gini" => Float64(srow(sm, "rural").gini), "obs" => Int(srow(sm, "rural").obs)),
                   "h-urb" => Dict{String,Any}("p0" => Float64(srow(sm, "urban").poverty_p0), "gini" => Float64(srow(sm, "urban").gini), "obs" => Int(srow(sm, "urban").obs))]
        ctx.pov_src, ctx.pov_red = "$sname microdata (national poverty line), rural / urban", false
        ctx.povyear = min(max(yr, BASE), 2030)
        ctx.frisch = ["h-rur" => Float64(srow(sm, "rural").frisch), "h-urb" => Float64(srow(sm, "urban").frisch)]
        ctx.frisch_np = false
        ctx.frisch_src = "$sname per-capita consumption, Lluch-Powell-Williams: -36*cpc^-0.36"
        ctx.les_src = "$sname Working-Leser Engel curves by group (food, health+education, housing, durables, other) mapped to commodities"
    else
        nat, ny = near(ctx, "SI.POV.NAHC", BASE, 8)
        local src
        if nat === nothing
            nat, ny = near(ctx, "SI.POV.DDAY", BASE, 8, 35.0)
            src = "WDI SI.POV.DDAY (US\$2.15 a day) $(pys(ny))"
        else
            src = "WDI SI.POV.NAHC (national line) $(pys(ny))"
        end
        nat /= 100
        pr = min(nat * 1.3, 0.95)
        pu = max((nat - ctx.rur * pr) / (1 - ctx.rur), 0.02)
        gi, gy = near(ctx, "SI.POV.GINI", BASE, 10, 40.0)
        gi /= 100
        ctx.pov = ["h-rur" => Dict{String,Any}("p0" => pr, "gini" => gi * 0.9), "h-urb" => Dict{String,Any}("p0" => pu, "gini" => gi)]
        ctx.pov_src = "$src; rural = 1.3 x national, urban residual; Gini WDI SI.POV.GINI $(pys(gy)) (rural 0.9 x) - replace with survey values"
        ctx.pov_red = true
        ctx.povyear = BASE
        A!(ctx, "Poverty", "no household survey: " * ctx.pov_src)
        ctx.frisch = [h => -36 * max(v, 50) ^ (-0.36) for (h, v) in pc]
        ctx.frisch_np = true
        ctx.frisch_src = "Lluch-Powell-Williams -36*cpc^-0.36 with per-capita consumption from the SAM (US\$)"
        ctx.les_src = "GTAP 11b CDE demand system (INCPAR, SUBPAR) income elasticities at 2017 budget shares; rural non-food " *
                      "+5% (no household survey)"
    end
    pd = Dict(ctx.pov)
    ctx.p0_nat = ctx.rur * pd["h-rur"]["p0"] + (1 - ctx.rur) * pd["h-urb"]["p0"]
end

"""Builds one country into outdir (default countries/<Country>/datasets). Returns the context."""
function build(gcode::AbstractString; robust::Bool=false, short::Bool=false, outdir=nothing)
    empty!(WB_LOG)
    ctx = Ctx(gcode)
    if robust
        ctx.drop_va, ctx.lt_cap = 3e-3, 5.0
        A!(ctx, "Robust build", "second attempt: sectors below 0.3% of GDP dropped and long-run growth capped at 5% " *
           "(the first build did not solve over the whole period)")
    end
    if short
        ctx.t2end = 2035
        A!(ctx, "Simulation period", "the model is solved 2017-2035 (it did not solve up to 2040 with this dataset); " *
           "use Simulation years to try a later final year after improving the data")
    end
    out = outdir === nothing ? joinpath(ROOT, "countries", ctx.name, "datasets") : outdir
    mkpath(out)
    N, priv = build_sam(ctx)
    household_params!(ctx, N)
    Wg, ac = build_general(ctx, N, priv)
    Ws, labels = build_sdg(ctx, ac)
    acset = Wg.syms["ac"]
    years = Set(string(y) for y in T11)
    for x in sort!(collect(labels))
        if !haskey(acset, (x,)) && !(x in years) && x != "dummy"
            add!(acset, x)
        end
    end
    haskey(acset, ("dummy",)) || add!(acset, "dummy")
    write_wb(Wg, joinpath(out, "$(ctx.pfx)-general-data.xlsx"))
    write_wb(Ws, joinpath(out, "$(ctx.pfx)-sdg-data.xlsx"))
    io = IOBuffer()
    print(io, "$(ctx.name) SDGSIM dataset (base year 2017) - build log\n\n", join(ctx.notes, "\n"),
          "\n\nASSUMPTIONS (shown in red in the workbooks)\n")
    for (k, v) in ctx.assump
        print(io, "- $k: $v\n")
    end
    txt = replace(String(take!(io)), "\n" => "\r\n")        # the Python logs were written in text mode on Windows
    write(joinpath(out, "$(ctx.pfx)-build-log.txt"), txt)
    return ctx
end
