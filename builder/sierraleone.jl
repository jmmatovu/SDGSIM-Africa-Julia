#=
Sierra Leone SDGSIM dataset builder (prefix 'sln', base year 2017).
Julia port of SDGSIM-SierraLeone/src/build_sln_dataset.py + build_sln_workbooks.py (workbooks and build log only;
the GAMS .inc files are not written: the Julia model reads the xlsx).

    julia --project=<SDGSIM-Africa-Julia> builder/sierraleone.jl [outdir]      (default outdir: countries/SierraLeone/datasets)

Writes <outdir>/sln-general-data.xlsx, sln-sdg-data.xlsx and sln-build-log.txt.

Inputs (all in data/sierraleone/, copied from SDGSIM-SierraLeone/data):
  SL-SAM57-2017-model_SAM.csv, _TRADELAS.csv, _PRODELASTAB.csv
      = C:\GAMS\43\gdxdump.exe SDGSIM-SierraLeone\data\sam\SL-SAM57-2017-model.gdx symb=<SYM> format=csv  (stdout saved
        unchanged: exactly the text the Python gdx_read() parsed)
  uga17-general-data_ac.csv, uga17-general-data_sam.csv
      = gdxdump SDGSIM-Excel\datasets\Uganda2017-V3\uga17-general-data.gdx symb=ac|sam format=csv (template labels)
  MDA Data - Recurrent and Capital - 2016 - 2025.xlsx       copy of data\budget\ (MDA budget)
  SL-{Calibration-summary,Education,Health,Labour,Population,Poverty-Macro,WASH}.csv   copies of data\online\
  sln-survey-summary.csv, sln-les-parameters.csv           copies of data\survey\ (SLIHS 2018)

Numerics follow the Python run: dict insertion orders are kept (OD below), Python 3.12 sum() (Neumaier compensated) is
reproduced by pysum, round() of Python floats by pyround. The Python iterates the set {"educ","heal","admn"}
(hash order); the order of that run's log (admn, educ, heal) is used.
=#
module SierraLeoneBuilder

using XLSX, CSV, DataFrames, Printf

include(joinpath(@__DIR__, "wbwriter.jl"))

export build_sierraleone

const JROOT = dirname(@__DIR__)
const DATA = joinpath(JROOT, "data", "sierraleone")
const PFX = "sln"
const BASE = 2017
const YEARS = collect(BASE:2050)
const T11 = collect(1991:2050)

const LOG = WB_LOG                      # write_wb logs into the same list ("written ...")
blog(a...) = wblog(a...)
const ASSUMPTIONS = Tuple{String,String}[]
const ASSUMED_CELLS = Set(["inv-ogov", "inv-edupg", "inv-edusg", "inv-edutg", "inv-healthg", "inv-infwat", "inv-inftrns",
                           "inv-infagr", "inv-infenr", "cap-gov", "cap-row"])

# ----------------------------------------------------------------------------- ordered dict (Python dict / defaultdict)
mutable struct OD{K,V}
    ks::Vector{K}
    d::Dict{K,V}
end
OD{K,V}() where {K,V} = OD{K,V}(K[], Dict{K,V}())
Base.haskey(o::OD, k) = haskey(o.d, k)
Base.getindex(o::OD, k) = o.d[k]
Base.get(o::OD, k, dflt) = get(o.d, k, dflt)
function Base.setindex!(o::OD, v, k)
    haskey(o.d, k) || push!(o.ks, k)
    o.d[k] = v
end
Base.length(o::OD) = length(o.ks)
Base.keys(o::OD) = o.ks
Base.values(o::OD) = (o.d[k] for k in o.ks)
Base.iterate(o::OD, i=1) = i > length(o.ks) ? nothing : (o.ks[i] => o.d[o.ks[i]], i + 1)
Base.delete!(o::OD, k) = (delete!(o.d, k); filter!(!=(k), o.ks); o)
"defaultdict(float): d[k] += v"
inc!(o::OD{K,Float64}, k, v) where {K} = (o[k] = get(o.d, k, 0.0) + v)
"defaultdict read access (inserts 0.0)"
getins!(o::OD{K,Float64}, k) where {K} = haskey(o.d, k) ? o.d[k] : (o[k] = 0.0)

"Python 3.12 sum() of floats (Neumaier compensated summation)."
function pysum(itr)
    f = 0.0; c = 0.0
    for x in itr
        x = Float64(x)
        t = f + x
        if abs(f) >= abs(x)
            c += (f - t) + x
        else
            c += (x - t) + f
        end
        f = t
    end
    return (c != 0 && isfinite(c)) ? f + c : f
end

pyfmt(f, args...) = Printf.format(Printf.Format(f), args...)

# ----------------------------------------------------------------------------- GDX (gdxdump csv) helpers
"Parses a saved `gdxdump <gdx> symb=<sym> format=csv` output like gdx_read() of the Python."
function gdx_read(file)
    lines = [l for l in split(read(file, String), r"\r\n|\n|\r") if !isempty(strip(l))]
    (isempty(lines) || !startswith(lines[1], "\"")) && return String[], Vector{String}[]
    hdr = [strip(h, '"') for h in split(lines[1], ",")]
    recs = Vector{String}[]
    for l in lines[2:end]
        parts = String[]; cur = IOBuffer(); q = false
        for ch in l
            if ch == '"'
                q = !q
            elseif ch == ',' && !q
                push!(parts, String(take!(cur)))
            else
                print(cur, ch)
            end
        end
        push!(parts, String(take!(cur)))
        push!(recs, parts)
    end
    return hdr, recs
end
gdxcsv(gdx, sym) = joinpath(DATA, "$(gdx)_$(sym).csv")

function val(s)
    s = strip(s); u = uppercase(s)
    u in ("EPS", "+EPS", "-EPS") && return "Eps"
    u in ("NA", "UNDF") && return nothing
    x = tryparse(Float64, s)
    return x
end

# ----------------------------------------------------------------------------- 1. the SL SAM
const P2 = Tuple{String,String}

function load_sl_sam()
    hdr, recs = gdx_read(gdxcsv("SL-SAM57-2017-model", "SAM"))
    m = OD{P2,Float64}()
    for (r, c, v) in recs
        (r == "total" || c == "total") && continue
        x = val(v)
        x isa Float64 && inc!(m, (r, c), x)
    end
    agg = Dict("cott" => "expc", "flow" => "expc", "ltea" => "expc", "toba" => "expc", "coff" => "expc", "fert" => "chem",
               "rdev" => "osrv")
    ren(x) = (length(x) == 5 && x[1] in "ac" && haskey(agg, x[2:end])) ? x[1:1] * agg[x[2:end]] : x
    m2 = OD{P2,Float64}()
    for ((r, c), v) in m
        inc!(m2, (ren(r), ren(c)), v)
    end
    push!(ASSUMPTIONS, ("Sector aggregation", "cotton, flowers, tea, tobacco and coffee/cocoa merged into export crops (expc); " *
                        "fertiliser into chemicals; R&D into other services (very small or export-only sectors)"))
    acc = sort!(collect(union(Set(k[1] for k in keys(m2)), Set(k[2] for k in keys(m2)))))
    return m2, acc
end

"openpyxl read_only iter_rows(values_only=True): rows 1..max_row, each max_column long (nothing = empty)."
function sheet_rows(ws)
    dim = XLSX.get_dimension(ws)
    M = XLSX.getdata(ws, dim)
    r0, c0 = dim.start.row_number, dim.start.column_number
    nr, nc = dim.stop.row_number, dim.stop.column_number
    rows = Vector{Vector{Any}}()
    for i in 1:nr
        row = Any[nothing for _ in 1:nc]
        if i >= r0
            for j in c0:nc
                v = M[i-r0+1, j-c0+1]
                row[j] = v isa Missing ? nothing : v
            end
        end
        push!(rows, row)
    end
    return rows
end

pystr(x) = x === nothing ? "None" : x isa AbstractFloat ? (isinteger(x) && abs(x) < 1e16 ? @sprintf("%.1f", x) : string(x)) :
           string(x)
truthy(x) = !(x === nothing || x === false || (x isa Number && x == 0) || (x isa AbstractString && isempty(x)))
function num(v)
    v === nothing && return 0.0
    v isa Bool && return 0.0
    v isa Real && return Float64(v)
    x = tryparse(Float64, strip(replace(string(v), "," => "")))
    return x === nothing ? 0.0 : x
end

"2017-2019 recurrent (+wages) and capital spending by function from the MDA budget file."
function budget_shares()
    xf = XLSX.readxlsx(joinpath(DATA, "MDA Data - Recurrent and Capital - 2016 - 2025.xlsx"))
    pats = [("edu_basic", r"basic and senior|teaching service"i),
            ("edu_tert", r"technical and higher|tertiary|universit|polytechnic|tertiary education commission"i),
            ("edu_mest", r"ministry of education"i),
            ("health", r"health|hospital|sanitation"i),
            ("agri", r"agricultur|fisher|forestry|food security|livestock|irrigation"i),
            ("energy", r"energy|electric"i),
            ("water", r"water"i),
            ("works", r"works|road|transport|aviation"i)]
    res = Dict{String,Dict{String,Dict{String,Float64}}}()
    for sh in ("Wages", "Recurrent", "Capital")
        rows = sheet_rows(xf[sh])
        years = String[]
        tot = Dict{String,Dict{String,Float64}}()
        for (i, r) in enumerate(rows)
            if i == 4
                years = [pystr(x) for x in r]
                continue
            end
            (i < 5 || !truthy(r[2])) && continue
            name = string(r[2])
            fn = "other"
            for (k, p) in pats
                if occursin(p, name)
                    fn = k
                    break
                end
            end
            for (j, y) in enumerate(years)
                if !isempty(y) && all(isdigit, y)
                    t = get!(tot, y, Dict{String,Float64}())
                    t[fn] = get(t, fn, 0.0) + num(r[j])
                    t["all"] = get(t, "all", 0.0) + num(r[j])
                end
            end
        end
        res[sh] = tot
    end
    return res
end
bget(bud, sh, y, fn) = get(get(bud[sh], y, Dict{String,Float64}()), fn, 0.0)

function build_sam()
    m, acc = load_sl_sam()
    mg(k) = get(m, k, 0.0)
    sect = [a[2:end] for a in acc if startswith(a, "a") && length(a) == 5 && ("c" * a[2:end]) in acc]
    blog(@sprintf("SL SAM: %d accounts, %d sectors", length(acc), length(sect)))
    HR = ["hhd-r-f", "hhd-r-nf"]
    HU = ["hhd-k-nf", "hhd-u-f", "hhd-u-nf"]
    hmap = Dict{String,String}(h => "h-rur" for h in HR)
    for h in HU
        hmap[h] = "h-urb"
    end
    hget(x) = get(hmap, x, x)
    N = OD{P2,Float64}()
    add(r, c, v) = (abs(v) > 1e-9 && inc!(N, (r, c), v); nothing)
    CAPCUT = OD{String,Float64}()
    LABADD = OD{P2,Float64}()

    specialorder = ["admn", "educ", "heal"]          # Python set iteration order of that run (see header)
    special = Set(specialorder)
    priv = [s for s in sect if !(s in special)]
    A = Dict{String,String}(s => "a-" * s for s in priv)
    C = Dict{String,String}(s => "c-" * s for s in priv)
    C["educ"] = "c-edung"; C["heal"] = "c-healthng"; C["admn"] = "c-osrv"
    A["educ"] = "a-edung"; A["heal"] = "a-healthng"; A["admn"] = "a-osrv"

    tert_share(s) = s in ("educ", "heal", "admn", "bank", "comm", "csrv", "rdev") ? 0.55 : 0.30
    push!(ASSUMPTIONS, ("Labour split", "Skilled labour income split into f-labs (secondary) / f-labt (tertiary): tertiary share " *
                        "0.55 in education, health, administration, finance, communication and business services, 0.30 elsewhere; " *
                        "self-employed and unskilled labour -> f-labn (no or primary education)"))
    function labmix(s)
        a = "a" * s
        n = mg(("lab-self", a)) + mg(("lab-unsk", a))
        sk = mg(("lab-skll", a))
        return ["f-labn" => n, "f-labs" => sk * (1 - tert_share(s)), "f-labt" => sk * tert_share(s)]
    end
    capv(s) = mg(("cap", "a" * s)) + mg(("cat", "a" * s))
    landv(s) = mg(("lnd", "a" * s))
    cmap(code) = C[code[2:end]]
    comms = [x for x in acc if startswith(x, "c") && length(x) == 5]

    # ---- 1. private sectors
    for s in priv
        a, c = "a" * s, "c" * s
        for cc in comms
            add(cmap(cc), A[s], mg((cc, a)))
        end
        for (f, v) in labmix(s)
            add(f, A[s], v)
        end
        add("f-capprv", A[s], capv(s))
        add("f-land", A[s], landv(s))
        add(A[s], C[s], mg((a, c)))
    end
    # ---- 2. split sectors
    G = Dict(s => mg(("c" * s, "gov")) for s in special)
    X = Dict(s => mg(("a" * s, "c" * s)) for s in special)
    bud = budget_shares()
    avg(sh, fn, years=("2018", "2019")) = pysum(bget(bud, sh, y, fn) for y in years) / length(years)
    Y3 = ("2017", "2018", "2019")
    rec_edu_b = avg("Recurrent", "edu_basic") + avg("Wages", "edu_basic")
    rec_edu_t = avg("Recurrent", "edu_tert") + avg("Wages", "edu_tert")
    tshare = rec_edu_t / max(rec_edu_b + rec_edu_t, 1)
    if !(0.05 < tshare < 0.6)
        tshare = 0.20
        push!(ASSUMPTIONS, ("Education split", "tertiary share of government education spending set to 0.20"))
    end
    prim_of_basic = 0.55
    push!(ASSUMPTIONS, ("Education split", "primary share of basic & senior secondary (MBSSE) spending = 0.55 " *
                        "(placeholder: replace with MBSSE programme budget primary vs secondary)"))
    eshare = ["edupg" => (1 - tshare) * prim_of_basic, "edusg" => (1 - tshare) * (1 - prim_of_basic), "edutg" => tshare]
    blog(@sprintf("government education split (budget 2018-19): primary %.3f secondary %.3f tertiary %.3f",
                 eshare[1][2], eshare[2][2], eshare[3][2]))
    rec_all = avg("Recurrent", "all", Y3)
    rec_w = avg("Recurrent", "water", Y3)
    rec_t = avg("Recurrent", "works", Y3)
    rec_ag = avg("Recurrent", "agri", Y3)
    rec_en = avg("Recurrent", "energy", Y3)
    rec_oth = rec_all - pysum(avg("Recurrent", k, Y3) for k in ("edu_basic", "edu_tert", "edu_mest", "health"))
    ashare = ["infwat" => rec_w / rec_oth, "inftrns" => rec_t / rec_oth, "infagr" => rec_ag / rec_oth, "infenr" => rec_en / rec_oth]
    push!(ashare, "ogov" => 1 - pysum(last.(ashare)))
    blog(@sprintf("government administration split (recurrent 2017-19): water %.3f transport/works %.3f agriculture %.3f energy %.3f other %.3f",
                 last.(ashare)...))
    govparts = Dict("educ" => eshare, "heal" => ["healthg" => 1.0], "admn" => ashare)
    for s in specialorder
        a, c = "a" * s, "c" * s
        sg = X[s] != 0 ? G[s] / X[s] : 1.0
        sg = min(sg, 1.0)
        lab = labmix(s)
        labd = Dict(lab)
        labtot = pysum(last.(lab))
        cap = capv(s)
        mix = labtot != 0 ? [f => v / labtot for (f, v) in lab] : ["f-labn" => 1 / 3, "f-labs" => 1 / 3, "f-labt" => 1 / 3]
        for (part, sh) in govparts[s]
            ga, gc = "a-" * part, "c-" * part
            w = sg * sh
            for cc in comms
                add(cmap(cc), ga, w * mg((cc, a)))
            end
            for (f, mf) in mix
                add(f, ga, w * (labtot + cap) * mf)
            end
            add(ga, gc, w * X[s])
            add(gc, "gov", sh * G[s])
        end
        w = 1 - sg
        for cc in comms
            add(cmap(cc), A[s], w * mg((cc, a)))
        end
        for (f, _) in mix
            add(f, A[s], w * labd[f])
        end
        add("f-capprv", A[s], w * cap)
        add("f-land", A[s], w * landv(s))
        add(A[s], C[s], w * X[s])
        delta = sg * cap
        if delta > 0
            HH = vcat(HR, HU)
            e = mg(("ent", "cap"))
            capinc_h = [h => (e != 0 ? mg((h, "ent")) : e) for h in HH]
            tot = pysum(last.(capinc_h))
            for (h, ch) in capinc_h
                d = delta * ch / tot
                inc!(CAPCUT, hmap[h], d)
                for (f, mf) in mix
                    inc!(LABADD, (f, hmap[h]), d * mf)
                end
            end
        end
        blog(@sprintf("split %s: government share of output %.3f (gov purchases %.0f of output %.0f)", s, sg, G[s], X[s]))
    end
    # ---- 3. commodity rows and columns
    for cc in comms
        s = cc[2:end]
        tc = cmap(cc)
        for h in vcat(HR, HU)
            add(tc, hmap[h], mg((cc, h)))
        end
        s in special || add(tc, "gov", mg((cc, "gov")))
        add(tc, "INV", mg((cc, "s-i")))
        add(tc, "dstk", mg((cc, "dstk")))
        add(tc, "row", mg((cc, "row")))
        add(tc, "marg-d", mg((cc, "trc")))
        add("marg-d", tc, mg(("trc", cc)))
        add("tax-com", tc, mg(("stax", cc)))
        add("tax-imp", tc, mg(("mtax", cc)))
        add("row", tc, mg(("row", cc)))
    end
    # ---- 4. factor incomes -> institutions
    labtypes = ["f-labn" => ["lab-self", "lab-unsk"], "f-labs" => ["lab-skll"], "f-labt" => ["lab-skll"]]
    for (f, olds) in labtypes
        ftot = pysum(v for ((r, c), v) in N if r == f)
        old = OD{String,Float64}()
        for o in olds
            for inst in vcat(HR, HU, ["gov", "row"])
                inc!(old, inst, mg((inst, o)))
            end
        end
        otot = pysum(values(old))
        pay = OD{String,Float64}()
        for (inst, v) in old
            inc!(pay, hget(inst), otot != 0 ? ftot * v / otot : 0.0)
        end
        lab_before = pysum(values(pay))
        for ((ff, h), d) in LABADD
            ff == f && inc!(pay, h, d)
        end
        extra = pysum(d for ((ff, h), d) in LABADD if ff == f)
        scale = lab_before != 0 ? (ftot - extra) / lab_before : 1.0
        for inst in collect(keys(pay))
            la = pysum(d for ((ff, h), d) in LABADD if ff == f && h == inst)
            base_part = pay[inst] - la
            pay[inst] = base_part * scale + pysum(d for ((ff, h), d) in LABADD if ff == f && h == inst)
            add(inst, f, pay[inst])
        end
    end
    capt = pysum(v for ((r, c), v) in N if r == "f-capprv")
    entpay = [inst => mg((inst, "ent")) for inst in vcat(HR, HU, ["gov", "dtax", "row", "s-i"])]
    entpay = [kv for kv in entpay if kv[2] != 0]
    cattle = [h => mg((h, "cat")) for h in vcat(HR, HU)]
    land = [h => mg((h, "lnd")) for h in vcat(HR, HU)]
    pay = OD{String,Float64}()
    for (inst, v) in entpay
        k = inst == "dtax" ? "gov" : inst == "s-i" ? "cap-ngov" : hget(inst)
        inc!(pay, k, v)
    end
    for (h, v) in cattle
        inc!(pay, hmap[h], v)
    end
    for (h, d) in CAPCUT
        pay[h] = getins!(pay, h) - d
    end
    ptot = pysum(values(pay))
    for (inst, v) in pay
        add(inst, "f-capprv", v * capt / ptot)
    end
    ltot = pysum(v for ((r, c), v) in N if r == "f-land")
    lt = pysum(last.(land))
    for (h, v) in land
        add(hmap[h], "f-land", v * ltot / lt)
    end
    push!(ASSUMPTIONS, ("Enterprises", "the SAM enterprise account is removed: capital income is paid directly to households, " *
                        "and enterprise direct tax and dividends to government are recorded as government capital income"))
    # ---- 5. households, government, rest of the world
    for h in vcat(HR, HU)
        H = hmap[h]
        add("tax-dir", H, mg(("dtax", h)))
        add("cap-ngov", H, mg(("s-i", h)))
        add("row", H, mg(("row", h)))
        add(H, "gov", mg((h, "gov")))
        add(H, "row", mg((h, "row")))
        for h2 in vcat(HR, HU)
            hmap[h2] != H && add(hmap[h2], H, mg((h2, h)))
        end
    end
    add("gov", "tax-com", pysum(mg(("stax", c)) for c in acc))
    add("gov", "tax-imp", pysum(mg(("mtax", c)) for c in acc))
    add("gov", "tax-dir", pysum(mg(("dtax", h)) for h in vcat(HR, HU)))
    add("gov", "row", mg(("gov", "row")))
    # ---- 6. capital accounts
    govsav = mg(("s-i", "gov"))
    rowsav = mg(("s-i", "row"))
    invtot = pysum(v for ((r, c), v) in N if c == "INV")
    F_row = 0.15 * rowsav
    D_dom = 0.02 * invtot
    G_inv = govsav + F_row + D_dom
    push!(ASSUMPTIONS, ("Government investment", pyfmt("public investment = government savings in the SAM + foreign project " *
                        "financing (15%% of foreign savings) + domestic borrowing (2%% of total investment) = %.0f " *
                        "(%.1f%% of total investment)", G_inv, 100 * G_inv / invtot)))
    capb = bud["Capital"]
    cs = Dict{String,Float64}()
    for y in Y3
        for (k, v) in get(capb, y, Dict{String,Float64}())
            cs[k] = get(cs, k, 0.0) + v
        end
    end
    csg(k) = get(cs, k, 0.0)
    call = csg("all")
    gshare = OD{String,Float64}()
    gshare["inftrns"] = csg("works") / call; gshare["infwat"] = csg("water") / call
    gshare["infagr"] = csg("agri") / call; gshare["infenr"] = csg("energy") / call
    gshare["healthg"] = csg("health") / call
    gshare["edupg"] = (csg("edu_basic") + csg("edu_mest")) * 0.55 / call
    gshare["edusg"] = (csg("edu_basic") + csg("edu_mest")) * 0.45 / call
    gshare["edutg"] = csg("edu_tert") / call
    floors = ["healthg" => 0.04, "edupg" => 0.035, "edusg" => 0.03, "edutg" => 0.015, "infwat" => 0.05, "infagr" => 0.03]
    for (k, f) in floors
        if gshare[k] < f
            push!(ASSUMPTIONS, ("Public investment by function", pyfmt("share of %s raised from %.3f to %.3f (domestic capital " *
                                "budget excludes most donor-financed projects)", k, gshare[k], f)))
            gshare[k] = f
        end
    end
    gshare["ogov"] = 1 - pysum(values(gshare))
    blog("public investment shares (capital budget 2017-19, with minimum shares): " *
        join([@sprintf("%s %.3f", k, v) for (k, v) in gshare], ", "))
    for ((r, c), v) in collect(N)
        if c == "INV"
            delete!(N, (r, c))
            for (k, sh) in gshare
                add(r, "inv-" * k, v * G_inv / invtot * sh)
            end
            add(r, "inv-prv", v * (1 - G_inv / invtot))
        end
    end
    add("cap-gov", "gov", govsav)
    add("cap-gov", "cap-row", F_row)
    add("cap-gov", "cap-ngov", D_dom)
    for (k, sh) in gshare
        add("inv-" * k, "cap-gov", G_inv * sh)
    end
    add("cap-row", "row", rowsav)
    add("cap-ngov", "cap-row", rowsav - F_row)
    add("inv-prv", "cap-ngov", invtot - G_inv)
    dst = pysum(v for ((r, c), v) in N if c == "dstk")
    add("dstk", "cap-ngov", dst)
    # ---- 7. balance check
    function totals()
        rt = OD{String,Float64}(); ct = OD{String,Float64}()
        for ((r, c), v) in N
            inc!(rt, r, v); inc!(ct, c, v)
        end
        return rt, ct
    end
    rt, ct = totals()
    for h in ("h-rur", "h-urb")
        d = getins!(rt, h) - getins!(ct, h)
        if abs(d) > 1e-6
            add("cap-ngov", h, d)
            blog(@sprintf("household %s: savings adjusted by %.3f to balance", h, d))
        end
    end
    rt, ct = totals()
    allacc = union(Set(keys(rt)), Set(keys(ct)))
    gap = maximum(abs(get(rt, a, 0.0) - get(ct, a, 0.0)) for a in allacc)
    worst = first(sort([(abs(get(rt, a, 0.0) - get(ct, a, 0.0)), a) for a in allacc]; rev=true), 6)
    blog(@sprintf("SDGSIM SAM: %d accounts, %d nonzero cells, max imbalance %.6f", length(allacc), length(N), gap))
    gap > 1 && blog("  largest imbalances: " * join([@sprintf("%s %.1f", a, d) for (d, a) in worst], ", "))
    return N, priv, rt
end

# ----------------------------------------------------------------------------- data access
function readcsv(name)
    p = joinpath(DATA, name)
    isfile(p) || return DataFrame()
    return CSV.read(p, DataFrame; stringtype=String)
end
online(sheet) = readcsv("SL-$sheet.csv")

function series(df, code)
    out = Dict{Int,Float64}()
    nrow(df) == 0 && return out
    for r in eachrow(df)
        (ismissing(r.indicator_code) || r.indicator_code != code) && continue
        (ismissing(r.value) || isnan(r.value)) && continue
        out[Int(r.year)] = Float64(r.value)
    end
    return out
end

"value for year, else the closest year within maxgap (returns value, year)"
function near(ser, year, maxgap=3)
    isempty(ser) && return nothing, nothing
    best = first(sort(collect(keys(ser)); by=y -> (abs(y - year), -y)))
    abs(best - year) <= maxgap && return ser[best], best
    return nothing, nothing
end

"first row of the calibration summary whose target contains pat (case-insensitive)"
function calrow(cal, pat)
    for r in eachrow(cal)
        !ismissing(r.target) && occursin(lowercase(pat), lowercase(r.target)) && return r
    end
    return nothing
end

# ----------------------------------------------------------------------------- general data
function build_general(N, priv)
    W = WB("general", "Sierra Leone 2017"; who="Sierra Leone data")
    Ng(k) = get(N, k, 0.0)
    acc = sort!(collect(union(Set(k[1] for k in keys(N)), Set(k[2] for k in keys(N)))))
    gov = ["ogov", "inftrns", "infwat", "infagr", "infenr", "edupg", "edusg", "edutg", "healthg"]
    A = vcat(["a-" * s for s in priv], ["a-edung", "a-healthng"], ["a-" * g for g in gov])
    C = ["c-" * a[3:end] for a in A]
    agr = [s for s in priv if s in split("maiz rice ocer cass ipot spot mato oils bean vege frui expc catt poul oliv fore fish")]
    ind = [s for s in priv if s in split("mine meat prfi prgr feed prfd bvtb text wood fuel chem mach furn oman util cons")]
    man = [s for s in ind if !(s in ("mine", "util", "cons"))]
    sern = vcat([s for s in priv if !(s in agr) && !(s in ind)], ["edung", "healthng"])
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
    ac = unique(vcat(A, C, F, ["h-rur", "h-urb", "gov", "row", "tax-com", "tax-imp", "tax-dir", "marg-d",
                               "cap-ngov", "cap-gov", "cap-row"], INV, ["dstk"], extra))
    acs = Set(ac)
    append!(ac, [a for a in acc if !(a in acs)])
    # model labels of the SDGSIM global set (from the template), excluding the template's own SAM accounts
    _, tac = gdx_read(gdxcsv("uga17-general-data", "ac"))
    _, tsam = gdx_read(gdxcsv("uga17-general-data", "sam"))
    tsamacc = union(Set(r[1] for r in tsam), Set(r[2] for r in tsam))
    for r in tac
        x = r[1]
        if !(x in tsamacc) && !any(p -> startswith(x, p), ("a-", "c-", "f-lab-", "f-cap", "inv-")) && !(x in ac)
            push!(ac, x)
        end
    end
    B = string(BASE)
    # ---- time sets
    s = sym!(W, "t11", "set", ["t11"], "all years (incl. years before the simulation period)", "model template")
    foreach(y -> add!(s, string(y)), T11)
    s = sym!(W, "t1", "set", ["t11"], "all potential years for model simulations", "model template")
    foreach(y -> add!(s, string(y)), YEARS)
    s = sym!(W, "t2", "set", ["t1"], "auxiliary time set identical to t as defined initially", "model template")
    foreach(y -> add!(s, string(y)), BASE:2040)
    s = sym!(W, "tminrep", "set", ["t1"], "first year in standard reports", "set to 2022 (assumption)", true)
    add!(s, "2022")
    s = sym!(W, "tmaxrep", "set", ["t1"], "last year in standard reports", "set to 2030 (assumption)", true)
    add!(s, "2030")
    s = sym!(W, "tpovdata", "set", ["t1"], "year of the poverty data", "SLIHS 2018")
    add!(s, "2018")
    # ---- account sets
    s = sym!(W, "ac", "set", ["*"], "global set: SAM accounts and model labels", "SAM 2017 restructured + SDGSIM labels")
    foreach(a -> add!(s, a), ac)
    function sset(name, items, desc, dom="ac", src="SAM 2017 restructured")
        s = sym!(W, name, "set", [dom], desc, src)
        foreach(x -> add!(s, x), items)
        return s
    end
    sset("a", A, "activities")
    sset("aprv", vcat(["a-" * x for x in priv], ["a-edung", "a-healthng"]), "private activities")
    sset("aagr", ["a-" * x for x in agr], "agricultural activities (report set)", "a")
    sset("aind", ["a-" * x for x in ind], "industrial activities (report set)", "a")
    sset("aindmin", ["a-mine"], "mining (report set)", "a")
    sset("aindman", ["a-" * x for x in man], "manufacturing (report set)", "a")
    sset("asernongov", ["a-" * x for x in sern], "non-government services (report set)", "a")
    sset("c", C, "commodities")
    sset("cagr", ["c-" * x for x in agr], "agricultural commodities (report set)", "c")
    sset("cind", ["c-" * x for x in ind], "industrial commodities (report set)", "c")
    sset("cindmin", ["c-mine"], "mining commodities (report set)", "c")
    sset("cindman", ["c-" * x for x in man], "manufactured commodities (report set)", "c")
    sset("csernongov", ["c-" * x for x in sern], "non-government services (report set)", "c")
    sset("f", F, "factors")
    sset("flab", vcat(F_lab, ["f-lab"]), "labour (by highest education cycle completed) and the labour aggregate", "f")
    sset("fcap", vcat(["f-capprv"], F_gcap), "capital", "f")
    sset("fcapgov", F_gcap, "government capital", "f")
    sset("fcapgovinf2", F_gcap, "government capital (infrastructure-type treatment)", "f")
    sset("ins", ["h-rur", "h-urb", "gov", "row"], "institutions")
    sset("h", ["h-rur", "h-urb"], "households (SLIHS 2018 rural / urban)", "ins")
    sset("hrur", ["h-rur"], "rural households", "h")
    sset("insgov", ["gov"], "government", "ins")
    sset("insngov", ["ngov"], "non-government (aggregate)", "ac")
    sset("insrow", ["row"], "rest of the world", "ins")
    sset("tacd", ["marg-d"], "domestic trade and transport margins")
    sset("tax", ["tax-com", "tax-imp", "tax-dir"], "tax accounts")
    sset("taximp", ["tax-imp"], "import tariffs", "tax")
    sset("taxcom", ["tax-com"], "sales tax / GST on commodities", "tax")
    sset("capins", ["cap-ngov", "cap-gov", "cap-row"], "capital accounts of institutions")
    for (nm, dom, d) in (("ced", "c", "commodities with export demand elasticity"), ("cencet", "c", "commodities not in CET"),
                         ("ghg", "ac", "greenhouse gases"), ("insngo", "ins", "non-government organisations"),
                         ("intdomrow", "ac", "interest payments"), ("tace", "ac", "export margins"), ("tacm", "ac", "import margins"),
                         ("taxexp", "tax", "export taxes"), ("taxva", "tax", "value-added taxes on factors"),
                         ("taxact", "tax", "activity taxes"), ("taxvac", "tax", "VAT on commodities"), ("subcom", "ac", "commodity subsidies"),
                         ("capfin", "ac", "financial capital accounts"), ("fcapgovinf", "f", "government infrastructure capital (special)"))
        sset(nm, String[], d * " (none in this dataset)", dom)
    end
    sset("hpovcpi", ["h-rur"], "household whose CPI determines changes in the poverty line", "h")
    sym!(W, "mhpov", "set", ["ac", "ac"], "household aggregation for poverty reports (none)", "-")
    sset("inv", INV, "investment by capital type")
    sset("dstk", ["dstk"], "stock change")
    # ---- mappings
    s = sym!(W, "mfcapinv", "set", ["ac", "ac"], "capital stock -> investment account", "SDGSIM convention")
    add!(s, ("f-capprv", "inv-prv"))
    foreach(g -> add!(s, ("f-cap" * g, "inv-" * g)), gov)
    s = sym!(W, "mactinv", "set", ["ac", "ac"], "activity -> investment account (capital used)", "SDGSIM convention")
    for a in A
        g = a[3:end]
        add!(s, (a, g in gov ? "inv-" * g : "inv-prv"))
    end
    s = sym!(W, "mfacnest", "set", ["ac", "ac"], "labour types nested in the labour aggregate", "SDGSIM convention")
    foreach(f -> add!(s, (f, "f-lab")), F_lab)
    sym!(W, "mapaggreg", "set", ["ac", "ac"], "aggregation of accounts (none)", "-")
    # ---- SAM
    scale = 1.0
    s = sym!(W, "sam", "par", ["ac", "ac"], "Social accounting matrix 2017 in SDGSIM format (million old Leones)",
             "SL SAM 2017 (2017 SUT) restructured: government services by function and level (MDA budget), labour by " *
             "education, enterprise account removed, capital account by institution and investment type")
    rowset = Set(k[1] for k in keys(N))
    for r in [x for x in ac if x in rowset]
        for c in [x for x in ac if haskey(N, (r, x))]
            add!(s, (r, c), pyround(N[(r, c)] * scale, 6))
        end
    end
    for k in s.keys
        (k[1] in ASSUMED_CELLS || k[2] in ASSUMED_CELLS) && push!(s.red, k)
    end
    # ---- growth, closures, rules
    pm = online("Poverty-Macro")
    g = series(pm, "NY.GDP.MKTP.KD.ZG")
    s = sym!(W, "gdpgrw", "par", ["t1"], "real GDP growth at factor cost (%/100)", "WDI NY.GDP.MKTP.KD.ZG 2018-2024; later years assumption 4.5%")
    for y in BASE+1:2040
        haskey(g, y) ? add!(s, string(y), pyround(g[y] / 100, 5)) : add!(s, string(y), 0.045; red=true)
    end
    s = sym!(W, "tfp010", "par", ["a", "t1"], "TFP index in the base year", "model convention")
    foreach(a -> add!(s, (a, B), 1), A)
    s = sym!(W, "tfpelastrd0", "par", ["a", "t1"], "elasticity of TFP with respect to trade", "template default", true)
    foreach(a -> add!(s, (a, B), 0.001), A)
    s = sym!(W, "mtfp0", "par", ["a", "f"], "TFP depends on public capital (value = relative strength)",
             "SDGSIM convention: other government, transport and energy capital raise TFP in all private activities; " *
             "agricultural public capital (irrigation, research, extension, fisheries) in agriculture only (assumption)")
    for a in vcat(["a-" * x for x in priv], ["a-edung", "a-healthng"])
        add!(s, (a, "f-capogov"), 1)
        add!(s, (a, "f-capinftrns"), 1)
        add!(s, (a, "f-capinfenr"), 1; red=true)
        a[3:end] in agr && add!(s, (a, "f-capinfagr"), 1; red=true)
    end
    for (nm, v, d) in (("govclos0", 1, "government closure (1 = domestic taxes scaled)"), ("siclos0", 5, "savings-investment closure"),
                       ("rowclos0", 1, "rest-of-world closure (flexible exchange rate)"))
        s = sym!(W, nm, "par", ["t1"], d, "template default", true)
        add!(s, B, v)
    end
    s = sym!(W, "govspndrule0", "par", ["ac", "t1"], "government spending rules (2 = share of GDP)", "template default", true)
    for g_ in gov
        add!(s, ("c-" * g_, B), 2)
        add!(s, ("f-cap" * g_, B), 2)
    end
    foreach(x -> add!(s, (x, B), 2), ("trngovgov", "subcomz", "trrowgov"))
    s = sym!(W, "govrecrule0", "par", ["ac", "t1"], "government receipt rules (2 = share of GDP)", "template default", true)
    for (x, v) in (("tax-com", 2), ("tax-imp", 2), ("tax-dir", 2), ("trgovrow", 2), ("trgovngov", 1), ("ndfgov", 2), ("nffgov", 2))
        add!(s, (x, B), v)
    end
    s = sym!(W, "ngovpayrule0", "par", ["ac", "t1"], "non-government payment rules", "template default", true)
    foreach(x -> add!(s, (x, B), 2), ("trngovrow", "trfacrow", "nffngov", "fdiz", "dkngov"))
    s = sym!(W, "facclos0", "par", ["f", "t1"], "factor market closures (2 = endogenous unemployment, 1 = full employment)", "template default", true)
    foreach(f -> add!(s, (f, B), 2), F_lab)
    foreach(f -> add!(s, (f, B), 1), ("f-capprv", "f-land"))
    s = sym!(W, "govinv0", "par", ["f", "t11"], "government investment by capital type in the years before the base year (million Le)",
             "2017 = SAM public investment by function; earlier years back-cast at 5.5% real growth", true)
    for g_ in gov
        v17 = pysum(v for ((r, c), v) in N if r == "inv-" * g_)
        for y in 2013:2017
            add!(s, ("f-cap" * g_, string(y)), pyround(v17 / 1.055^(2017 - y), 3))
        end
    end
    s = sym!(W, "govsergrw", "par", ["c"], "real growth of government services (reference path)", "template default", true)
    foreach(g_ -> add!(s, "c-" * g_, 0.055), gov)
    s = sym!(W, "deprcap", "par", ["f", "t1"], "depreciation rates", "template default", true)
    add!(s, ("f-capprv", B), 0.045)
    foreach(g_ -> add!(s, ("f-cap" * g_, B), 0.035), gov)
    # ---- population
    pop = online("Population")
    grp = Dict{Int,Dict{Int,Float64}}()
    for lo in 0:5:75
        code = @sprintf("SP.POP.%02d%02d", lo, lo + 4)
        fe, ma = series(pop, code * ".FE"), series(pop, code * ".MA")
        grp[lo] = Dict(y => (get(fe, y, 0.0) + get(ma, y, 0.0)) / 1000 for y in union(keys(fe), keys(ma)))
    end
    tot = Dict(y => v / 1000 for (y, v) in series(pop, "SP.POP.TOTL"))
    lastyr = maximum(keys(tot))
    function proj(d, y)
        haskey(d, y) && return d[y]
        ys = sort!(collect(keys(d)))
        length(ys) < 6 && return nothing
        g5 = (d[ys[end]] / d[ys[end-5]])^0.2 - 1
        v = d[ys[end]]
        for yy in ys[end]+1:y
            v *= 1 + max(g5 - 0.0004 * (yy - ys[end]), 0.003)
        end
        return v
    end
    surv = readcsv("sln-survey-summary.csv")
    rshare = Float64(surv[surv.area.=="rural", :population][1]) / Float64(sum(surv.population))
    s = sym!(W, "pop0", "par", ["ac", "t11"], "population ('000) by household, age cohort and total",
             "WDI SP.POP.TOTL and 5-year age groups (2017-$lastyr); projections (red) continue recent growth, slowing 0.04 pp a year; " *
             "single-year cohorts = 5-year groups / 5; rural/urban split SLIHS 2018")
    for y in YEARS
        g5(lo) = proj(grp[lo], y)
        red = y > lastyr
        T = proj(tot, y)
        ys = string(y)
        add!(s, ("total", ys), pyround(T, 3), red)
        add!(s, ("agelab", ys), pyround(pysum(g5(lo) for lo in 15:5:60), 3), red)
        add!(s, ("ageg1", ys), pyround(g5(5) / 5, 3), red)
        add!(s, ("agep", ys), pyround(g5(5) * 4 / 5 + g5(10) * 2 / 5, 3), red)
        add!(s, ("ageplast", ys), pyround(g5(10) / 5, 3), red)
        add!(s, ("ages", ys), pyround(g5(10) * 3 / 5 + g5(15) * 3 / 5, 3), red)
        add!(s, ("ageslast", ys), pyround(g5(15) / 5, 3), red)
        add!(s, ("aget", ys), pyround(g5(15) * 2 / 5 + g5(20) * 2 / 5, 3), red)
        add!(s, ("agetlast", ys), pyround(g5(20) / 5, 3), red)
        add!(s, ("agelabent", ys), pyround(g5(15) / 5, 3), red)
        if y == BASE
            add!(s, ("h-rur", ys), pyround(T * rshare, 3))
            add!(s, ("h-urb", ys), pyround(T * (1 - rshare), 3))
        end
    end
    # ---- labour
    lab = online("Labour")
    lf, _ = near(series(lab, "SL.TLF.TOTL.IN"), BASE)
    cal = readcsv("SL-Calibration-summary.csv")
    calv(name, default) = (r = calrow(cal, name); r === nothing ? default : Float64(r.value))
    ilo = (calv("less than basic", 64.1) + calv("education: basic", 23.7), calv("intermediate", 10.7), calv("advanced", 1.5))
    sh_n, sh_s, sh_t = 0.76, 0.19, 0.05
    push!(ASSUMPTIONS, ("Labour by education", pyfmt("employment shares f-labn/f-labs/f-labt = 0.76/0.19/0.05 (illustrative; ILOSTAT " *
                        "2018 labour force by education %.1f/%.1f/%.1f%%) - replace with SLIHS 2018 / LFS microdata", ilo...)))
    tot_sh = sh_n + sh_s + sh_t
    ue = ["f-labn" => 0.03, "f-labs" => 0.08, "f-labt" => 0.07]
    emp = Dict("f-labn" => lf * sh_n / tot_sh / 1000 * (1 - 0.03), "f-labs" => lf * sh_s / tot_sh / 1000 * (1 - 0.08),
               "f-labt" => lf * sh_t / tot_sh / 1000 * (1 - 0.07))
    s = sym!(W, "qfbase0", "par", ["f", "a"], "employment by labour type and activity ('000 workers, 2017)",
             "labour force WDI SL.TLF.TOTL.IN $(lf === nothing ? 0 : trunc(Int, lf)); education shares ILOSTAT 2018; distributed across activities by wage bill " *
             "(i.e. equal wages within a labour type - assumption)")
    for f in F_lab
        wb_ = [a => Ng((f, a)) for a in A]
        tw = pysum(last.(wb_))
        for (a, v) in wb_
            v > 0 && add!(s, (f, a), pyround(emp[f] * v / tw, 4); red=true)
        end
    end
    s = sym!(W, "uerat00", "par", ["f"], "unemployment rate by labour type, base year", "placeholder (WDI total unemployment ~3-5%)", true)
    foreach(((f, v),) -> add!(s, f, v), ue)
    s = sym!(W, "ueratmin", "par", ["f", "t1"], "minimum unemployment rate", "template default", true)
    foreach(f -> add!(s, (f, B), 0.02), F_lab)
    s = sym!(W, "wfreselas", "par", ["f", "ac"], "reservation wage elasticities", "template default", true)
    for f in F_lab
        add!(s, (f, "uerat"), -0.5)
        add!(s, (f, "cpi"), 1)
    end
    s = sym!(W, "qfacgrw0", "par", ["f", "t1"], "growth of labour and land supply", "labour = growth of the 15-64 population (WDI/projection); land 1% (assumption)")
    p0 = W.syms["pop0"]
    agelab = Dict(parse(Int, k[2]) => p0.vals[k] for k in p0.keys if k[1] == "agelab")
    for y in BASE+1:2040
        gr = agelab[y] / agelab[y-1] - 1
        foreach(f -> add!(s, (f, string(y)), pyround(gr, 5); red=y > lastyr), F_lab)
        add!(s, ("f-land", string(y)), 0.01; red=true)
    end
    # ---- elasticities
    _, recs = gdx_read(gdxcsv("SL-SAM57-2017-model", "TRADELAS"))
    trd = Dict((r[1], lowercase(r[2])) => parse(Float64, r[3]) for r in recs)
    s = sym!(W, "tradelas", "par", ["c", "ac"], "Armington (sigmaq) and CET (sigmat) elasticities",
             "SL CGE model (IFPRI template values); government services and split sectors: 2 (assumption)", true)
    for c in C
        code = "c" * c[3:end]
        foreach(e -> add!(s, (c, e), get(trd, (code, e), 2.0)), ("sigmat", "sigmaq"))
    end
    _, recs = gdx_read(gdxcsv("SL-SAM57-2017-model", "PRODELASTAB"))
    pe = Dict(r[1] => parse(Float64, r[3]) for r in recs if uppercase(r[2]) == "PRODELAS")
    s = sym!(W, "prodelasva", "par", ["a"], "elasticity of substitution between factors (value added)", "SL CGE model (IFPRI template values)", true)
    foreach(a -> add!(s, a, get(pe, "a" * a[3:end], 0.7)), A)
    s = sym!(W, "prodelasva2", "par", ["f", "a"], "elasticity of substitution among labour types", "template default", true)
    foreach(a -> add!(s, ("f-lab", a), 3.1), A)
    les = readcsv("sln-les-parameters.csv")
    el = Dict((r.area, r.group) => Float64(r.elasticity) for r in eachrow(les))
    food = setdiff(Set(vcat(agr, ["meat", "prfi", "prgr", "prfd", "bvtb", "feed"])), Set(["fore", "expc"]))
    s = sym!(W, "leselas1", "par", ["c", "h"], "LES expenditure elasticities by commodity and household",
             "SLIHS 2018 Working-Leser Engel curves by group (food, health+education, housing, durables, other) mapped to commodities")
    for c in C
        code = c[3:end]
        code in gov && continue
        grp_ = code in food ? "food" : code in ("edung", "healthng") ? "hlthedu" : code in ("real", "util") ? "housing" :
               code in ("mach", "furn") ? "durables" : "other"
        for (h, area) in (("h-rur", "rural"), ("h-urb", "urban"))
            add!(s, (c, h), pyround(el[(area, grp_)], 4))
        end
    end
    s = sym!(W, "frisch", "par", ["h"], "Frisch parameter (LES)", "SLIHS 2018 per-capita consumption, Lluch-Powell-Williams: -36*cpc^-0.36")
    for r in eachrow(surv)
        add!(s, r.area == "rural" ? "h-rur" : "h-urb", Float64(r.frisch))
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
    s = sym!(W, "povdata", "par", ["h", "ac"], "poverty headcount and Gini by household group (2018)", "SLIHS 2018 microdata (official national line)")
    for r in eachrow(surv)
        h = r.area == "rural" ? "h-rur" : "h-urb"
        add!(s, (h, "p0"), Float64(r.poverty_p0))
        add!(s, (h, "gini"), Float64(r.gini))
        add!(s, (h, "group"), h == "h-rur" ? 1 : 2)
        add!(s, (h, "numobs"), Int(r.obs))
    end
    # ---- finance, misc
    s = sym!(W, "debt00", "par", ["ac", "ac"], "initial debt stocks (switches)", "template default", true)
    foreach(k -> add!(s, k, 1), (("row", "gov"), ("row", "ngov"), ("ngov", "gov")))
    s = sym!(W, "fintrat0", "par", ["ac", "t1"], "interest rate on foreign government debt", "template default (concessional 1.5%)", true)
    foreach(y -> add!(s, ("gov", string(y)), 0.015), BASE:2040)
    s = sym!(W, "gintrat0", "par", ["ac", "t1"], "interest rate on domestic debt", "assumption 10% (Sierra Leone T-bill rates were higher)", true)
    foreach(y -> add!(s, ("ngov", string(y)), 0.10), BASE:2040)
    s = sym!(W, "shrndfgms0", "par", ["t1"], "share of domestic financing from money creation", "template default", true)
    add!(s, B, 0.01)
    gdp = pysum(v for ((r, c), v) in N if r in ("f-labn", "f-labs", "f-labt", "f-capprv", "f-land")) +
          pysum(v for ((r, c), v) in N if r in ("tax-com", "tax-imp"))
    exr = 7384.0
    s = sym!(W, "miscdata", "par", ["ac"], "miscellaneous data", "GDP per capita from the SAM and WDI population; exchange rate 2017 (old Le/US\$)")
    for (k, v, red) in (("tfplagtrd", 10, true), ("shrdkgov", 0.25, true), ("prodelasva", 0.7, true), ("prodelasva2", 0.8, true),
                        ("grwexpeclag", 2, true), ("gdppcdol", pyround(gdp * 1e6 / (proj(tot, 2017) * 1000) / exr, 2), false),
                        ("exr00dol", exr, false), ("netprfrat", 0.1, true))
        add!(s, k, v, red)
    end
    s = sym!(W, "scaling0", "par", ["ac"], "scaling of SAM values and labour quantities", "model setting")
    add!(s, "sam", 1e-4)
    add!(s, "qlab", 0.1)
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
                          ("shrhome", ["c", "h", "ac"], "home consumption shares"), ("hhdsurvey", ["ac", "ac"], "household survey records for the poverty module (none: lognormal approach)"),
                          ("debtgrw", ["ac", "ac", "t1"], "growth of debt stocks"))
        sym!(W, nm, "par", dims, d, "empty (model defaults)")
    end
    return W, ac
end

# ----------------------------------------------------------------------------- SDG data
function build_sdg(ac)
    W = WB("sdg", "Sierra Leone 2017"; who="Sierra Leone data")
    edu = ["c-edupg" => "primary (6 years)", "c-edusg" => "secondary (JSS 3 + SSS 3 years)", "c-edutg" => "tertiary (4 years)"]
    cal = readcsv("SL-Calibration-summary.csv")
    ed = online("Education")
    hl = online("Health")
    wa = online("WASH")
    calv(pat, default) = (r = calrow(cal, pat); r === nothing ? (default, nothing, "assumption") : (Float64(r.value), Int(r.year), r.source))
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
    sset("cedu", first.(edu), "education cycles", "c")
    sset("cedup1", ["c-edupg"], "primary cycle", "c")
    sset("cedus", ["c-edusg"], "secondary cycle", "c")
    sset("cedut", ["c-edutg"], "tertiary cycle", "c")
    sset("grd", ["grd1", "grd2", "grd3", "grd4", "grd5", "grd6"], "grades within a cycle")
    u5 = series(hl, "SH.DYN.MORT")
    mm = series(hl, "SH.STA.MMRT")
    wt = series(wa, "SH.H2O.BASW.ZS")
    sn = series(wa, "SH.STA.BASS.ZS")
    s = sym!(W, "sdgkeyindic", "par", ["ac", "ac"], "SDG indicators: 1990, base year (2017) and goal",
             "WDI / UN IGME (U5MR), WHO MMEIG (MMR), JMP (water, sanitation) 2017; SLIHS 2018 poverty; goals = SDG targets (2030)")
    for (k, ser) in (("u5mr", u5), ("matmr", mm), ("watar", wt), ("sanar", sn))
        v, y = near(ser, BASE)
        v90, _ = isempty(ser) ? (nothing, nothing) : near(ser, 1990, 5)
        add!(s, (k, "baseyr"), pyround(v, 2))
        (v90 !== nothing && v90 != 0) && add!(s, (k, "1990"), pyround(v90, 2))
        goal = k in ("u5mr", "matmr") ? pyround(v * 0.5, 1) : pyround(v + 0.5 * (100 - v), 1)
        add!(s, (k, "goal"), goal; red=true)
        blog(@sprintf("SDG %s: base %.1f (%s), goal %.1f (illustrative)", k, v, y === nothing ? "None" : string(y), goal))
    end
    add!(s, ("p0", "baseyr"), 56.8)
    add!(s, ("p0", "goal"), 28.4; red=true)
    s = sym!(W, "ext_sdg0", "par", ["sdg"], "extreme (best attainable) values for mortality indicators", "template default", true)
    add!(s, "u5mr", 2.5)
    add!(s, "matmr", 3)
    s = sym!(W, "trgyrsdg", "set", ["ac", "ac", "t1"], "target years for the calibration of the logistic functions", "template", true)
    foreach(k -> add!(s, (k, "dummy", "2030")), ("u5mr", "matmr", "watar", "sanar"))
    EB = (("neting1", "c-edupg"), ("prom", "c-edupg"), ("prom", "c-edusg"), ("prom", "c-edutg"), ("grdcont", "c-edusg"), ("grdcont", "c-edutg"))
    foreach(((b, c),) -> add!(s, (b, c, "2030")), EB)
    el = ["u5mr" => ["c-healthg" => -0.5, "f-capinftrns" => -0.048, "qhpc" => -0.2, "watar" => -0.097, "sanar" => -0.097],
          "matmr" => ["c-healthg" => -0.5, "f-capinftrns" => -0.048, "qhpc" => -0.2, "watar" => -0.086, "sanar" => -0.086],
          "watar" => ["c-infwat" => 0.7, "f-capinftrns" => 0.1, "qhpc" => 0.2],
          "sanar" => ["c-infwat" => 0.7, "f-capinftrns" => 0.1, "qhpc" => 0.2]]
    eel = ["edu-qual" => 1, "f-capinftrns" => 0.1, "qhpc" => 0.5, "u5mr" => 0.1]
    s = sym!(W, "sdgelas", "par", ["ac", "ac", "ac"], "elasticities of the SDG and education indicators with respect to their determinants",
             "MAMS literature defaults (template) - ASSUMPTION: replace with Sierra Leone estimates", true)
    for (k, d) in el, (dd, v) in d
        add!(s, (k, "dummy", dd), v)
    end
    for (b, c, wp) in (("neting1", "c-edupg", 0.001), ("prom", "c-edupg", 0.001), ("prom", "c-edusg", 0.2), ("prom", "c-edutg", 0.2),
                       ("grdcont", "c-edusg", 0.2), ("grdcont", "c-edutg", 0.2))
        foreach(((dd, v),) -> add!(s, (b, c, dd), v), eel)
        add!(s, (b, c, "wage-prem"), wp)
    end
    enr = ["c-edupg" => series(ed, "SE.PRM.ENRL"), "c-edusg" => series(ed, "SE.SEC.ENRL"), "c-edutg" => series(ed, "SE.TER.ENRL")]
    s = sym!(W, "qenr00", "par", ["c"], "number enrolled by cycle in the base year ('000)", "WDI / UIS enrolment (nearest year to 2017)")
    for (c, ser) in enr
        v, y = near(ser, BASE, 6)
        if v !== nothing && v != 0
            add!(s, c, pyround(v / 1000, 3); red=(y != BASE))
        else
            add!(s, c, Dict("c-edupg" => 1300.0, "c-edusg" => 700.0, "c-edutg" => 45.0)[c]; red=true)
        end
    end
    s = sym!(W, "yrcyc", "par", ["c"], "years in each school cycle", "UIS official durations (primary 6, secondary 3+3); tertiary 4 (assumption)")
    add!(s, "c-edupg", 6)
    add!(s, "c-edusg", 6)
    add!(s, "c-edutg", 4; red=true)
    s = sym!(W, "shrenr00", "par", ["c", "ac"], "base-year share of enrolment by grade", "geometric decline by grade (assumption: no grade data for Sierra Leone)", true)
    for (c, n, dec) in (("c-edupg", 6, 0.92), ("c-edusg", 6, 0.88), ("c-edutg", 4, 0.85))
        w = [dec^Float64(i) for i in 0:n-1]
        for i in 1:n
            add!(s, (c, "grd$i"), pyround(w[i] / pysum(w), 4))
        end
    end
    rep_p = calv("Repetition rate primary", 5.9)[1] / 100
    rep_s = calv("Repetition rate lower secondary", 2.4)[1] / 100
    trans = calv("Transition rate", 90.5)[1] / 100
    s = sym!(W, "shredu0", "par", ["ac", "c", "t11"], "student behaviour rates in the base year (entry, promotion, repetition, dropout, continuation)",
             @sprintf("UIS / WDI: repetition primary %.3f, lower secondary %.3f, transition primary->secondary %.3f; other rates derived or assumed (red)",
                      rep_p, rep_s, trans))
    y = string(BASE)
    add!(s, ("neting1", "c-edupg", y), 0.92; red=true)
    add!(s, ("rep", "c-edupg", y), pyround(rep_p, 4))
    add!(s, ("rep", "c-edusg", y), pyround(rep_s, 4))
    add!(s, ("rep", "c-edutg", y), 0.03; red=true)
    add!(s, ("dropout", "c-edupg", y), 0.06; red=true)
    add!(s, ("dropout", "c-edusg", y), 0.08; red=true)
    add!(s, ("dropout", "c-edutg", y), 0.10; red=true)
    for (c, _) in edu
        r = Dict(k[1] => s.vals[k] for k in s.keys if k[2] == c && k[1] in ("rep", "dropout"))
        add!(s, ("prom", c, y), pyround(1 - r["rep"] - r["dropout"], 4))
    end
    add!(s, ("grdcont", "c-edusg", y), pyround(trans, 4))
    add!(s, ("grdcont", "c-edutg", y), 0.30; red=true)
    add!(s, ("grdexit", "c-edusg", y), pyround(1 - trans, 4))
    add!(s, ("grdexit", "c-edutg", y), 0.70; red=true)
    s = sym!(W, "mchdc", "set", ["ac", "ac"], "government service -> private complement (household demand)", "SDGSIM convention")
    add!(s, ("c-healthg", "c-healthng"))
    foreach(((c, _),) -> add!(s, (c, c)), edu)
    s = sym!(W, "mflabc", "set", ["f", "c"], "labour type -> highest education cycle completed", "SDGSIM convention")
    add!(s, ("f-labn", "c-edupg"))
    add!(s, ("f-labs", "c-edusg"))
    add!(s, ("f-labt", "c-edutg"))
    s = sym!(W, "mwageprem", "set", ["c", "f", "f"], "wage premium relevant for the decision to continue", "SDGSIM convention")
    add!(s, ("c-edupg", "f-labs", "f-labn"))
    add!(s, ("c-edusg", "f-labs", "f-labn"))
    add!(s, ("c-edutg", "f-labt", "f-labs"))
    s = sym!(W, "mcedugrdlabent", "set", ["c", "ac"], "grade after which students leaving the cycle join the labour force", "assumption (JSS 3)", true)
    add!(s, ("c-edusg", "grd3"))
    s = sym!(W, "shrlabent0", "par", ["c", "t1"], "labour-force entry share of those leaving a cycle", "template default", true)
    add!(s, ("c-edusg", y), 0.9)
    add!(s, ("c-edutg", y), 0.985)
    s = sym!(W, "deprlab", "par", ["f", "t1"], "attrition of the labour force (retirement, mortality)", "template default", true)
    foreach(((f, v),) -> add!(s, (f, y), v), (("f-labn", 0.03), ("f-labs", 0.025), ("f-labt", 0.02)))
    s = sym!(W, "sdgscen", "par", ["ac", "ac", "ac"], "determinant values at which the goal would be reached (logistic calibration)",
             "template default (MAMS) - ASSUMPTION", true)
    for k in ("u5mr", "matmr")
        for (dd, v) in (("c-healthg", k == "u5mr" ? 2.4 : 4.8), ("f-capinftrns", 1.886), ("qhpc", 2), ("watar", 2.561), ("sanar", 4.5))
            add!(s, (k, "dummy", dd), v)
        end
    end
    for k in ("watar", "sanar")
        foreach(((dd, v),) -> add!(s, (k, "dummy", dd), v), (("c-infwat", 4), ("f-capinftrns", 1.886), ("qhpc", 4.15)))
    end
    sk = W.syms["sdgkeyindic"]
    for k in sk.keys
        (k[2] == "goal" && k[1] != "p0") && add!(s, (k[1], "dummy", "goal"), sk.vals[k])
    end
    for ((b, c), gv) in ((("neting1", "c-edupg"), 0.99), (("prom", "c-edupg"), 0.95), (("prom", "c-edusg"), 0.94),
                         (("prom", "c-edutg"), 0.92), (("grdcont", "c-edusg"), 0.96), (("grdcont", "c-edutg"), 0.60))
        add!(s, (b, c, "goal"), gv)
    end
    for (b, c) in EB
        foreach(((dd, v),) -> add!(s, (b, c, dd), v), (("edu-qual", 3.25), ("f-capinftrns", 2.5), ("qhpc", 2.5), ("u5mr", 0.75), ("wage-prem", 1.1)))
    end
    for (nm, dims, d) in (("qenrnewoth0", ["c", "ac", "t1"], "other new entrants (e.g. adults) by grade"),
                          ("shrlabent20", ["f", "t1"], "labour-force participation of those leaving school"),
                          ("eduqualgrw", ["c", "t1"], "growth of education quality"), ("fpelas00", ["ac", "f", "a"], "productivity elasticities"),
                          ("sdgshr", ["ac", "ac", "ac"], "shares in composite determinants"))
        sym!(W, nm, "par", dims, d, "empty (model defaults)")
    end
    labels = Set{String}()
    for s in symbols(W), k in s.keys
        union!(labels, k)
    end
    return W, labels
end

# ----------------------------------------------------------------------------- main
function build_sierraleone(outdir::AbstractString)
    outdir = normpath(abspath(outdir))
    empty!(LOG); empty!(ASSUMPTIONS)
    N, priv, rt = build_sam()
    mkpath(outdir)
    Wg, ac = build_general(N, priv)
    Ws, labels = build_sdg(ac)
    acset = Wg.syms["ac"]
    years = Set(string(y) for y in T11)
    for x in sort!(collect(labels))
        (!haskey(acset, (x,)) && !(x in years) && x != "dummy") && add!(acset, x)
    end
    haskey(acset, ("dummy",)) || add!(acset, "dummy")
    write_wb(Wg, joinpath(outdir, "$PFX-general-data.xlsx"))
    write_wb(Ws, joinpath(outdir, "$PFX-sdg-data.xlsx"))
    txt = "Sierra Leone SDGSIM dataset - build log\n\n" * join(LOG, "\n") * "\n\nASSUMPTIONS (shown in red in the workbooks)\n" *
          join(["- $k: $v\n" for (k, v) in ASSUMPTIONS])
    write(joinpath(outdir, "$PFX-build-log.txt"), replace(txt, "\n" => "\r\n"))     # Python text mode on Windows: CRLF
    println("done")
    return outdir
end

end # module

if abspath(PROGRAM_FILE) == @__FILE__
    using .SierraLeoneBuilder
    build_sierraleone(length(ARGS) >= 1 ? ARGS[1] :
                      joinpath(dirname(@__DIR__), "countries", "SierraLeone", "datasets"))
end
