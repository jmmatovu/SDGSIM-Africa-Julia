# Distributive analysis (DASP) of the simulated households: runs all modules of Dasp on the results of the microsimulation
# (port of sdgsim/dasp_report.py; same files, same texts).
#
# Input  (written by the microsimulation in its result folder):
#     dasp_data.csv      one row per household: area, region, household size, weight, poverty line, budget shares and, for every
#                        scenario and year, the welfare "y|scenario|year" and (surveys with persons) the income by source
#     dasp_weights.csv   population growth factor by scenario, year and household type
#     dasp_meta.json     country, survey, years, scenarios
# Output (same folder):
#     dasp_index.csv     the analyses: id, module, command, title, kind (table / curve / surface), axis titles, chart column, note
#     dasp_tables.csv    id, variant, dist, row, col, value
#     dasp_curves.csv    id, variant, dist, series, x, y, lb, ub
#     dasp_notes.csv     id, variant, dist, text (for example the conclusion of a dominance test)
#     dasp_info.csv, dasp_info.json, dasp_log.txt, SDGSIM-DASP-<tag>.xlsx (tables; the charts are in the application)
module DaspReport

using CSV, XLSX, JSON3, Dates, Printf

Base.Experimental.@optlevel 1               # less time for compilation

using ..Dasp
using ..Dasp: Vec, Design, Grp, Table, Curve, NA, ksum, wsum, wq, gfmt

const P = Dasp
const MODULES = ["Inequality", "Poverty", "Curves", "Decomposition", "Dominance", "Polarization", "Pro-poor growth", "Targeting",
                 "Poverty elasticities", "Progressivity and incidence", "Tools", "Multidimensional"]
const OPTIONS = Pair{String,Any}["year" => nothing, "scenarios" => nothing, "modules" => nothing, "line_factor" => 1.0, "epsilon" => [0.5, 1.0],
    "theta" => [0, 1, 2], "relative_line" => 0.6, "der_alpha" => [0.5, 1.0], "partition" => 5, "transfer_pct" => 1.0, "cutoff_k" => 0.4, "grid" => 50]
const CONS = ["food" => "Food", "hlthedu" => "Health and education", "housing" => "Housing and energy", "durables" => "Durables", "other" => "Other"]
const INC = ["wage" => "Wages", "farm" => "Farm income", "se" => "Non-farm self-employment", "oth" => "Other income"]

# id, module, DASP commands, title, kind, x axis, y axis, 45-degree line, chart column of a table, note
const CATALOG = [
    ("ineq", "Inequality", "igini, iatkinson, ientropy, icvar", "Inequality indices", "table", "", "", 0, "Estimate", ""),
    ("ineq_grp", "Inequality", "igini, ientropy", "Inequality by population group", "table", "", "", 0, "Estimate", ""),
    ("conc", "Inequality", "igini (ranking variable)", "Concentration coefficients of income sources and consumption groups", "table", "", "", 0,
     "Estimate", "Households are ranked by total welfare.  A negative coefficient means that the poor receive more than the rich."),
    ("pov", "Poverty", "ifgt, iwatts, isst", "Poverty indices", "table", "", "", 0, "Estimate",
     "Relative poverty lines are estimated from the sample; their standard errors include the uncertainty of the line."),
    ("pov_grp", "Poverty", "ifgt, iwatts, isst", "Poverty by population group", "table", "", "", 0, "Estimate", ""),
    ("lorenz", "Curves", "clorenz", "Lorenz curves", "curve", "Cumulated population share", "Cumulated welfare share", 1, "", ""),
    ("glorenz", "Curves", "clorenz (generalized, absolute)", "Generalized and absolute Lorenz curves", "curve", "Cumulated population share", "Welfare", 0, "", ""),
    ("cconc", "Curves", "clorenz (ranking variable)", "Concentration curves of income sources and consumption groups", "curve",
     "Population share, ranked by welfare", "Cumulated share", 1, "", ""),
    ("cfgt", "Curves", "cfgt", "FGT curves (poverty for every poverty line)", "curve", "Poverty line", "FGT index", 0, "", ""),
    ("cquantile", "Curves", "cquantile", "Quantile curves (Pen's parade)", "curve", "Percentile", "Welfare", 0, "", ""),
    ("cdensity", "Curves", "cdensity", "Density of welfare", "curve", "Welfare", "Density", 0, "", "Gaussian kernel."),
    ("ccdf", "Curves", "ccdf", "Cumulative distribution of welfare", "curve", "Welfare", "Population share below", 0, "", ""),
    ("dfgt", "Decomposition", "dfgt_group", "FGT poverty by groups: contributions", "table", "", "", 0, "Rel.Contr%", ""),
    ("dent", "Decomposition", "dentropy_group", "Generalized entropy: within and between groups", "table", "", "", 0, "Rel.Contr%", ""),
    ("dgini", "Decomposition", "dgini_group", "Gini by groups: within, between, overlap", "table", "", "", 0, "Rel.Contr%", ""),
    ("dsrc", "Decomposition", "dgini_source", "Gini by income source and consumption group", "table", "", "", 0, "Rel.Contr%", ""),
    ("dtc", "Decomposition", "dtcpov", "Transient and chronic poverty over the simulated years", "table", "", "", 0, "Estimate",
     "The periods are the simulated years of the same households along the scenario (not an observed panel)."),
    ("dompov", "Dominance", "dompov, dicfgt", "Poverty dominance: difference of FGT curves", "curve", "Poverty line", "Distribution 2 - distribution 1", 0, "", ""),
    ("domineq", "Dominance", "domineq, diclorenz", "Inequality and welfare dominance: difference of Lorenz curves", "curve", "Percentile",
     "Distribution 2 - distribution 1", 0, "", ""),
    ("dombd", "Dominance", "dombdpov", "Bidimensional poverty dominance: welfare and food consumption", "surface", "Poverty line of food consumption",
     "Poverty line of welfare", 0, "", "Difference of the share of people poor in both dimensions."),
    ("pola", "Polarization", "ipola, ipolfw", "Polarization indices", "table", "", "", 0, "Estimate", ""),
    ("dipola", "Polarization", "dipola", "Polarization: alienation, identification, correlation", "table", "", "", 0, "Estimate", ""),
    ("gic", "Pro-poor growth", "gicur", "Growth incidence curves", "curve", "Percentile", "Growth of welfare", 0, "", ""),
    ("propoor", "Pro-poor growth", "ipropoor", "Pro-poor growth indices", "table", "", "", 0, "Estimate",
     "The growth is pro-poor if the Ravallion-Chen index or the poverty-equivalent growth rate (PEGR) exceeds the growth rate of the mean.  " *
     "Blank: undefined, because growth is too small to move anybody over the poverty line or some poor households have zero welfare."),
    ("cpprimal", "Pro-poor growth", "cpropoor (primal)", "Pro-poor curves: difference of FGT curves", "curve", "Poverty line", "Difference", 0, "",
     "The growth is pro-poor where the curve is below zero."),
    ("cpdual", "Pro-poor growth", "cpropoor (dual)", "Pro-poor curves: difference of quantiles", "curve", "Percentile", "Difference", 0, "",
     "The growth is pro-poor where the curve is above zero."),
    ("targ", "Targeting", "itargetg", "Impact on poverty of a transfer to a group", "table", "", "", 0, "Impact.pop", ""),
    ("ogt", "Targeting", "ogtpr", "Optimal allocation of a transfer budget over groups", "table", "", "", 0, "Opt.transfer", ""),
    ("elg", "Poverty elasticities", "efgt_growth", "Elasticity of poverty to growth", "table", "", "", 0, "Estimate", ""),
    ("eli", "Poverty elasticities", "efgt_gini", "Elasticity of poverty to inequality (Gini)", "table", "", "", 0, "Estimate", ""),
    ("ela", "Poverty elasticities", "efgt_ineq", "Elasticity of poverty to inequality: analytic and simulated", "table", "", "", 0, "Analytic", ""),
    ("elc", "Poverty elasticities", "efgt_comp", "Poverty impact and elasticity by component", "table", "", "", 0, "Elasticity", ""),
    ("prog_gain", "Progressivity and incidence", "iprog", "Progressivity of the gains of a scenario", "table", "", "", 0, "Estimate",
     "The gain (or loss) of welfare compared with base in the final year is treated as a transfer, ranked by welfare in base.  " *
     "If the mean gain is negative or close to zero the Kakwani index has no useful interpretation."),
    ("prog_src", "Progressivity and incidence", "iprog", "Progressivity of income sources", "table", "", "", 0, "Estimate",
     "Each source is treated as a transfer that is added to the rest of welfare."),
    ("cprog", "Progressivity and incidence", "cprog", "Progressivity curves", "curve", "Percentile", "Difference of curves", 0, "",
     "Progressive where the curve is above zero."),
    ("bian", "Progressivity and incidence", "bian", "Benefit incidence by quantile group", "table", "", "", 0, "Estimate",
     "Share of every quantile group of welfare in the gain of a scenario, an income source or a consumption group."),
    ("imbi", "Progressivity and incidence", "imbi", "Marginal benefit incidence (regions)", "table", "", "", 0, "Estimate", ""),
    ("imean", "Tools", "imean", "Mean welfare", "table", "", "", 0, "Estimate", ""),
    ("iprop", "Tools", "iprop", "Population by welfare class", "table", "", "", 0, "Estimate",
     "Classes by welfare in poverty lines: extreme poor < 0.5, poor 0.5-1, vulnerable 1-1.5, middle 1.5-3, upper > 3."),
    ("quinsh", "Tools", "quinsh", "Welfare shares of quantile groups", "table", "", "", 0, "Estimate", ""),
    ("af", "Multidimensional", "imdpov", "Multidimensional poverty (Alkire-Foster)", "table", "", "", 0, "Estimate", ""),
    ("af_dim", "Multidimensional", "imdpov", "Contribution of the dimensions to multidimensional poverty", "table", "", "", 0, "Estimate", ""),
    ("moda", "Multidimensional", "imoda", "Overlapping deprivations (MODA)", "table", "", "", 0, "Estimate", ""),
    ("mdi", "Multidimensional", "imdi", "Multidimensional inequality index", "table", "", "", 0, "Estimate", "Dimensions: the five consumption groups."),
    ("mdi_dim", "Multidimensional", "imdi", "Contribution of the dimensions to multidimensional inequality", "table", "", "", 0, "Estimate", ""),
    ("ungr", "Multidimensional", "ungroup", "Distribution rebuilt from decile shares (ungroup)", "curve", "Cumulated population share",
     "Cumulated welfare share", 1, "", "Test of the ungroup method: the simulated deciles are ungrouped into 1000 incomes."),
    ("ungr_gini", "Multidimensional", "ungroup, igini", "Gini of the households and of the ungrouped distribution", "table", "", "", 0, "Micro data", ""),
]

# ============================================================================================ data
const Named = Vector{Pair{String,Vec}}

"welfare of one scenario and year: y (welfare), x (welfare in the mean poverty line), f (growth factor), w (weight), income and consumption"
struct Dist
    s::String
    year::Int
    y::Vec
    x::Vec
    f::Vec
    w::Vec
    d::Design
    cons::Named
    inc::Named          # empty without persons
end

struct Data
    num::Dict{String,Vec}
    txt::Dict{String,Vector{String}}
    fac::Dict{Tuple{String,Int,String},Float64}
    n::Int
end

function Dist(D::Data, s, yr, zbar, persons)
    y = D.num["y|$s|$yr"]
    f = [get(D.fac, (s, yr, c), 1.0) for c in D.txt["cgehh"]]
    w = D.num["wgt"] .* f
    inc = Pair{String,Vec}[]
    if persons
        c = [D.num["$k|$s|$yr"] for (k, _) in INC]
        t = foldl((a, b) -> a .+ b, c)
        for (j, (_, l)) in enumerate(INC)
            push!(inc, l => [y[i] * (t[i] > 0 ? c[j][i] / t[i] : Float64(j == 4)) for i in eachindex(y)])
        end
    end
    Dist(s, yr, y, y .* (zbar ./ D.num["pline"]), f, w, Design(w), [l => y .* D.num["w_$k"] for (k, l) in CONS], inc)
end

const TEXT = (:hhid, :area, :region, :cgehh, :educ, :scenario)
_csv(f) = CSV.File(read(f); types=(_, nm) -> nm in TEXT ? String : Float64, missingstring=nothing, strict=true, pool=false, ntasks=1)

has_data(folder) = all(isfile(joinpath(folder, f)) for f in ("dasp_data.csv", "dasp_weights.csv", "dasp_meta.json"))

function load(folder)
    meta = JSON3.read(read(joinpath(folder, "dasp_meta.json"), String))
    d, w = _csv(joinpath(folder, "dasp_data.csv")), _csv(joinpath(folder, "dasp_weights.csv"))
    nm = propertynames(d)
    data = Data(Dict(String(k) => Vec(getproperty(d, k)) for k in nm if !(k in TEXT)),
                Dict(String(k) => Vector{String}(getproperty(d, k)) for k in nm if k in TEXT),
                Dict((String(r.scenario), Int(r.year), String(r.cgehh)) => r.factor for r in w), length(d))
    meta, data
end

# ============================================================================================ results
struct Out
    tables::Vector{Tuple{String,String,String,String,String,Float64}}
    curves::Vector{Tuple{String,String,String,String,Float64,Float64,Float64,Float64}}
    notes::Vector{NTuple{4,String}}
    used::Vector{String}
end
Out() = Out([], [], [], [])
_use(O, i) = i in O.used || push!(O.used, i)

function table!(O::Out, i, variant, dist, t::Table)
    _use(O, i)
    for (c, vs) in t.cols, (r, v) in zip(t.rows, vs)
        push!(O.tables, (i, variant, dist, r, c, v))
    end
end

"one row per (label, one-row Table)"
function rows!(O::Out, i, variant, dist, items)
    _use(O, i)
    for (lab, t) in items, (c, vs) in t.cols
        push!(O.tables, (i, variant, dist, lab, c, vs[end]))
    end
end

function curve!(O::Out, i, variant, dist, c::Curve, name="")
    _use(O, i)
    for (k, v) in c.series, j in eachindex(c.x)
        push!(O.curves, (i, variant, dist, name == "" ? k : name, c.x[j], v[j], c.lb === nothing ? NA : c.lb[j], c.ub === nothing ? NA : c.ub[j]))
    end
end

note!(O::Out, i, variant, dist, text) = push!(O.notes, (i, variant, dist, text))

# ============================================================================================ modules
"everything the modules need: distributions D, B (base in the year of analysis), pairs comp, groups G, poverty line z ..."
struct Ctx
    O::Out
    data::Data
    opt::Dict{String,Any}
    D::Vector{Tuple{String,Dist}}
    ref::Dist
    B::Union{Nothing,Dist}
    comp::Vector{Tuple{String,Dist,Dist}}
    G::Vector{Tuple{String,Grp}}
    sims::Vector{String}
    years::Vector{Int}
    Y::Int
    hs::Vec
    adj::Vec            # mean poverty line / poverty line of the household
    z::Float64
    share::Dict{String,Float64}
    n::Int
    part::Int
end
const ALL = "All scenarios"
const ABBR = ((:kakwani, "Kakwani"), (:reynolds, "Reynolds-Smolensky"))

_int(v) = v isa AbstractString ? parse(Int, v) : Int(trunc(v))
_flt(v) = v isa AbstractString ? parse(Float64, v) : Float64(v)
kws(q::Ctx, d::Dist) = (; hsize=q.hs, design=d.d)
prp(q::Ctx, d::Dist, y::Vec) = P._prep(y, q.hs, d.d, nothing, false)
each(@nospecialize(f), q::Ctx) = Tuple{String,Table}[(l, f(d)) for (l, d) in q.D]
cap(s) = uppercasefirst(s)
positive(S::Named) = filter(p -> ksum(p.second) > 0, S)
sources(d::Dist) = [(nm, positive(S)) for (nm, S) in (("Income sources", d.inc), ("Consumption groups", d.cons)) if !isempty(S)]
byarea(q::Ctx) = filter(g -> g[1] == "by area", q.G)

function m_inequality(q::Ctx)
    O = q.O
    rows!(O, "ineq", "Gini", ALL, each(d -> P.igini(prp(q, d, d.y)), q))
    rows!(O, "ineq", "Absolute Gini", ALL, each(d -> P.igini(prp(q, d, d.y); typ=:abs), q))
    for e in _flt.(q.opt["epsilon"])
        rows!(O, "ineq", "Atkinson (epsilon = $(gfmt(e)))", ALL, each(d -> P.iatkinson(prp(q, d, d.y); epsilon=e), q))
    end
    for t in _flt.(q.opt["theta"])
        nm = t == 0 ? ", mean log deviation" : t == 1 ? ", Theil" : ""
        rows!(O, "ineq", "Entropy (theta = $(gfmt(t))$nm)", ALL, each(d -> P.ientropy(prp(q, d, d.y); theta=t), q))
    end
    rows!(O, "ineq", "Coefficient of variation", ALL, each(d -> P.icvar(prp(q, d, d.y)), q))
    for (l, d) in q.D
        for (gn, group) in q.G
            table!(O, "ineq_grp", "Gini, $gn", l, P.igini(prp(q, d, d.y); group))
            table!(O, "ineq_grp", "Theil, $gn", l, P.ientropy(prp(q, d, d.y); theta=1, group))
        end
        for (sn, S) in sources(d)
            rows!(O, "conc", sn, l, [(k, P.igini(prp(q, d, v); rank=d.y)) for (k, v) in S])
        end
    end
end

function m_poverty(q::Ctx)
    O, z, r = q.O, q.z, _flt(q.opt["relative_line"])
    fgt(a) = (d, group) -> P.ifgt(prp(q, d, d.x), z, a; group)
    V = ["Headcount (FGT0)" => fgt(0), "Poverty gap (FGT1)" => fgt(1), "Severity (FGT2)" => fgt(2),
         "Watts" => (d, group) -> P.iwatts(prp(q, d, d.x), z; group), "Sen-Shorrocks-Thon" => (d, group) -> P.isst(prp(q, d, d.x), z; group)]
    W = ["Equally distributed gap (FGT2, EDE)" => (d, _) -> P.ifgt(prp(q, d, d.x), z, 2; index=:ede),
         "Relative: headcount, line $(gfmt(r)) x median" => (d, _) -> P.ifgt(prp(q, d, d.y), nothing, 0; opl=:median, prop=r),
         "Relative: gap, line $(gfmt(r)) x median" => (d, _) -> P.ifgt(prp(q, d, d.y), nothing, 1; opl=:median, prop=r),
         "Relative: headcount, line 0.5 x mean" => (d, _) -> P.ifgt(prp(q, d, d.y), nothing, 0; opl=:mean, prop=0.5)]
    for (v, f) in [V; W]
        rows!(O, "pov", v, ALL, each(d -> f(d, nothing), q))
    end
    for (l, d) in q.D, (gn, g) in q.G, (v, f) in V
        table!(O, "pov_grp", "$v, $gn", l, f(d, g))
    end
end

function m_curves(q::Ctx)
    O, hs, n, z = q.O, q.hs, q.n, q.z
    hi = maximum(wq(d.y, d.w .* hs, 0.95) for (_, d) in q.D)
    function allc(f, i, v)
        kw(d, group) = (; weight=d.w, hsize=hs, group, n)
        for (l, d) in q.D
            curve!(O, i, v, ALL, f(d, kw(d, nothing)), l)
        end
        for (gn, g) in byarea(q), (l, d) in q.D
            curve!(O, i, v != ALL ? "$v, $gn" : "By area", l, f(d, kw(d, g)))
        end
    end
    allc((d, kw) -> P.clorenz(d.y; kw...), "lorenz", ALL)
    allc((d, kw) -> P.clorenz(d.y; typ=:gen, kw...), "glorenz", "Generalized")
    allc((d, kw) -> P.clorenz(d.y; typ=:abs, kw...), "glorenz", "Absolute")
    for a in 0:2
        allc((d, kw) -> P.cfgt(d.x, a; lo=0.0, hi=2z, kw...), "cfgt", "alpha = $a")
    end
    allc((d, kw) -> P.cquantile(d.y; hi=0.99, kw...), "cquantile", "Welfare")
    allc((d, kw) -> P.cquantile(d.y; typ=:nor, hi=0.99, kw...), "cquantile", "Welfare / mean")
    allc((d, kw) -> P.cdensity(d.y; lo=0.0, hi, kw...), "cdensity", ALL)
    allc((d, kw) -> P.ccdf(d.y; lo=0.0, hi, kw...), "ccdf", ALL)
    for (l, d) in q.D, (sn, S) in sources(d)
        curve!(O, "cconc", sn, l, P.clorenz(d.y; weight=d.w, hsize=hs, n), "Lorenz curve of welfare")
        for (k, v) in S
            curve!(O, "cconc", sn, l, P.clorenz(v; weight=d.w, hsize=hs, rank=d.y, n), k)
        end
    end
end

function m_decomposition(q::Ctx)
    O, z = q.O, q.z
    for (l, d) in q.D
        for (gn, g) in q.G
            for a in 0:2
                table!(O, "dfgt", "alpha = $a, $gn", l, P.dfgt_group(prp(q, d, d.x), g, z, a))
            end
            for t in _flt.(q.opt["theta"])
                table!(O, "dent", "theta = $(gfmt(t)), $gn", l, P.dentropy_group(prp(q, d, d.y), g, t))
            end
            table!(O, "dgini", cap(gn), l, P.dgini_group(prp(q, d, d.y), g))
        end
        for (sn, S) in sources(d)
            table!(O, "dsrc", sn, l, P.dgini_source(S; kws(q, d)...))
        end
    end
    for s in q.sims
        ys = [y for y in q.years if y <= q.Y && haskey(q.data.num, "y|$s|$y")]
        length(ys) < 2 && continue
        X = reduce(hcat, [q.data.num["y|$s|$y"] .* q.adj for y in ys])
        lab = "$s $(ys[1])-$(ys[end])"
        for a in 0:2
            table!(O, "dtc", "Jalan-Ravallion, alpha = $a", lab, P.dtcpov(X, z, a; kws(q, q.ref)...))
        end
        table!(O, "dtc", "Duclos-Araar-Giles, alpha = 2", lab, P.dtcpov(X, z, 2; approach=:dag, kws(q, q.ref)...))
    end
end

function m_dominance(q::Ctx)
    O, z, n, N = q.O, q.z, q.n, q.data.n
    h2, g = [q.hs; q.hs], Grp(["1", "2"], repeat([1, 2]; inner=N))
    cross(c, what, f) = isempty(c) ? "" : " Crossing at$what: $(join(map(f, first(c, 6)), ", "))."
    for (l, a, b) in q.comp
        dd = Design([a.w; b.w], nothing, [1:N; 1:N])
        x, y = [a.x; b.x], [a.y; b.y]
        kw = (; hsize1=h2, group=g, design1=dd, n)
        txt = " Distribution 1: $(a.s) $(a.year); distribution 2: $(b.s) $(b.year)."
        for (o, nm) in enumerate(("headcount", "poverty gap", "severity"))
            r, v = P.dompov(x; order=o, lo=0.0, hi=2z, kw...), "Order $o ($nm)"
            curve!(O, "dompov", v, l, r)
            note!(O, "dompov", v, l, r.extra[:conclusion] * cross(r.extra[:intersections], "", c -> @sprintf("%.6g", c)) * txt)
        end
        for (typ, v) in ((:rel, "Lorenz curves (inequality)"), (:gen, "Generalized Lorenz curves (welfare)"))
            r = P.domineq(y; typ, kw...)
            curve!(O, "domineq", v, l, r)
            note!(O, "domineq", v, l, r.extra[:conclusion] * cross(r.extra[:intersections], " percentile", c -> @sprintf("%.3f", c)) * txt)
        end
        food = [a.cons[1].second .* q.adj; b.cons[1].second .* q.adj]
        zf = z * q.share["food"]
        r = P.dombdpov(x, food, g; hsize=h2, design=dd, lo1=0.2z, hi1=2z, lo2=0.2zf, hi2=2zf, par1=9, par2=9)
        lb(v) = [@sprintf("%.5g", c) for c in v]
        for (v, m) in (("Difference", r.dif), ("t value", [s > 0 ? e / s : 0.0 for (e, s) in zip(r.dif, r.se)]))
            table!(O, "dombd", v, l, Table(lb(r.z1), lb(r.z2) .=> eachcol(m)))
        end
        note!(O, "dombd", "Difference", l, r.conclusion * txt)
    end
end

function m_polarization(q::Ctx)
    O = q.O
    for a in _flt.(q.opt["der_alpha"])
        T = each(d -> P.dipola(prp(q, d, d.y), a), q)
        rows!(O, "dipola", "alpha = $(gfmt(a))", ALL, T)
        rows!(O, "pola", "Duclos-Esteban-Ray (alpha = $(gfmt(a)))", ALL, [(l, Table(t.rows, t.cols[1:4])) for (l, t) in T])
    end
    rows!(O, "pola", "Foster-Wolfson", ALL, each(d -> P.ipolfw(prp(q, d, d.y)), q))
    for (gn, group) in byarea(q), (l, d) in q.D
        table!(O, "pola", "Foster-Wolfson, $gn", l, P.ipolfw(prp(q, d, d.y); group))
    end
end

function m_propoor(q::Ctx)
    O, z, n, W = q.O, q.z, q.n, Design(q.data.num["wgt"])
    for (l, a, b) in q.comp
        kw = (; hsize1=q.hs .* a.f, hsize2=q.hs .* b.f, design=W)
        r = P.gicur(a.x, b.x; pline=z, n, kw...)
        gm, gp = r.extra[:mean_growth], r.extra[:poor_growth]
        curve!(O, "gic", "Growth rate", l, r, "Growth of the quantile")
        curve!(O, "gic", "Growth rate", l, Curve(r.x, ["m" => fill(gm, length(r.x))], "", "", ""), "Growth of the mean")
        note!(O, "gic", "Growth rate", l, @sprintf("Growth of mean welfare: %.2f %%. Mean growth of the poor: ", 100gm) *
                                          (isfinite(gp) ? @sprintf("%.2f %%.", 100gp) : "-."))
        for al in 0:2
            table!(O, "propoor", "alpha = $al", l, P.ipropoor(a.x, b.x, z, al; kw...))
        end
        for alpha in 0:1, (app, nm) in ((:abs, "Absolute"), (:rel, "Relative"))
            curve!(O, "cpprimal", "$nm, order $(alpha + 1)", l, P.cpropoor(a.x, b.x; alpha, app, lo=0.0, hi=2z, n, kw...))
        end
        for (crv, nm) in enumerate(("Change of the quantile", "Growth of the quantile", "Growth of the quantile - growth of the mean"))
            curve!(O, "cpdual", nm, l, P.cpropoor(a.x, b.x; primal=false, crv, n, kw...))
        end
    end
end

function m_targeting(q::Ctx)
    O, z, pc = q.O, q.z, _flt(q.opt["transfer_pct"])
    tr, p = z * pc / 100, gfmt(pc)
    note!(O, "targ", "", "", @sprintf("Lump-sum: %.6g per person of the group (%s %% of the poverty line); proportional: %s %% of income.", tr, p, p))
    note!(O, "ogt", "", "", @sprintf("Budget: %.6g per person of the population (%s %% of the poverty line).", tr, p))
    for (l, d) in q.D, (gn, g) in q.G
        for alpha in 0:2
            table!(O, "targ", "Lump-sum, alpha = $alpha, $gn", l, P.itargetg(prp(q, d, d.x), g; pline=z, alpha, constam=tr))
            table!(O, "targ", "Proportional, alpha = $alpha, $gn", l, P.itargetg(prp(q, d, d.x), g; pline=z, alpha, typ=:prop, prop=pc))
        end
        for a in 1:2
            table!(O, "ogt", "alpha = $a, $gn", l, P.ogtpr(prp(q, d, d.x), g, z, a; trans=tr, part=50))
        end
    end
end

function m_elasticities(q::Ctx)
    O, z = q.O, q.z
    for a in 0:2
        v = "alpha = $a"
        rows!(O, "elg", v, ALL, each(d -> P.efgt_growth(prp(q, d, d.x), z, a), q))
        rows!(O, "eli", v, ALL, each(d -> P.efgt_gini(prp(q, d, d.x), z, a), q))
        rows!(O, "ela", v, ALL, each(q) do d
            e = P.efgt_ineq(prp(q, d, d.x), z, a)["Estimate"]
            Table([""], ["Analytic" => e[1:1], "Simulated" => e[2:2]])
        end)
        for (l, d) in q.D
            for (gn, group) in q.G
                table!(O, "elg", "$v, $gn", l, P.efgt_growth(prp(q, d, d.x), z, a; group))
            end
            for (sn, S) in sources(d)
                table!(O, "elc", "$v, $(lowercasefirst(sn))", l, P.efgt_comp([k => x .* q.adj for (k, x) in S], z, a; kws(q, d)...))
            end
        end
    end
end

function m_progressivity(q::Ctx)
    O, hs, n, partition, B = q.O, q.hs, q.n, q.part, q.B
    i = findfirst(g -> g[1] == "by region", q.G)
    rg = i === nothing ? nothing : q.G[i][2]
    if B !== nothing
        T = Tuple{String,Vec,String}[]
        for (_, d) in q.D[2:end]
            g = d.y .- B.y
            (d.s == "base" || !(maximum(abs, g) > 1e-9 * ksum(B.y) / length(g))) && continue
            abs(wsum(B.w, hs, g)) < 1e-9 * wsum(B.w, hs, B.y) && continue
            push!(T, (d.s, g, "$(d.s), gain $(q.Y)"))
        end
        for (index, nm) in ABBR
            isempty(T) || rows!(O, "prog_gain", nm, ALL, [(s, P.iprog(g, B.y; index, typ=:transfer, kws(q, B)...)) for (s, g, _) in T])
        end
        for (s, g, l) in T
            table!(O, "bian", "Gain of the scenario", l, P.bian(g, B.y; partition, kws(q, B)...))
            for (appr, nm) in ((:tr, "TR"), (:ir, "IR"))
                curve!(O, "cprog", "Gain of the scenario ($nm)", ALL, P.cprog(g, B.y; weight=B.w, hsize=hs, typ=:transfer, appr, n), s)
            end
            rg === nothing || table!(O, "imbi", "Gain of the scenario", l, P.imbi(g, B.y, rg; weight=B.w, hsize=hs, partition))
        end
    end
    for (l, d) in q.D, (sn, S) in sources(d)
        if sn == "Income sources"
            for (index, nm) in ABBR
                rows!(O, "prog_src", nm, l, [(k, P.iprog(v, d.y .- v; index, typ=:transfer, kws(q, d)...)) for (k, v) in S])
            end
            for (k, v) in S, (appr, nm) in ((:tr, "TR"), (:ir, "IR"))
                curve!(O, "cprog", "Income sources ($nm)", l, P.cprog(v, d.y .- v; weight=d.w, hsize=hs, typ=:transfer, appr, n), k)
            end
        end
        for (k, v) in S
            table!(O, "bian", k, l, P.bian(v, d.y; partition, kws(q, d)...))
            rg === nothing || table!(O, "imbi", k, l, P.imbi(v, d.y, rg; weight=d.w, hsize=hs, partition))
        end
    end
    rg === nothing && note!(O, "bian", "", "", "The marginal benefit incidence (imbi) needs regions; the household data of this country have none.")
end

function m_tools(q::Ctx)
    O = q.O
    rows!(O, "imean", "National", ALL, each(d -> P.imean(prp(q, d, d.y)), q))
    C = ["Extreme poor", "Poor", "Vulnerable", "Middle", "Upper"]
    for (l, d) in q.D
        for (gn, group) in q.G
            table!(O, "imean", cap(gn), l, P.imean(prp(q, d, d.y); group))
        end
        c = [C[1+searchsortedlast([0.5, 1.0, 1.5, 3.0], v / q.z)] for v in d.x]
        table!(O, "iprop", "Welfare class", l, P.iprop(c; values=C, kws(q, d)...))
        for partition in sort!(unique([q.part, 10])), (typ, nm) in ((:share, "Shares"), (:cum, "Cumulated shares"))
            table!(O, "quinsh", "$nm, $partition groups", l, P.quinsh(prp(q, d, d.y); partition, typ))
        end
    end
end

function m_multidimensional(q::Ctx)
    O, z, n, hs, k = q.O, q.z, q.n, q.hs, _flt(q.opt["cutoff_k"])
    use = [(c, l) for (c, l) in CONS if c != "other" && q.share[c] > 0]
    ed = [something(tryparse(Float64, s), NA) for s in q.data.txt["educ"]]
    he, m = any(isfinite, ed), length(use)
    cut = [z; [z * q.share[c] for (c, _) in use]]
    dweight = [he ? 1 / 3 : 0.5; fill((he ? 1 / 3 : 0.5) / m, m)]
    he && (push!(cut, 6.0); push!(dweight, 1 / 3))
    note!(O, "af", "", "", "Dimensions and cut-offs: welfare below the poverty line; consumption of $(join((lowercase(l) for (_, l) in use), ", ")) below the " *
          "poverty line times the mean budget share$(he ? "; no adult with 6 years of schooling (schooling does not change in the simulation)" : ""). " *
          "Weights: $(he ? "one third each for welfare, consumption groups, schooling" : "one half for welfare, one half for the consumption groups"). " *
          "A person is poor if the weighted share of deprivations is at least $(gfmt(k)).")
    for (l, d) in q.D
        cons = Dict(d.cons)
        X = ["Welfare" => d.x; [c => cons[c] .* q.adj for (_, c) in use]]
        he && push!(X, "Schooling" => ed)
        t = P.imdpov(X, cut; k, dweight, kws(q, d)...)
        table!(O, "af", "National", l, t)
        table!(O, "af_dim", "National", l, t.extra[:contrib])
        for (_, group) in byarea(q)
            table!(O, "af", "By area", l, P.imdpov(X, cut; k, dweight, group, kws(q, d)...))
        end
        table!(O, "moda", "National", l, P.imoda(X, cut; kws(q, d)...))
    end
    M = each(d -> P.imdi(positive(d.cons); kws(q, d)...), q)
    rows!(O, "mdi", "National", ALL, M)
    for (l, t) in M
        table!(O, "mdi_dim", "National", l, t.extra[:contrib])
    end
    T = Tuple{String,Table}[]
    for (l, d) in q.D
        L = P.clorenz(d.y; weight=d.w, hsize=hs, n=10)
        u, uw = P.ungroup(L.x[2:end], L.series[1].second[2:end])
        curve!(O, "ungr", "National", l, P.clorenz(d.y; weight=d.w, hsize=hs, n), "Simulated households")
        curve!(O, "ungr", "National", l, P.clorenz(u; weight=uw, n), "Ungrouped from deciles")
        push!(T, (l, Table([l], ["Micro data" => P.igini(prp(q, d, d.y))["Estimate"], "Ungrouped" => P.igini(u; weight=uw)["Estimate"]])))
    end
    rows!(O, "ungr_gini", "National", ALL, T)
end

const RUN = [m_inequality, m_poverty, m_curves, m_decomposition, m_dominance, m_polarization, m_propoor, m_targeting, m_elasticities,
             m_progressivity, m_tools, m_multidimensional]

# ============================================================================================ driver
_plain(v) = v isa AbstractVector ? Any[_plain(x) for x in v] : v

"Runs the distributive analysis on the microsimulation results in `folder`, writes the tables there and returns the information on the run."
function run(folder; options=Dict(), progress=nothing)
    t0 = time()
    opt = Dict{String,Any}(OPTIONS)
    for (k, v) in pairs(something(options, Dict()))
        v === nothing || (opt[string(k)] = _plain(v))
    end
    log = String[]
    say(m, fr) = (push!(log, m); progress === nothing || progress(m, fr); nothing)
    has_data(folder) || error("no household results for the distributive analysis in $folder - run the microsimulation again")
    meta, data = load(folder)
    say("Distributive analysis (DASP) of $(meta.country): $(data.n) households", 0.01)
    O, by, years, scen = Out(), Int(meta.base_year), Int.(meta.years), String.(meta.scenarios)
    Y = opt["year"] in (nothing, 0, "") ? Int(meta.final_year) : _int(opt["year"])
    Y in years || error("year $Y is not in the household results ($(join(years, ", ")))")
    hs, pl, persons = data.num["hsize"], data.num["pline"], meta.tier == "persons"
    w0 = data.num["wgt"] .* hs
    zb = wsum(w0, pl) / ksum(w0)
    z = zb * _flt(opt["line_factor"])
    want = opt["scenarios"]
    asked = [s for s in scen if want === nothing || s in want || s == "base"]
    sims = filter(s -> haskey(data.num, "y|$s|$Y"), asked)
    for s in setdiff(asked, sims)
        note!(O, "", "", s, "Scenario $s has no results for $Y and is left out.")
    end
    ref = Dist(data, "base" in scen ? "base" : scen[1], by, zb, persons)
    S = Y == by ? Dist[] : [Dist(data, s, Y, zb, persons) for s in sims]
    ib = findfirst(d -> d.s == "base", S)
    B = ib === nothing ? nothing : S[ib]
    comp = Tuple{String,Dist,Dist}[("$(d.s): $Y compared with $by", ref, d) for d in S]
    B === nothing || append!(comp, [("$(d.s) compared with base, $Y", B, d) for d in S if d.s != "base"])
    G = Tuple{String,Grp}[]
    for v in ("area", "region")
        g = Grp(data.txt[v])
        n = length(g.labs)
        n >= 2 && (v == "area" || (n <= 40 && !("" in g.labs))) && push!(G, ("by $v", g))
    end
    allequal(pl) || note!(O, "pov", "", "", "The poverty line differs between households: welfare is expressed in the mean poverty line for the poverty measures.")
    share = Dict(k => wsum(w0, data.num["w_$k"]) / ksum(w0) for (k, _) in CONS)
    q = Ctx(O, data, opt, [("$by (reference)", ref); [("$(d.s) $Y", d) for d in S]], ref, B, comp, G, sims, years, Y, hs, zb ./ pl, z, share,
            _int(opt["grid"]), _int(opt["partition"]))
    mods, bad = opt["modules"] in (nothing, Any[], "") ? MODULES : opt["modules"], String[]
    for (i, (nm, f)) in enumerate(zip(MODULES, RUN))
        nm in (mods isa AbstractString ? (mods,) : mods) || continue
        t1, fr = time(), 0.05 + 0.85 * i / length(RUN)
        try
            f(q)
            say(@sprintf("  %-28s %.1f s", nm, time() - t1), fr)
        catch e                              # one module must not stop the others
            e isa InterruptException && rethrow()
            m = sprint(showerror, e)
            push!(bad, "$nm: $m")
            say(@sprintf("  %-28s FAILED: %s", nm, m), fr)
        end
    end
    info = Dict{String,Any}("country" => meta.country, "tag" => meta.tag, "survey" => meta.survey, "tier" => meta.tier, "households" => data.n,
        "reference_year" => by, "year" => Y, "scenarios" => sims, "poverty_line" => z, "welfare_unit" => meta.welfare_unit, "failed" => bad,
        "options" => [k => opt[k] for (k, _) in OPTIONS], "generated" => Dates.format(now(), "yyyy-mm-ddTHH:MM:SS"))
    write(folder, O, info)
    rep = joinpath(folder, "SDGSIM-DASP-$(meta.tag).xlsx")
    try
        write_report(rep, O, info)
        info["report"] = rep
    catch e
        e isa InterruptException && rethrow()
        say("Excel report not written: $(sprint(showerror, e))", 0.98)
    end
    info["seconds"] = round(time() - t0; digits=1)
    ks = filter(k -> haskey(info, k), INFO)
    open(io -> _json(io, [k => info[k] for k in ks], 0), joinpath(folder, "dasp_info.json"), "w")
    _wcsv(folder, "dasp_info.csv", ("key", "value"), ((k, _str(info[k], k == "scenarios" ? " " : "; ")) for k in ks if k != "options"), "\r\n")
    say(@sprintf("distributive analysis: %d analyses, %d table values, %d curve points, %.0f s", length(O.used), length(O.tables),
                 length(O.curves), time() - t0), 1.0)
    Base.write(joinpath(folder, "dasp_log.txt"), join(log, "\n"))
    info["options"] = Dict{String,Any}(info["options"])
    info
end

const INFO = ["country", "tag", "survey", "tier", "households", "reference_year", "year", "scenarios", "poverty_line", "welfare_unit", "failed",
              "options", "generated", "report", "seconds"]

# ============================================================================================ files
"shortest text of a number, as Python writes it (1500000.0 instead of 1.5e6)"
function _repr(x::AbstractFloat)
    s = string(Float64(x))
    (occursin('e', s) && 1e-4 <= abs(x) < 1e16) || return s
    m, e = split(s, 'e')
    k = parse(Int, e)                       # only k >= 6 occurs here
    a, b = split(m, '.')
    b = rstrip(b, '0')
    length(b) <= k ? a * rpad(b, k, '0') * ".0" : a * b[1:k] * "." * b[k+1:end]
end
_str(v, sep="; ") = v isa AbstractFloat ? _repr(v) : v isa AbstractVector ? join(v, sep) : string(v)

function _json(io, v, lev)                  # indent = 1, as the Python version
    pr = v isa AbstractVector{<:Pair}
    if pr || v isa AbstractVector
        a, b = pr ? ('{', '}') : ('[', ']')
        isempty(v) && return print(io, a, b)
        print(io, a)
        for (i, x) in enumerate(v)
            print(io, i == 1 ? "\n" : ",\n", ' '^(lev + 1))
            pr && print(io, JSON3.write(x.first), ": ")
            _json(io, pr ? x.second : x, lev + 1)
        end
        print(io, '\n', ' '^lev, b)
    else
        print(io, v isa AbstractFloat && isfinite(v) ? _repr(v) : JSON3.write(v))
    end
end

const F10 = Printf.Format("%.10g")
_cell(io, v::Float64) = isfinite(v) && Printf.format(io, F10, v)
_cell(io, v::Integer) = print(io, v)
_cell(io, s::AbstractString) = any(in((',', '"', '\n', '\r')), s) ? print(io, '"', replace(s, '"' => "\"\""), '"') : print(io, s)

function _wcsv(folder, name, head, rows, eol="\n")
    io = IOBuffer()
    line(r) = (foreach(((i, v),) -> (i > 1 && print(io, ','); _cell(io, v)), enumerate(r)); print(io, eol))
    line(head)
    foreach(line, rows)
    Base.write(joinpath(folder, name), take!(io))
end

function write(folder, O::Out, info=nothing)
    _wcsv(folder, "dasp_index.csv", ("id", "module", "command", "title", "kind", "xlab", "ylab", "ref45", "chart", "note"), [r for r in CATALOG if r[1] in O.used])
    _wcsv(folder, "dasp_tables.csv", ("id", "variant", "dist", "row", "col", "value"), O.tables)
    _wcsv(folder, "dasp_curves.csv", ("id", "variant", "dist", "series", "x", "y", "lb", "ub"), O.curves)
    _wcsv(folder, "dasp_notes.csv", ("id", "variant", "dist", "text"), O.notes)
    nothing
end

# ============================================================================================ Excel report
"table of one variant and distribution: keys of the rows and, by row, column => value (in the order of their first appearance)"
struct Block
    head::Tuple{String,String}
    keys::Vector{Any}
    ix::Dict{Any,Int}
    rows::Vector{Vector{Pair{String,Float64}}}
end
function _put!(b::Block, r, c, v)
    q = b.rows[get!(() -> (push!(b.keys, r); push!(b.rows, []); length(b.rows)), b.ix, r)]
    j = findfirst(p -> p.first == c, q)
    j === nothing ? push!(q, c => v) : (q[j] = c => v)
end

function _blocks(O::Out)
    T, ix = Dict{String,Vector{Block}}(), Dict{NTuple{3,String},Block}()
    block(i, v, d) = get!(() -> (b = Block((v, d), [], Dict(), []); push!(get!(() -> Block[], T, i), b); b), ix, (i, v, d))
    for (i, v, d, r, c, x) in O.tables
        _put!(block(i, v, d), r, c, x)
    end
    for (i, v, d, s, x, y, lb, ub) in O.curves
        b = block(i, v, d)
        _put!(b, x, s, y)
        isfinite(lb) && (_put!(b, x, "LB", lb); _put!(b, x, "UB", ub))
    end
    T
end

"cells are written with ready styles (font, fill): setting the format cell by cell would take most of the time"
_set!(sh, r, c, v, st) = (v isa Float64 && !isfinite(v)) || v == "" && st === nothing ? nothing :
                         st === nothing ? (sh[r, c] = v; nothing) : (XLSX.setdata!(sh, r, c, XLSX.CellValue(v, st)); nothing)

function write_report(path, O::Out, info)
    T, notes = _blocks(O), Dict{NTuple{3,String},Vector{String}}()
    for (i, v, d, t) in O.notes
        push!(get!(() -> String[], notes, (i, v, d)), t)
    end
    isfile(path) && rm(path)
    XLSX.openxlsx(path; mode="w") do xf
        ws = xf[1]
        XLSX.renamesheet!(ws, "Contents")
        style() = XLSX.CellDataFormat(XLSX.getcell(ws, XLSX.CellRef(1, 1)).style)
        ws[1, 1] = "SDGSIM - distributive analysis (DASP)"
        XLSX.setFont(ws, 1, 1; bold=true)
        bold = style()
        XLSX.setFont(ws, 1, 1; size=13)
        big = style()
        XLSX.setFont(ws, 1, 1; size=12, color="FFFFFFFF")
        XLSX.setFill(ws, 1, 1; pattern="solid", fgColor="FF1F3864")
        hd = style()
        _set!(ws, 1, 1, "SDGSIM - distributive analysis (DASP)", big)
        XLSX.setFont(ws, 1, 1; size=14)
        r = 1
        for k in ("country", "tag", "survey", "tier", "households", "reference_year", "year", "poverty_line", "welfare_unit", "generated")
            ws[r+=1, 1] = replace(k, "_" => " ")
            ws[r, 2] = info[k]
        end
        ws[r+=1, 1] = "scenarios"
        ws[r, 2] = join(info["scenarios"], ", ")
        ws[r+=1, 1] = "charts"
        ws[r, 2] = "This report has the tables only; the charts are in the application."
        r += 2
        for (c, (h, width)) in enumerate(("Sheet" => 14, "Module" => 26, "DASP command" => 34, "Analysis" => 64, "Note" => 100))
            _set!(ws, r, c, h, hd)
            XLSX.setColumnWidth(ws, c; width)
        end
        for (i, mod, cmd, title, kind, xl, _, _, _, nt) in CATALOG
            i in O.used || continue
            r += 1
            foreach(((c, v),) -> _set!(ws, r, c, v, nothing), enumerate((i, mod, cmd, title, nt)))
            XLSX.addHyperlink(ws, r, 1; location="'$i'!A1")
            _sheet(XLSX.addsheet!(xf, i), T[i], notes, i, title, "DASP: $cmd$(nt == "" ? "" : "   " * nt)", kind == "curve" ? xl : "", big, bold, hd)
        end
    end
    path
end

function _sheet(sh, blocks, notes, i, title, sub, corner, big, bold, hd)
    _set!(sh, 1, 1, title, big)
    sh[2, 1] = sub
    r = 2
    for t in get(notes, (i, "", ""), String[])
        sh[r+=1, 1] = t
    end
    r += 1
    XLSX.setColumnWidth(sh, 1; width=44)
    for b in blocks
        cols = unique(p.first for q in b.rows for p in q)
        _set!(sh, r += 1, 1, "$(b.head[1])  |  $(b.head[2])", bold)
        for t in get(notes, (i, b.head...), String[])
            sh[r+=1, 1] = t
        end
        r += 1
        foreach(((c, h),) -> _set!(sh, r, c, h, hd), enumerate([corner; cols]))
        for (k, q) in zip(b.keys, b.rows)
            r += 1
            _set!(sh, r, 1, k, nothing)
            for (c, v) in q
                _set!(sh, r, 1 + findfirst(==(c), cols), v, nothing)
            end
        end
        r += 1
    end
end

end # module
