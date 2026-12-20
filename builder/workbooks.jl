# SDGSIM input workbooks of an African country (general and SDG data).  Port of workbooks.py.
# Symbols, records, red flags and the order of everything are identical to the Python builder (the model reads them).

# Labels of the SDGSIM global set 'ac' of the Sierra Leone dataset (non-SAM model labels).  The Python builder read them
# with gdxdump from SDGSIM-SierraLeone/datasets/SierraLeone2017/sln-general-data.gdx (symbol ac); copied here.
const SL_AC_LABELS = split("""
a-bank a-bean a-bvtb a-cass a-catt a-chem a-comm a-cons a-csrv a-expc a-feed a-fish a-fore a-frui a-fuel a-furn a-hotl
a-ipot a-mach a-maiz a-mato a-meat a-mine a-ocer a-oils a-oliv a-oman a-osrv a-poul a-prfd a-prfi a-prgr a-real a-rice
a-spot a-text a-trad a-tran a-util a-vege a-wood a-edung a-healthng a-ogov a-inftrns a-infwat a-edupg a-edusg a-edutg
a-healthg c-bank c-bean c-bvtb c-cass c-catt c-chem c-comm c-cons c-csrv c-expc c-feed c-fish c-fore c-frui c-fuel c-furn
c-hotl c-ipot c-mach c-maiz c-mato c-meat c-mine c-ocer c-oils c-oliv c-oman c-osrv c-poul c-prfd c-prfi c-prgr c-real
c-rice c-spot c-text c-trad c-tran c-util c-vege c-wood c-edung c-healthng c-ogov c-inftrns c-infwat c-edupg c-edusg
c-edutg c-healthg f-labn f-labs f-labt f-lab f-capprv f-capogov f-capinftrns f-capinfwat f-capedupg f-capedusg f-capedutg
f-caphealthg f-land h-rur h-urb gov row tax-com tax-imp tax-dir marg-d cap-ngov cap-gov cap-row inv-prv inv-ogov
inv-inftrns inv-infwat inv-edupg inv-edusg inv-edutg inv-healthg dstk total ngov hhd ageg1 agelabent agelab agep ages aget
ageplast ageslast agetlast trngovgov subcomz trrowgov trgovrow trgovngov ndfgov nffgov trngovrow trfacrow nffngov fdiz
dkngov mps tins uerat cpi approach welfareindex p0 gini group numobs tfplagtrd shrdkgov prodelasva prodelasva2 grwexpeclag
gdppcdol exr00dol netprfrat sam qlab sigmat sigmaq marg-m marg-e prmngr u5mr matmr watar sanar dummy qhpc edu-qual
wage-prem goal baseyr 1990 neting1 prom grdcont rep dropout grdexit grd1 grd2 grd3 grd4 grd5 grd6 0-4 5-9 10-14 15-19
20-24 25-29 30-34 35-39 40-44 45-49 50-54 55-59 60-64 65-69 70-74 75-79 80-84 85-89 90-94 95-99 100+ fac rf sub
""")

ordunique(v) = (seen = Set{String}(); [x for x in v if !(x in seen) && (push!(seen, x); true)])

function build_general(ctx::Ctx, N, priv)
    W = WB("general", "$(ctx.name) 2017")
    agr = [s for s in priv if get(SCLASS, s, "") == "agr"]
    ind = [s for s in priv if get(SCLASS, s, "") in ("min", "man", "util", "cons")]
    man = [s for s in priv if get(SCLASS, s, "") == "man"]
    mins = [s for s in priv if get(SCLASS, s, "") == "min"]
    sern = [s for s in priv if !(s in agr) && !(s in ind)]
    privx = [s for s in vcat(priv, ["edung", "healthng"]) if haskey(N, ("a-" * s, "c-" * s))]
    sern = vcat([s for s in sern if s in privx], [s for s in ("edung", "healthng") if s in privx])
    gov = [g for g in GOV if haskey(N, ("a-" * g, "c-" * g))]
    A = vcat(["a-" * s for s in privx], ["a-" * g for g in gov])
    Cset = union(Set(r for (r, c) in keys(N) if startswith(r, "c-")), Set(c for (r, c) in keys(N) if startswith(c, "c-")))
    Cprod = ["c-" * a[3:end] for a in A]
    C = vcat(Cprod, sort!([x for x in Cset if !(x in Cprod)]))
    F_lab = ["f-labn", "f-labs", "f-labt"]
    F_gcap = ["f-cap" * g for g in gov]
    F = vcat(F_lab, ["f-lab", "f-capprv"], F_gcap, ["f-land"])
    INV = vcat(["inv-prv"], ["inv-" * g for g in gov])
    extra = ["total", "ngov", "hhd", "ageg1", "agelabent", "agelab", "agep", "ages", "aget", "ageplast", "ageslast", "agetlast",
             "trngovgov", "subcomz", "trrowgov", "trgovrow", "trgovngov", "ndfgov", "nffgov", "trngovrow", "trfacrow", "nffngov",
             "fdiz", "dkngov", "mps", "tins", "uerat", "cpi", "approach", "welfareindex", "p0", "gini", "group", "numobs",
             "tfplagtrd", "shrdkgov", "prodelasva", "prodelasva2", "grwexpeclag", "gdppcdol", "exr00dol", "netprfrat", "sam", "qlab",
             "sigmat", "sigmaq", "marg-m", "marg-e", "gov", "row",
             "prmngr", "u5mr", "matmr", "watar", "sanar", "dummy", "qhpc", "edu-qual", "wage-prem", "goal", "baseyr", "1990",
             "neting1", "prom", "grdcont", "rep", "dropout", "grdexit", "grd1", "grd2", "grd3", "grd4", "grd5", "grd6"]
    ac = ordunique(vcat(A, C, F, ["h-rur", "h-urb", "gov", "row", "tax-com", "tax-imp", "tax-act", "tax-exp", "tax-dir", "marg-d",
                                  "cap-ngov", "cap-gov", "cap-row"], INV, ["dstk"], extra))
    accs = sort!(collect(union(Set(r for (r, c) in keys(N)), Set(c for (r, c) in keys(N)))))
    acset = Set(ac)
    for a in accs
        a in acset || (push!(ac, a); push!(acset, a))
    end
    for x in SL_AC_LABELS
        x = String(x)
        if !(x in acset) && !any(p -> startswith(x, p), ("a-", "c-", "f-lab-", "f-cap", "inv-"))
            push!(ac, x); push!(acset, x)
        end
    end
    # ---- time sets
    s = sym!(W, "t11", "set", ["t11"], "all years (incl. years before the simulation period)", "model template")
    foreach(y -> add!(s, string(y)), T11)
    s = sym!(W, "t1", "set", ["t11"], "all potential years for model simulations", "model template")
    foreach(y -> add!(s, string(y)), YEARS)
    s = sym!(W, "t2", "set", ["t1"], "auxiliary time set identical to t as defined initially", "model template")
    foreach(y -> add!(s, string(y)), BASE:ctx.t2end)
    s = sym!(W, "tminrep", "set", ["t1"], "first year in standard reports", "set to 2022 (assumption)", true)
    add!(s, "2022")
    s = sym!(W, "tmaxrep", "set", ["t1"], "last year in standard reports", "set to 2030 (assumption)", true)
    add!(s, "2030")
    s = sym!(W, "tpovdata", "set", ["t1"], "year of the poverty data", "survey / WDI")
    add!(s, string(ctx.povyear))
    s = sym!(W, "ac", "set", ["*"], "global set: SAM accounts and model labels", "GTAP 11b SAM restructured + SDGSIM labels")
    foreach(a -> add!(s, a), ac)

    function sset(name, items, desc, dom="ac", src="GTAP 11b SAM restructured")
        s = sym!(W, name, "set", [dom], desc, src)
        foreach(x -> add!(s, x), items)
        return s
    end
    sset("a", A, "activities")
    sset("aprv", ["a-" * x for x in privx], "private activities")
    sset("aagr", ["a-" * x for x in agr], "agricultural activities (report set)", "a")
    sset("aind", ["a-" * x for x in ind], "industrial activities (report set)", "a")
    sset("aindmin", ["a-" * x for x in mins], "mining (report set)", "a")
    sset("aindman", ["a-" * x for x in man], "manufacturing (report set)", "a")
    sset("asernongov", ["a-" * x for x in sern], "non-government services (report set)", "a")
    sset("c", C, "commodities")
    sset("cagr", [c for c in C if c[3:end] in agr], "agricultural commodities (report set)", "c")
    sset("cind", [c for c in C if c[3:end] in ind], "industrial commodities (report set)", "c")
    sset("cindmin", [c for c in C if c[3:end] in mins], "mining commodities (report set)", "c")
    sset("cindman", [c for c in C if c[3:end] in man], "manufactured commodities (report set)", "c")
    sset("csernongov", [c for c in C if c[3:end] in sern], "non-government services (report set)", "c")
    sset("f", F, "factors")
    sset("flab", vcat(F_lab, ["f-lab"]), "labour (by highest education cycle completed) and the labour aggregate", "f")
    sset("fcap", vcat(["f-capprv"], F_gcap), "capital", "f")
    sset("fcapgov", F_gcap, "government capital", "f")
    sset("fcapgovinf2", F_gcap, "government capital (infrastructure-type treatment)", "f")
    sset("ins", ["h-rur", "h-urb", "gov", "row"], "institutions")
    sset("h", ["h-rur", "h-urb"], "households (rural / urban)", "ins")
    sset("hrur", ["h-rur"], "rural households", "h")
    sset("insgov", ["gov"], "government", "ins")
    sset("insngov", ["ngov"], "non-government (aggregate)", "ac")
    sset("insrow", ["row"], "rest of the world", "ins")
    sset("tacd", String[], "domestic trade and transport margins (none: GTAP values at purchaser prices)", "ac")
    taxes = [t for t in ("tax-com", "tax-imp", "tax-act", "tax-exp", "tax-dir") if any(r == t for (r, c) in keys(N))]
    sset("tax", taxes, "tax accounts")
    sset("taximp", ["tax-imp"], "import tariffs", "tax")
    sset("taxcom", ["tax-com"], "sales taxes on commodities", "tax")
    sset("taxact", [t for t in taxes if t == "tax-act"], "taxes on production and factor use", "tax")
    sset("taxexp", [t for t in taxes if t == "tax-exp"], "export taxes (GTAP)", "tax")
    sset("capins", ["cap-ngov", "cap-gov", "cap-row"], "capital accounts of institutions")
    for (nm, dom, d) in (("ced", "c", "commodities with export demand elasticity"), ("cencet", "c", "commodities not in CET"),
                         ("ghg", "ac", "greenhouse gases"), ("insngo", "ins", "non-government organisations"),
                         ("intdomrow", "ac", "interest payments"), ("tace", "ac", "export margins"), ("tacm", "ac", "import margins"),
                         ("taxva", "tax", "value-added taxes on factors"),
                         ("taxvac", "tax", "VAT on commodities"), ("subcom", "ac", "commodity subsidies"),
                         ("capfin", "ac", "financial capital accounts"), ("fcapgovinf", "f", "government infrastructure capital (special)"))
        sset(nm, String[], d * " (none in this dataset)", dom)
    end
    sset("hpovcpi", ["h-rur"], "household whose CPI determines changes in the poverty line", "h")
    sym!(W, "mhpov", "set", ["ac", "ac"], "household aggregation for poverty reports (none)", "-")
    sset("inv", INV, "investment by capital type")
    sset("dstk", ["dstk"], "stock change")
    s = sym!(W, "mfcapinv", "set", ["ac", "ac"], "capital stock -> investment account", "SDGSIM convention")
    add!(s, ("f-capprv", "inv-prv"))
    for g in gov
        add!(s, ("f-cap" * g, "inv-" * g))
    end
    s = sym!(W, "mactinv", "set", ["ac", "ac"], "activity -> investment account (capital used)", "SDGSIM convention")
    for a in A
        g = a[3:end]
        add!(s, (a, g in gov ? "inv-" * g : "inv-prv"))
    end
    s = sym!(W, "mfacnest", "set", ["ac", "ac"], "labour types nested in the labour aggregate", "SDGSIM convention")
    foreach(f -> add!(s, (f, "f-lab")), F_lab)
    sym!(W, "mapaggreg", "set", ["ac", "ac"], "aggregation of accounts (none)", "-")
    # ---- SAM
    s = sym!(W, "sam", "par", ["ac", "ac"], "Social accounting matrix 2017 in SDGSIM format (US\$ million)",
             "GTAP 11b (2017) SAM of $(ctx.name) restructured: government services by function, labour by education, rural/urban " *
             "households, capital account by institution and investment type, transfers from WDI")
    used = union(Set(r for (r, c) in keys(N)), Set(c for (r, c) in keys(N)))
    order = [x for x in ac if x in used]
    for r in order, c in order
        haskey(N, (r, c)) && add!(s, (r, c), npround(N[(r, c)], 6))
    end
    red_rows = union(Set("inv-" * g for g in gov), Set(["cap-gov", "cap-row", "h-rur", "h-urb"]))
    for k in s.keys
        (k[1] in red_rows || k[2] in red_rows) && push!(s.red, k)
    end
    # ---- growth, closures, rules
    g = series(ctx, "NY.GDP.MKTP.KD.ZG")
    hist = [g[y] for y in 2010:2019 if haskey(g, y)]
    lt = min(max(isempty(hist) ? 4.5 : pysum_c(hist) / length(hist), 2.0), ctx.lt_cap)
    s = sym!(W, "gdpgrw", "par", ["t1"], "real GDP growth at factor cost (%/100)",
             @sprintf("WDI NY.GDP.MKTP.KD.ZG 2018-2024; later years assumption %.1f%% (2010-19 average, bounded 2-%.0f%%)", lt, ctx.lt_cap))
    for y in BASE+1:2040
        if haskey(g, y) && y <= 2024
            v = min(max(g[y], -3.0), 12.0)
            add!(s, string(y), pyround(v / 100, 5); red=(v != g[y]))
            v != g[y] && A!(ctx, "GDP growth", @sprintf("%d: WDI growth %.1f%% bounded to %.1f%% (the TFP calibration cannot follow large one-year shocks)", y, g[y], v))
        else
            add!(s, string(y), pyround(lt / 100, 5); red=true)
        end
    end
    s = sym!(W, "tfp010", "par", ["a", "t1"], "TFP index in the base year", "model convention")
    foreach(a -> add!(s, (a, string(BASE)), 1), A)
    s = sym!(W, "tfpelastrd0", "par", ["a", "t1"], "elasticity of TFP with respect to trade", "template default", true)
    foreach(a -> add!(s, (a, string(BASE)), 0.001), A)
    s = sym!(W, "mtfp0", "par", ["a", "f"], "TFP depends on public capital (value = relative strength)",
             "SDGSIM convention: other government, transport and energy capital raise TFP in all private activities; " *
             "agricultural public capital in agriculture only (assumption)")
    for a in ["a-" * x for x in privx]
        for fg in ("f-capogov", "f-capinftrns", "f-capinfenr")
            fg in F_gcap && add!(s, (a, fg), 1; red=(fg == "f-capinfenr"))
        end
        (a[3:end] in agr && "f-capinfagr" in F_gcap) && add!(s, (a, "f-capinfagr"), 1; red=true)
    end
    for (nm, v, d) in (("govclos0", 1, "government closure (1 = domestic taxes scaled)"), ("siclos0", 5, "savings-investment closure"),
                       ("rowclos0", 1, "rest-of-world closure (flexible exchange rate)"))
        s = sym!(W, nm, "par", ["t1"], d, "template default", true)
        add!(s, string(BASE), v)
    end
    s = sym!(W, "govspndrule0", "par", ["ac", "t1"], "government spending rules (2 = share of GDP)", "template default", true)
    for g_ in gov
        add!(s, ("c-" * g_, string(BASE)), 2)
        add!(s, ("f-cap" * g_, string(BASE)), 2)
    end
    for c in C
        (!(c[3:end] in gov) && abs(get(N, (c, "gov"), 0.0)) > 0) && add!(s, (c, string(BASE)), 2)
    end
    foreach(x -> add!(s, (x, string(BASE)), 2), ("trngovgov", "subcomz", "trrowgov"))
    s = sym!(W, "govrecrule0", "par", ["ac", "t1"], "government receipt rules (2 = share of GDP)", "template default", true)
    for (x, v) in vcat([(t, 2) for t in taxes], [("trgovrow", 2), ("trgovngov", 1), ("ndfgov", 2), ("nffgov", 2)])
        add!(s, (x, string(BASE)), v)
    end
    s = sym!(W, "ngovpayrule0", "par", ["ac", "t1"], "non-government payment rules", "template default", true)
    foreach(x -> add!(s, (x, string(BASE)), 2), ("trngovrow", "trfacrow", "nffngov", "fdiz", "dkngov"))
    s = sym!(W, "facclos0", "par", ["f", "t1"], "factor market closures (2 = endogenous unemployment, 1 = full employment)",
             "template default", true)
    foreach(f -> add!(s, (f, string(BASE)), 2), F_lab)
    foreach(f -> add!(s, (f, string(BASE)), 1), ("f-capprv", "f-land"))
    s = sym!(W, "govinv0", "par", ["f", "t11"], "government investment by capital type in the years before the base year (US\$ mn)",
             "2017 = SAM public investment by function; earlier years back-cast at 5.5% real growth", true)
    for g_ in gov
        v17 = psum(v for ((r, c), v) in N if r == "inv-" * g_)
        for y in 2013:2017
            add!(s, ("f-cap" * g_, string(y)), npround(v17 / 1.055^(2017 - y), 4))
        end
    end
    s = sym!(W, "govsergrw", "par", ["c"], "real growth of government services (reference path)", "template default", true)
    foreach(g_ -> add!(s, "c-" * g_, 0.055), gov)
    s = sym!(W, "deprcap", "par", ["f", "t1"], "depreciation rates", "template default", true)
    add!(s, ("f-capprv", string(BASE)), 0.045)
    foreach(g_ -> add!(s, ("f-cap" * g_, string(BASE)), 0.035), gov)
    # ---- population
    grp = Dict{Int,Dict{Int,Float64}}()
    for lo in 0:5:75
        code = @sprintf("SP.POP.%02d%02d", lo, lo + 4)
        fe, ma = series(ctx, code * ".FE"), series(ctx, code * ".MA")
        grp[lo] = Dict(y => (get(fe, y, 0) + get(ma, y, 0)) / 1000 for y in union(keys(fe), keys(ma)))
    end
    tot = Dict(y => v / 1000 for (y, v) in series(ctx, "SP.POP.TOTL"))
    last = maximum(keys(tot))
    function proj(d, y)
        haskey(d, y) && return d[y]
        ys = sort!(collect(keys(d)))
        g5 = (d[ys[end]] / d[ys[end-5]])^0.2 - 1
        v = d[ys[end]]
        for yy in ys[end]+1:y
            v *= 1 + max(g5 - 0.0004 * (yy - ys[end]), 0.003)
        end
        return v
    end
    rshare = ctx.rur
    s = sym!(W, "pop0", "par", ["ac", "t11"], "population ('000) by household, age cohort and total",
             "WDI SP.POP.TOTL and 5-year age groups (2017-$last); projections (red) continue recent growth, slowing 0.04 pp a " *
             "year; single-year cohorts = 5-year groups / 5; rural/urban split WDI SP.RUR.TOTL.ZS 2017")
    for y in YEARS
        g5(lo) = proj(grp[lo], y)
        red = y > last
        T = proj(tot, y)
        ys = string(y)
        add!(s, ("total", ys), pyround(T, 3); red=red)
        add!(s, ("agelab", ys), pyround(pysum_c(g5(lo) for lo in 15:5:60), 3); red=red)
        add!(s, ("ageg1", ys), pyround(g5(5) / 5, 3); red=red)
        add!(s, ("agep", ys), pyround(g5(5) * 4 / 5 + g5(10) * 2 / 5, 3); red=red)
        add!(s, ("ageplast", ys), pyround(g5(10) / 5, 3); red=red)
        add!(s, ("ages", ys), pyround(g5(10) * 3 / 5 + g5(15) * 3 / 5, 3); red=red)
        add!(s, ("ageslast", ys), pyround(g5(15) / 5, 3); red=red)
        add!(s, ("aget", ys), pyround(g5(15) * 2 / 5 + g5(20) * 2 / 5, 3); red=red)
        add!(s, ("agetlast", ys), pyround(g5(20) / 5, 3); red=red)
        add!(s, ("agelabent", ys), pyround(g5(15) / 5, 3); red=red)
        if y == BASE
            add!(s, ("h-rur", ys), pyround(T * rshare, 3))
            add!(s, ("h-urb", ys), pyround(T * (1 - rshare), 3))
        end
    end
    ctx.pop17 = proj(tot, BASE)
    # ---- labour
    lf, _ = near(ctx, "SL.TLF.TOTL.IN", BASE, 3)
    uer, _ = near(ctx, "SL.UEM.TOTL.ZS", BASE, 3, 5.0)
    wbill = Dict(f => psum(v for ((r, c), v) in N if r == f && startswith(c, "a-")) for f in F_lab)
    rel = Dict("f-labn" => 1.0, "f-labs" => 2.5, "f-labt" => 5.0)
    persons = Dict(f => wbill[f] / rel[f] for f in F_lab)
    pt = psum(persons[f] for f in F_lab)
    ue = ["f-labn" => max(uer / 100 * 0.8, 0.02), "f-labs" => max(uer / 100 * 1.3, 0.03), "f-labt" => max(uer / 100 * 1.1, 0.03)]
    ued = Dict(ue)
    emp = Dict(f => lf / 1000 * persons[f] / pt * (1 - ued[f]) for f in F_lab)
    A!(ctx, "Labour by education", @sprintf("employment by type from GTAP wage bills with relative wages 1 / 2.5 / 5 (none-primary / secondary / tertiary) and the WDI labour force %.0f thousand; unemployment rates from WDI SL.UEM.TOTL.ZS %.1f%% scaled 0.8 / 1.3 / 1.1 by type",
                                            lf / 1000, uer))
    s = sym!(W, "qfbase0", "par", ["f", "a"], "employment by labour type and activity ('000 workers, 2017)",
             "labour force WDI SL.TLF.TOTL.IN; types from wage bills (assumed relative wages); equal wages within a type", true)
    for f in F_lab
        wb_ = [(a, get(N, (f, a), 0.0)) for a in A]
        tw = psum(v for (a, v) in wb_)
        for (a, v) in wb_
            v > 0 && add!(s, (f, a), npround(emp[f] * v / tw, 4))
        end
    end
    s = sym!(W, "uerat00", "par", ["f"], "unemployment rate by labour type, base year", "WDI SL.UEM.TOTL.ZS scaled (assumption)", true)
    foreach(((f, v),) -> add!(s, f, pyround(v, 4)), ue)
    s = sym!(W, "ueratmin", "par", ["f", "t1"], "minimum unemployment rate", "template default", true)
    foreach(f -> add!(s, (f, string(BASE)), pyround(min(0.02, ued[f] * 0.5), 4)), F_lab)
    s = sym!(W, "wfreselas", "par", ["f", "ac"], "reservation wage elasticities", "template default", true)
    for f in F_lab
        add!(s, (f, "uerat"), -0.5)
        add!(s, (f, "cpi"), 1)
    end
    s = sym!(W, "qfacgrw0", "par", ["f", "t1"], "growth of labour and land supply",
             "labour = growth of the 15-64 population (WDI/projection); land 1% (assumption)")
    agelab = Dict(parse(Int, k[2]) => v for (k, v) in recs(W.syms["pop0"]) if k[1] == "agelab")
    for y in BASE+1:2040
        gr = agelab[y] / agelab[y-1] - 1
        foreach(f -> add!(s, (f, string(y)), pyround(gr, 5); red=y > last), F_lab)
        add!(s, ("f-land", string(y)), 0.01; red=true)
    end
    # ---- elasticities (GTAP)
    sq, pe = gtap_elas(ctx)
    s = sym!(W, "tradelas", "par", ["c", "ac"], "Armington (sigmaq) and CET (sigmat) elasticities",
             "sigmaq: GTAP 11b ESBD (import-weighted); sigmat: 2 (assumption); government services 2", false)
    for c in C
        k = c[3:end]
        base_s = get(Dict("edung" => "educ", "healthng" => "heal"), k, k)
        add!(s, (c, "sigmat"), 2.0; red=true)
        add!(s, (c, "sigmaq"), pyround(get(sq, base_s, 2.0), 3); red=!haskey(sq, base_s))
    end
    s = sym!(W, "prodelasva", "par", ["a"], "elasticity of substitution between factors (value added)",
             "GTAP 11b ESBV (value-added weighted); government activities 0.5")
    for a in A
        k = get(Dict("edung" => "educ", "healthng" => "heal"), a[3:end], a[3:end])
        add!(s, a, pyround(max(get(pe, k, 0.5), 0.1), 3); red=!haskey(pe, k))
    end
    s = sym!(W, "prodelasva2", "par", ["f", "a"], "elasticity of substitution among labour types", "template default", true)
    foreach(a -> add!(s, ("f-lab", a), 3.1), A)
    # ---- LES
    food = Set(["cere", "vegf", "ocrp", "lvst", "fish", "food"])
    grpmap(k) = k in food ? "food" : k in ("edung", "healthng") ? "hlthedu" : k in ("real", "elec", "watr") ? "housing" :
                k in ("mach", "metl", "wood") ? "durables" : "other"
    s = sym!(W, "leselas1", "par", ["c", "h"], "LES expenditure elasticities by commodity and household", ctx.les_src, ctx.survey === nothing)
    cde = cde_income_elasticities(ctx)
    for c in C
        k = c[3:end]
        k in gov && continue
        any(r == c && cc in ("h-rur", "h-urb") for (r, cc) in keys(N)) || continue
        for (h, area) in (("h-rur", "rural"), ("h-urb", "urban"))
            if ctx.survey !== nothing
                les = ctx.survey["les"]
                v = Float64(les[findfirst((string.(les.area) .== area) .& (string.(les.group) .== grpmap(k))), :elasticity])
                add!(s, (c, h), pyround(min(max(v, 0.1), 3.0), 4))
            else
                kk = get(Dict("edung" => "educ", "healthng" => "heal"), k, k)
                isnp = haskey(cde, kk)                       # CDE values are numpy floats, the default 1.0 a Python float
                v = get(cde, kk, 1.0)
                v = v * (area == "rural" && grpmap(k) != "food" ? 1.05 : 1.0)
                vb = min(max(v, 0.1), 3.0)
                add!(s, (c, h), (isnp && vb == v) ? npround(vb, 4) : pyround(vb, 4))
            end
        end
    end
    s = sym!(W, "frisch", "par", ["h"], "Frisch parameter (LES)", ctx.frisch_src, ctx.survey === nothing)
    for (h, v) in ctx.frisch
        add!(s, h, ctx.frisch_np ? npround(v, 3) : pyround(v, 3))
    end
    s = sym!(W, "savelas", "par", ["h"], "savings elasticity", "template default", true)
    add!(s, "h-rur", 0.001)
    add!(s, "h-urb", 0.001)
    s = sym!(W, "savtaxadj", "par", ["ac", "h"], "savings / tax adjustment switches", "template default", true)
    for x in ("mps", "tins"), h in ("h-rur", "h-urb")
        add!(s, (x, h), 1)
    end
    # ---- poverty
    s = sym!(W, "povmodule", "par", ["ac"], "poverty module settings", "template default", true)
    add!(s, "approach", 2)
    add!(s, "welfareindex", 1)
    s = sym!(W, "povdata", "par", ["h", "ac"], "poverty headcount and Gini by household group", ctx.pov_src, ctx.pov_red)
    for (h, d) in ctx.pov
        add!(s, (h, "p0"), pyround(d["p0"], 4))
        add!(s, (h, "gini"), pyround(d["gini"], 4))
        add!(s, (h, "group"), h == "h-rur" ? 1 : 2)
        add!(s, (h, "numobs"), Int(get(d, "obs", 1000)))
    end
    # ---- finance, misc
    s = sym!(W, "debt00", "par", ["ac", "ac"], "initial debt stocks (switches)", "template default", true)
    foreach(k -> add!(s, k, 1), (("row", "gov"), ("row", "ngov"), ("ngov", "gov")))
    s = sym!(W, "fintrat0", "par", ["ac", "t1"], "interest rate on foreign government debt", "template default (concessional 1.5%)", true)
    foreach(y -> add!(s, ("gov", string(y)), 0.015), BASE:2040)
    s = sym!(W, "gintrat0", "par", ["ac", "t1"], "interest rate on domestic debt", "assumption 10%", true)
    foreach(y -> add!(s, ("ngov", string(y)), 0.10), BASE:2040)
    s = sym!(W, "shrndfgms0", "par", ["t1"], "share of domestic financing from money creation", "template default", true)
    add!(s, string(BASE), 0.01)
    gdp = ctx.gdp
    s = sym!(W, "miscdata", "par", ["ac"], "miscellaneous data", "GDP per capita from the SAM (US\$) and WDI population; SAM in US\$")
    for (k, v, red) in (("tfplagtrd", 10, true), ("shrdkgov", 0.25, true), ("prodelasva", 0.7, true), ("prodelasva2", 0.8, true),
                        ("grwexpeclag", 2, true), ("gdppcdol", npround(gdp * 1e6 / (ctx.pop17 * 1000), 2), false),
                        ("exr00dol", 1, false), ("netprfrat", 0.1, true))
        add!(s, k, v; red=red)
    end
    s = sym!(W, "scaling0", "par", ["ac"], "scaling of SAM values and labour quantities", "model setting (SAM total near 10^4)")
    add!(s, "sam", 10.0^(3 - floor(Int, log10(gdp))))
    add!(s, "qlab", lf / 1000 > 2000 ? 0.1 : 1.0)
    for (nm, dims, d) in (("govspndgrw0", ["ac", "t1"], "growth of government spending items"), ("govspndgdp0", ["ac", "t1"], "GDP shares of government spending"),
                          ("govspndabs0", ["ac", "t1"], "absorption shares of government spending"), ("govrecgrw0", ["ac", "t1"], "growth of government receipts"),
                          ("govrecgdp0", ["ac", "t1"], "GDP shares of government receipts"), ("govrecabs0", ["ac", "t1"], "absorption shares of government receipts"),
                          ("taxrate0", ["ac", "ac", "t1"], "tax rates"), ("pwegrw", ["c", "t1"], "world export price growth"),
                          ("pwmgrw", ["c", "t1"], "world import price growth"), ("qegrw", ["c", "t1"], "export demand growth"),
                          ("DRF0", ["t1"], "change in foreign reserves"), ("fdebtrelief0", ["ac", "t1"], "foreign debt relief"),
                          ("labpartrat0", ["t1"], "labour force participation rate"), ("leselas2", ["c", "h", "ac"], "LES elasticities (alternative)"),
                          ("mpcapgov0", ["t1"], "marginal product of government capital"), ("ngovpayabs0", ["ac", "t1"], "non-government payments (absorption shares)"),
                          ("ngovpaygdp0", ["ac", "t1"], "non-government payments (GDP shares)"), ("ngovpaygrw0", ["ac", "ac", "ac", "t1"], "non-government payment growth"),
                          ("govcapstk00", ["f"], "government capital stocks"), ("shrdkgov0", ["f", "t1"], "share of government in investment"),
                          ("shrhome", ["c", "h", "ac"], "home consumption shares"), ("hhsurvey", ["ac", "ac"], "household survey records (none: lognormal approach)"),
                          ("debtgrw", ["ac", "ac", "t1"], "growth of debt stocks"))
        sym!(W, nm, "par", dims, d, "empty (model defaults)")
    end
    return W, ac
end

function build_sdg(ctx::Ctx, ac)
    W = WB("sdg", "$(ctx.name) 2017")
    edu = ["c-edupg" => "primary", "c-edusg" => "secondary", "c-edutg" => "tertiary"]
    eduk = first.(edu)
    function sset(name, items, desc, dom="ac", src="SDGSIM SDG module")
        s = sym!(W, name, "set", [dom], desc, src)
        foreach(x -> add!(s, x), items)
        return s
    end
    sset("sdg", ["p0", "u5mr", "matmr", "watar", "sanar"], "SDG indicators in the model")
    sset("p0", ["p0"], "poverty headcount", "sdg")
    sset("u5mr", ["u5mr"], "under-five mortality rate", "sdg")
    sset("matmr", ["matmr"], "maternal mortality ratio", "sdg")
    sset("watar", ["watar"], "access to basic drinking water", "sdg")
    sset("sanar", ["sanar"], "access to basic sanitation", "sdg")
    sset("cedu", eduk, "education cycles", "c")
    sset("cedup1", ["c-edupg"], "primary cycle", "c")
    sset("cedus", ["c-edusg"], "secondary cycle", "c")
    sset("cedut", ["c-edutg"], "tertiary cycle", "c")
    sset("grd", ["grd1", "grd2", "grd3", "grd4", "grd5", "grd6"], "grades within a cycle")
    s = sym!(W, "sdgkeyindic", "par", ["ac", "ac"], "SDG indicators: 1990, base year (2017) and goal",
             "WDI (UN IGME U5MR, WHO MMR, JMP water and sanitation), nearest year to 2017; goals illustrative (2030)")
    for (k, code) in (("u5mr", "SH.DYN.MORT"), ("matmr", "SH.STA.MMRT"), ("watar", "SH.H2O.BASW.ZS"), ("sanar", "SH.STA.BASS.ZS"))
        v, y = near(ctx, code, BASE, 6)
        v90, _ = near(ctx, code, 1990, 5)
        if v === nothing
            v = Dict("u5mr" => 80.0, "matmr" => 400.0, "watar" => 60.0, "sanar" => 30.0)[k]
            A!(ctx, "SDG data", @sprintf("%s base value missing in WDI: %.0f assumed", k, v))
        end
        v = k in ("watar", "sanar") ? min(v, 99.0) : v
        add!(s, (k, "baseyr"), pyround(v, 2))
        truthy(v90) && add!(s, (k, "1990"), pyround(v90, 2))
        goal = k in ("u5mr", "matmr") ? pyround(v * 0.5, 1) : pyround(v + 0.5 * (100 - v), 1)
        add!(s, (k, "goal"), goal; red=true)
        push!(ctx.notes, @sprintf("SDG %s: base %.1f (%s), goal %.1f (illustrative)", k, v, pys(y), goal))
    end
    p0 = ctx.p0_nat
    add!(s, ("p0", "baseyr"), pyround(100 * p0, 1))
    add!(s, ("p0", "goal"), pyround(50 * p0, 1); red=true)
    s = sym!(W, "ext_sdg0", "par", ["sdg"], "extreme (best attainable) values for mortality indicators", "template default", true)
    add!(s, "u5mr", 2.5)
    add!(s, "matmr", 3)
    s = sym!(W, "trgyrsdg", "set", ["ac", "ac", "t1"], "target years for the calibration of the logistic functions", "template", true)
    foreach(k -> add!(s, (k, "dummy", "2030")), ("u5mr", "matmr", "watar", "sanar"))
    for (b, c) in (("neting1", "c-edupg"), ("prom", "c-edupg"), ("prom", "c-edusg"), ("prom", "c-edutg"), ("grdcont", "c-edusg"), ("grdcont", "c-edutg"))
        add!(s, (b, c, "2030"))
    end
    el = ["u5mr" => ["c-healthg" => -0.5, "f-capinftrns" => -0.048, "qhpc" => -0.2, "watar" => -0.097, "sanar" => -0.097],
          "matmr" => ["c-healthg" => -0.5, "f-capinftrns" => -0.048, "qhpc" => -0.2, "watar" => -0.086, "sanar" => -0.086],
          "watar" => ["c-infwat" => 0.7, "f-capinftrns" => 0.1, "qhpc" => 0.2],
          "sanar" => ["c-infwat" => 0.7, "f-capinftrns" => 0.1, "qhpc" => 0.2]]
    eel = ["edu-qual" => 1, "f-capinftrns" => 0.1, "qhpc" => 0.5, "u5mr" => 0.1]
    s = sym!(W, "sdgelas", "par", ["ac", "ac", "ac"], "elasticities of the SDG and education indicators with respect to their determinants",
             "MAMS literature defaults (template) - ASSUMPTION: replace with country estimates", true)
    for (k, d) in el, (dd, v) in d
        add!(s, (k, "dummy", dd), v)
    end
    for (b, c, wp) in (("neting1", "c-edupg", 0.001), ("prom", "c-edupg", 0.001), ("prom", "c-edusg", 0.2), ("prom", "c-edutg", 0.2),
                       ("grdcont", "c-edusg", 0.2), ("grdcont", "c-edutg", 0.2))
        for (dd, v) in eel
            add!(s, (b, c, dd), v)
        end
        add!(s, (b, c, "wage-prem"), wp)
    end
    # education
    durp, _ = near(ctx, "SE.PRM.DURS", BASE, 6, 6.0)
    durs, _ = near(ctx, "SE.SEC.DURS", BASE, 6, 6.0)
    durp, durs = round(Int, min(max(durp, 4), 6)), round(Int, min(max(durs, 4), 6))
    s = sym!(W, "qenr00", "par", ["c"], "number enrolled by cycle in the base year ('000)", "WDI enrolment (nearest year to 2017)")
    pop = ctx.pop17
    dflt = Dict("c-edupg" => pop * 0.17, "c-edusg" => pop * 0.08, "c-edutg" => pop * 0.008)
    for (c, code) in (("c-edupg", "SE.PRM.ENRL"), ("c-edusg", "SE.SEC.ENRL"), ("c-edutg", "SE.TER.ENRL"))
        v, y = near(ctx, code, BASE, 6)
        if truthy(v)
            add!(s, c, pyround(v / 1000, 3); red=(y != BASE))
        else
            add!(s, c, pyround(dflt[c], 3); red=true)
            A!(ctx, "Education", @sprintf("%s enrolment missing in WDI: %.0f thousand assumed", c, dflt[c]))
        end
    end
    s = sym!(W, "yrcyc", "par", ["c"], "years in each school cycle", "WDI SE.PRM.DURS / SE.SEC.DURS; tertiary 4 (assumption)")
    add!(s, "c-edupg", durp)
    add!(s, "c-edusg", durs)
    add!(s, "c-edutg", 4; red=true)
    s = sym!(W, "shrenr00", "par", ["c", "ac"], "base-year share of enrolment by grade", "geometric decline by grade (assumption)", true)
    for (c, n, dec) in (("c-edupg", durp, 0.92), ("c-edusg", durs, 0.88), ("c-edutg", 4, 0.85))
        w = [dec^i for i in 0:n-1]
        sw = pysum_c(w)
        for i in 1:n
            add!(s, (c, "grd$i"), pyround(w[i] / sw, 4))
        end
    end
    rep_p = near(ctx, "SE.PRM.REPT.ZS", BASE, 8, 8.0)[1] / 100
    rep_s = near(ctx, "SE.SEC.REPT.ZS", BASE, 8, 5.0)[1] / 100
    trans = min(near(ctx, "SE.SEC.PROG.ZS", BASE, 8, 75.0)[1] / 100, 0.95)
    s = sym!(W, "shredu0", "par", ["ac", "c", "t11"], "student behaviour rates in the base year (entry, promotion, repetition, dropout, continuation)",
             @sprintf("WDI: repetition primary %.3f, secondary %.3f, transition primary->secondary %.3f; other rates assumed (red)", rep_p, rep_s, trans))
    y = string(BASE)
    add!(s, ("neting1", "c-edupg", y), 0.90; red=true)
    add!(s, ("rep", "c-edupg", y), pyround(min(rep_p, 0.25), 4))
    add!(s, ("rep", "c-edusg", y), pyround(min(rep_s, 0.2), 4))
    add!(s, ("rep", "c-edutg", y), 0.03; red=true)
    add!(s, ("dropout", "c-edupg", y), 0.06; red=true)
    add!(s, ("dropout", "c-edusg", y), 0.08; red=true)
    add!(s, ("dropout", "c-edutg", y), 0.10; red=true)
    for c in eduk
        r = Dict(k[1] => v for (k, v) in recs(s) if k[2] == c && k[1] in ("rep", "dropout"))
        add!(s, ("prom", c, y), pyround(1 - r["rep"] - r["dropout"], 4))
    end
    add!(s, ("grdcont", "c-edusg", y), pyround(trans, 4))
    add!(s, ("grdcont", "c-edutg", y), 0.30; red=true)
    add!(s, ("grdexit", "c-edusg", y), pyround(1 - trans, 4))
    add!(s, ("grdexit", "c-edutg", y), 0.70; red=true)
    s = sym!(W, "mchdc", "set", ["ac", "ac"], "government service -> private complement (household demand)", "SDGSIM convention")
    add!(s, ("c-healthg", "c-healthng"))
    foreach(c -> add!(s, (c, c)), eduk)
    s = sym!(W, "mflabc", "set", ["f", "c"], "labour type -> highest education cycle completed", "SDGSIM convention")
    add!(s, ("f-labn", "c-edupg")); add!(s, ("f-labs", "c-edusg")); add!(s, ("f-labt", "c-edutg"))
    s = sym!(W, "mwageprem", "set", ["c", "f", "f"], "wage premium relevant for the decision to continue", "SDGSIM convention")
    add!(s, ("c-edupg", "f-labs", "f-labn")); add!(s, ("c-edusg", "f-labs", "f-labn")); add!(s, ("c-edutg", "f-labt", "f-labs"))
    s = sym!(W, "mcedugrdlabent", "set", ["c", "ac"], "grade after which students leaving the cycle join the labour force", "assumption", true)
    add!(s, ("c-edusg", "grd$(min(3, durs))"))
    s = sym!(W, "shrlabent0", "par", ["c", "t1"], "labour-force entry share of those leaving a cycle", "template default", true)
    add!(s, ("c-edusg", y), 0.9)
    add!(s, ("c-edutg", y), 0.985)
    s = sym!(W, "deprlab", "par", ["f", "t1"], "attrition of the labour force (retirement, mortality)", "template default", true)
    for (f, v) in (("f-labn", 0.03), ("f-labs", 0.025), ("f-labt", 0.02))
        add!(s, (f, y), v)
    end
    s = sym!(W, "sdgscen", "par", ["ac", "ac", "ac"], "determinant values at which the goal would be reached (logistic calibration)",
             "template default (MAMS) - ASSUMPTION", true)
    for k in ("u5mr", "matmr")
        for (dd, v) in (("c-healthg", k == "u5mr" ? 2.4 : 4.8), ("f-capinftrns", 1.886), ("qhpc", 2), ("watar", 2.561), ("sanar", 4.5))
            add!(s, (k, "dummy", dd), v)
        end
    end
    for k in ("watar", "sanar")
        for (dd, v) in (("c-infwat", 4), ("f-capinftrns", 1.886), ("qhpc", 4.15))
            add!(s, (k, "dummy", dd), v)
        end
    end
    for (kk, v) in recs(W.syms["sdgkeyindic"])
        (kk[2] == "goal" && kk[1] != "p0") && add!(s, (kk[1], "dummy", "goal"), v)
    end
    sh = W.syms["shredu0"]
    for ((b, c), gv) in ((("neting1", "c-edupg"), 0.99), (("prom", "c-edupg"), 0.95), (("prom", "c-edusg"), 0.94),
                         (("prom", "c-edutg"), 0.92), (("grdcont", "c-edusg"), 0.96), (("grdcont", "c-edutg"), 0.60))
        bv = get(sh, (b, c, string(BASE)), 0.5)
        gv = min(max(gv, bv + 0.5 * (1 - bv)), 0.995)
        add!(s, (b, c, "goal"), pyround(gv, 3))
    end
    for (b, c) in (("neting1", "c-edupg"), ("prom", "c-edupg"), ("prom", "c-edusg"), ("prom", "c-edutg"), ("grdcont", "c-edusg"), ("grdcont", "c-edutg"))
        for (dd, v) in (("edu-qual", 3.25), ("f-capinftrns", 2.5), ("qhpc", 2.5), ("u5mr", 0.75), ("wage-prem", 1.1))
            add!(s, (b, c, dd), v)
        end
    end
    for (nm, dims, d) in (("qenrnewoth0", ["c", "ac", "t1"], "other new entrants (e.g. adults) by grade"),
                          ("shrlabent20", ["f", "t1"], "labour-force participation of those leaving school"),
                          ("eduqualgrw", ["c", "t1"], "growth of education quality"), ("fpelas00", ["ac", "f", "a"], "productivity elasticities"),
                          ("sdgshr", ["ac", "ac", "ac"], "shares in composite determinants"))
        sym!(W, nm, "par", dims, d, "empty (model defaults)")
    end
    labels = Set{String}()
    for s in symbols(W), k in s.keys, x in k
        push!(labels, x)
    end
    return W, labels
end

"""Python 3.12 sum() of Python floats (Neumaier-compensated)."""
function pysum_c(v)
    s = 0.0; c = 0.0
    for x in v
        t = s + x
        c += abs(s) >= abs(x) ? (s - t) + x : (x - t) + s
        s = t
    end
    return s + c
end
