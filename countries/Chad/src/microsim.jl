# Microsimulation: top-down with behaviour (TDB), linked to the SDGSIM results of a run.
# Julia port of the Python engine of the Excel version (SDGSIM-Excel/microsim, after the TDBmicrosim toolkit of
# Tiberti & Cicowiez), generalised to the African datasets (3 labour types f-labn/f-labs/f-labt, households h-rur/h-urb,
# 5 consumption groups).
#
# Micro database (countries/<c>/microsim/, built by builder/microbase.jl), one of three tiers:
#   persons     households + persons (labour type, occupation, wage): reweighting, occupational choice (multinomial
#               logit + job queuing), wages, farm / non-farm self-employment / other income, prices, macro consistency
#   households  households only (survey consumption, budget shares): reweighting, per-capita income of the CGE
#               household type, prices, macro consistency
#   synthetic   no survey microdata: lognormal households of the poverty module (rural/urban) - distribution-neutral
#               within each household type except for the price effects of the CGE household budget shares
# Shocks are ratios to the survey year (clamped to the years of the run) along the same scenario path.

const MS_GROUPS = ["food", "hlthedu", "housing", "durables", "other"]
const MS_GROUP_LABELS = Dict("food" => "Food", "hlthedu" => "Health and education", "housing" => "Housing and energy",
    "durables" => "Durables", "other" => "Other")
const OCC_NAMES = Dict(1 => "Wage employee", 2 => "Non-farm self-employed", 3 => "Farmer", 4 => "Not working")
const MS_METRICS = [("p0", "Poverty headcount (FGT0)", "%"), ("p1", "Poverty gap (FGT1)", "%"),
    ("p2", "Poverty severity (FGT2)", "%"), ("gini", "Gini coefficient (x100)", "x100"), ("theil", "Theil T (x100)", "x100"),
    ("mean_welfare", "Mean welfare", "survey units"), ("poor_mn", "Number of poor", "million"),
    ("pop_mn", "Population", "million")]
const MS_TABLES = (:summary, :deciles, :gic, :labour, :income, :shocks)

microsim_dir(c) = joinpath(country_dir(c), "microsim")

"Consumption group of a CGE commodity (for the household price indices)."
function commodity_group(C, cc)
    s = replace(cc, r"^c-" => "")
    (startswith(s, "edu") || startswith(s, "heal")) && return "hlthedu"
    s in ("real", "elec", "watr", "util", "fuel", "frst", "fore") && return "housing"
    s in ("mach", "furn", "metl", "omnf") && return "durables"
    (cc in C.cagr || s in ("food", "hotl", "prfd", "prfi", "prgr", "meat", "bvtb", "feed", "oils")) && return "food"
    "other"
end

# ================================================================================================= micro database
struct MicroBase
    tier::String
    H::DataFrame
    P::Union{DataFrame,Nothing}
    meta::Dict{String,Any}
end

function _readcsv(f; strcols = Symbol[])
    CSV.read(f, DataFrame; missingstring = nothing, types = Dict(s => String for s in strcols), stringtype = String)
end

"Micro database of country c (file-based tiers) or nothing."
function load_microbase_files(c)
    d = microsim_dir(c)
    fh = joinpath(d, "households.csv")
    isfile(fh) || return nothing
    meta = _todict(JSON3.read(read(joinpath(d, "meta.json"), String)))
    H = _readcsv(fh; strcols = [:hhid, :area, :cgehh, :region])
    fp = joinpath(d, "persons.csv")
    P = isfile(fp) ? _readcsv(fp; strcols = [:hhid, :educ, :labtype, :region]) : nothing
    MicroBase(string(meta["tier"]), H, P, meta)
end

"Synthetic micro database from the lognormal poverty module (no survey microdata)."
function synthetic_microbase(c; N = 2000)
    b = get_base(c)
    C = b.C; PC = b.PC
    PC === nothing && return nothing
    conv = C.scaling0["qlab"] / C.scaling0["sam"] * 1e3     # model units -> US$ per person
    H = DataFrame(hhid = String[], area = String[], cgehh = String[], region = String[], hsize = Float64[], wgt = Float64[],
        welfare = Float64[], pline = Float64[], income = Float64[])
    for g in MS_GROUPS
        H[!, "w_" * g] = Float64[]
    end
    for (h, g) in sort(collect(PC.groups), by = first)
        tot = ssum(cc -> C.S(cc, h), C.c)
        sh = Dict(gg => 0.0 for gg in MS_GROUPS)
        for cc in C.c
            sh[commodity_group(C, cc)] += C.S(cc, h) / tot
        end
        area = h in C.hrur ? "rural" : "urban"
        for k in 1:N
            w = exp(g.μ + g.σ * Phiinv((k - 0.5) / N)) * conv
            push!(H, vcat(Any["$(h)-$k", area, h, "", 1.0, g.pop0 * 1000 / N, w, g.z * conv, w], [sh[gg] for gg in MS_GROUPS]))
        end
    end
    meta = Dict{String,Any}("tier" => "synthetic", "survey" => "none (synthetic lognormal distribution)",
        "survey_year" => parse(Int, PC.tb), "welfare_unit" => "base-year US\$ per person per year",
        "notes" => ["No household survey microdata for this country: $(N) synthetic households per household type, " *
                    "lognormal welfare with the Gini and poverty rate of the poverty module (sdg-data workbook).",
            "Distribution-neutral within rural and urban households; only the CGE household budget shares differentiate " *
            "price effects. Results are close to the lognormal poverty module of the model."])
    MicroBase("synthetic", H, nothing, meta)
end

"Micro database: survey-based if countries/<c>/microsim/ exists, otherwise synthetic (or nothing)."
function load_microbase(c)
    mb = load_microbase_files(c)
    mb === nothing ? synthetic_microbase(c) : mb
end

"""
    microsim_info(c) -> Dict

available, tier (persons/households/synthetic), survey, survey_year, households, persons, welfare_unit, notes.
"""
function microsim_info(c::AbstractString)
    mb = load_microbase_files(c)
    if mb === nothing
        D = load_data(c)
        ok = haskey(D.pars, "povdata") && !isempty(D.pars["povdata"].d)
        return Dict{String,Any}("available" => ok, "tier" => "synthetic", "survey" => "none (synthetic lognormal distribution)",
            "survey_year" => nothing, "households" => ok ? 4000 : 0, "persons" => 0,
            "welfare_unit" => "base-year US\$ per person per year",
            "notes" => ok ? ["No household survey microdata for this country: synthetic lognormal households (rural/urban) " *
                             "calibrated to the poverty data of the model; distribution-neutral within each household type."] :
                       ["No survey microdata and no poverty data: the microsimulation is not available."])
    end
    m = mb.meta
    Dict{String,Any}("available" => true, "tier" => mb.tier, "survey" => get(m, "survey", ""), "survey_year" => get(m, "survey_year", nothing),
        "households" => nrow(mb.H), "persons" => mb.P === nothing ? 0 : nrow(mb.P),
        "welfare_unit" => get(m, "welfare_unit", ""), "notes" => get(m, "notes", String[]))
end

# ================================================================================================= statistics
"FGT index (%) of welfare y with poverty lines z and weights w."
function fgt(y, z, w, α)
    s = 0.0
    for i in eachindex(y)
        y[i] < z[i] || continue
        s += w[i] * (α == 0 ? 1.0 : ((z[i] - y[i]) / z[i])^α)
    end
    100 * s / sum(w)
end

"Gini (x100), trapezoid area under the weighted Lorenz curve."
function ms_gini(y, w)
    o = sortperm(y); y = y[o]; w = w[o]
    cw = cumsum(w); cy = cumsum(y .* w)
    W = cw[end]; Y = cy[end]
    Y <= 0 && return NaN
    lx = vcat(0.0, cw ./ W); ly = vcat(0.0, cy ./ Y)
    100 * (1 - sum((lx[2:end] .- lx[1:end-1]) .* (ly[2:end] .+ ly[1:end-1])))
end

function theil(y, w)
    y = max.(y, 1e-9)
    μ = sum(y .* w) / sum(w)
    100 * sum(w .* (y ./ μ) .* log.(y ./ μ)) / sum(w)
end

"Mean of y by n weighted quantile groups."
function quantile_means(y, w, n = 10)
    o = sortperm(y); y = y[o]; w = w[o]
    cw = cumsum(w) ./ sum(w)
    grp = min.(floor.(Int, cw .* n .- 1e-12), n - 1)
    [any(grp .== g) ? sum(y[grp.==g] .* w[grp.==g]) / sum(w[grp.==g]) : NaN for g in 0:n-1]
end

function ms_summary(y, z, w)
    poor = sum(w[i] for i in eachindex(y) if y[i] < z[i]; init = 0.0)
    ["p0" => fgt(y, z, w, 0), "p1" => fgt(y, z, w, 1), "p2" => fgt(y, z, w, 2), "gini" => ms_gini(y, w),
        "theil" => theil(y, w), "mean_welfare" => sum(y .* w) / sum(w), "poor_mn" => poor / 1e6, "pop_mn" => sum(w) / 1e6]
end

wmedian(v) = (s = sort(v); n = length(s); isodd(n) ? s[(n+1)÷2] : (s[n÷2] + s[n÷2+1]) / 2)

# ================================================================================================= multinomial logit
"""
Multinomial logit by Newton-Raphson (base alternative 1). Alternatives without observations get utility -1e6.
Returns (B::Matrix p x K, pseudo R2).
"""
function mlogit(X::Matrix{Float64}, y::Vector{Int}, K::Int; maxiter = 100, tol = 1e-7)
    n, p = size(X)
    B = zeros(p, K)
    cnt = [count(==(k), y) for k in 1:K]
    free = [k for k in 2:K if cnt[k] > 0]
    m = length(free)
    Y = zeros(n, K)
    for i in 1:n
        Y[i, y[i]] = 1.0
    end
    absent = [k for k in 1:K if cnt[k] == 0]
    function probs(B)
        V = X * B
        for k in absent
            V[:, k] .= -1e6
        end
        V .-= maximum(V, dims = 2)
        E = exp.(V)
        E ./ sum(E, dims = 2)
    end
    ll(Pm) = sum(log(max(Pm[i, y[i]], 1e-300)) for i in 1:n)
    Pm = probs(B)
    L0 = ll(Pm)
    for it in 1:maxiter
        g = zeros(p * m)
        Hs = zeros(p * m, p * m)
        for (a, j) in enumerate(free)
            g[(a-1)*p+1:a*p] = X' * (Y[:, j] .- Pm[:, j])
            for (b, l) in enumerate(free)
                wv = Pm[:, j] .* ((j == l ? 1.0 : 0.0) .- Pm[:, l])
                Hs[(a-1)*p+1:a*p, (b-1)*p+1:b*p] = X' * (X .* wv)
            end
        end
        maximum(abs, g) < tol * n && break
        Δ = (Hs + 1e-8 * I) \ g
        step = 1.0
        Bn = copy(B)
        while true
            Bn = copy(B)
            for (a, j) in enumerate(free)
                Bn[:, j] .+= step * Δ[(a-1)*p+1:a*p]
            end
            Pn = probs(Bn)
            if ll(Pn) >= L0 - 1e-10 || step < 1e-4
                Pm = Pn
                break
            end
            step /= 2
        end
        Lnew = ll(Pm)
        B = Bn
        done = abs(Lnew - L0) < 1e-10 * max(1.0, abs(L0))
        L0 = Lnew
        done && break
    end
    llnull = sum(cnt[k] * log(cnt[k] / n) for k in 1:K if cnt[k] > 0)
    B, 1 - L0 / llnull
end

# ================================================================================================= model
mutable struct MicroModel
    mb::MicroBase
    H::DataFrame
    P::Union{DataFrame,Nothing}
    ph::Vector{Int}            # household row of each person
    wa::Vector{Int}            # working-age persons
    logp::Matrix{Float64}      # log P(occupation) of working-age persons
    sigma::Float64             # Mincer residual standard deviation
    W::Matrix{Float64}         # budget shares (households x groups)
    fpw::Vector{Float64}
    spw::Vector{Float64}
    labtypes::Vector{String}
    pseudo_r2::Float64
    log::Vector{String}
end

_col(df, n, default) = hasproperty(df, n) ? df[!, n] : fill(default, nrow(df))

function MicroModel(mb::MicroBase; logv = String[])
    H = copy(mb.H)
    W = hcat([Float64.(H[!, "w_"*g]) for g in MS_GROUPS]...)
    rs = sum(W, dims = 2)
    for i in axes(W, 1)
        rs[i] > 0 ? (W[i, :] ./= rs[i]) : (W[i, :] .= 1 / length(MS_GROUPS))
    end
    hcat_empty = zeros(0, 4)
    if mb.P === nothing
        return MicroModel(mb, H, nothing, Int[], Int[], hcat_empty, 0.0, W, zeros(nrow(H)), zeros(nrow(H)), String[], NaN, logv)
    end
    P = copy(mb.P)
    hidx = Dict(h => i for (i, h) in enumerate(H.hhid))
    keep = [haskey(hidx, h) for h in P.hhid]
    P = P[keep, :]
    ph = [hidx[h] for h in P.hhid]
    # farm and self-employment income per worker (imputed by region x area median where the household has none)
    nf = Float64.(H.n_farm); ns = Float64.(H.n_se)
    fpw = [nf[i] > 0 ? H.farm_inc[i] / nf[i] : NaN for i in 1:nrow(H)]
    spw = [ns[i] > 0 ? H.se_inc[i] / ns[i] : NaN for i in 1:nrow(H)]
    strat = string.(H.region, "_", H.area)
    function impute(v)
        out = copy(v)
        allv = filter(!isnan, v)
        gm = isempty(allv) ? 0.0 : wmedian(allv)
        med = Dict{String,Float64}()
        for s in unique(strat)
            x = filter(!isnan, v[strat.==s])
            med[s] = isempty(x) ? gm : wmedian(x)
        end
        for i in eachindex(out)
            isnan(out[i]) && (out[i] = med[strat[i]])
        end
        out
    end
    fpi = impute(fpw); spi = impute(spw)
    fpw = [nf[i] > 0 ? fpw[i] : fpi[i] for i in 1:nrow(H)]
    spw = [ns[i] > 0 ? spw[i] : spi[i] for i in 1:nrow(H)]
    nchild = zeros(nrow(H))
    for (k, i) in enumerate(ph)
        P.age[k] < 15 && (nchild[i] += 1)
    end
    wa = findall(==(1), P.working_age)
    # design matrix
    regs = sort(unique(string.(P.region)))
    regs = length(regs) > 16 ? regs[1:16] : regs
    Pw = P[wa, :]
    cols = Vector{Vector{Float64}}([ones(length(wa)), Float64.(Pw.age), Float64.(Pw.age) .^ 2 ./ 100, Float64.(Pw.female),
        Float64.(Pw.head), Float64.(Pw.married), Float64.(Pw.urban), nchild[ph[wa]],
        Float64.(Pw.educ .== "p"), Float64.(Pw.educ .== "s"), Float64.(Pw.educ .== "t")])
    for r in regs[2:end]
        push!(cols, Float64.(string.(Pw.region) .== r))
    end
    X = hcat(cols...)
    # drop constant columns (other than the intercept)
    keepc = [j == 1 || length(unique(X[:, j])) > 1 for j in 1:size(X, 2)]
    X = X[:, keepc]
    y = Int.(Pw.occ)
    B, r2 = try
        mlogit(X, y, 4)
    catch e
        push!(logv, "multinomial logit failed ($(sprint(showerror, e))) - occupation shares used")
        zeros(size(X, 2), 4), NaN
    end
    push!(logv, @sprintf("multinomial logit (occupation): %d working-age persons, pseudo-R2 = %.3f", length(y), r2))
    V = X * B
    V .-= maximum(V, dims = 2)
    logp = V .- log.(sum(exp.(V), dims = 2))
    sigma = Float64(get(mb.meta, "mincer_sigma", 0.9))
    labt = sort(unique(string.(P.labtype)))
    MicroModel(mb, H, P, ph, wa, logp, sigma, W, fpw, spw, labt, r2, logv)
end

# ================================================================================================= CGE link
struct LinkData
    d::Dict{Tuple{String,Int,String,String},Float64}
    years::Vector{Int}
    scenarios::Vector{String}
    comgroup::Dict{String,String}
end

function LinkData(df::DataFrame, C)
    d = Dict{Tuple{String,Int,String,String},Float64}()
    for r in eachrow(df)
        d[(r.scenario, r.year, r.var, r.item)] = r.value
    end
    cg = Dict(cc => commodity_group(C, cc) for cc in C.c)
    LinkData(d, sort(unique(df.year)), unique(df.scenario), cg)
end

"Years of scenario s with CGE results (years after a failed solve are absent)."
_solved(L::LinkData, s) = Set(k[2] for k in keys(L.d) if k[1] == s && k[3] == "pop")

_lv(L::LinkData, s, y, v, it = "") = get(L.d, (s, y, v, it), NaN)
_ratio(a, b) = (isnan(a) || isnan(b) || b == 0) ? 1.0 : a / b

"Shock ratios (scenario s, year y) relative to year by of the same scenario."
function ms_shocks(L::LinkData, C, s, y, by)
    r(v, it = "") = _ratio(_lv(L, s, y, v, it), _lv(L, s, by, v, it))
    sh = Dict{String,Any}()
    hh = collect(C.h)
    sh["pop"] = Dict(h => r("pop", h) for h in hh)
    sh["cons"] = Dict(h => r("cons_pc", h) for h in hh)
    sh["income_pc"] = Dict(h => _ratio(_lv(L, s, y, "yi", h) / _lv(L, s, y, "pop", h), _lv(L, s, by, "yi", h) / _lv(L, s, by, "pop", h)) for h in hh)
    sh["other"] = Dict(h => _ratio((_lv(L, s, y, "yi", h) - _lv(L, s, y, "ylab", h)) / _lv(L, s, y, "pop", h),
        (_lv(L, s, by, "yi", h) - _lv(L, s, by, "ylab", h)) / _lv(L, s, by, "pop", h)) for h in hh)
    labs = [ff for ff in C.flab if haskey(L.d, (s, by, "wage", ff))]
    sh["wage"] = Dict(ff => r("wage", ff) for ff in labs)
    sh["emp_ag"] = Dict(ff => r("emp_ag", ff) for ff in labs)
    sh["emp_nag"] = Dict(ff => r("emp_nag", ff) for ff in labs)
    sh["farm"] = r("va_farm"); sh["se"] = r("va_se"); sh["cpi"] = r("cpi")
    # group price indices by household type (Laspeyres, consumption of year by as weights)
    gp = Dict{String,Dict{String,Float64}}()
    for h in hh
        gp[h] = Dict{String,Float64}()
        for g in MS_GROUPS
            num = 0.0; den = 0.0
            for cc in C.c
                L.comgroup[cc] == g || continue
                q = get(L.d, (s, by, "qh", cc * "|" * h), 0.0)
                q == 0 && continue
                num += _lv(L, s, y, "pq", cc) * q; den += _lv(L, s, by, "pq", cc) * q
            end
            gp[h][g] = den > 0 ? num / den : sh["cpi"]
        end
    end
    sh["pgroup"] = gp
    sh
end

function shock_rows(sh, s, y)
    rows = Tuple{String,Int,String,String,Float64}[]
    for k in ("pop", "cons", "income_pc", "other", "wage", "emp_ag", "emp_nag")
        for (it, v) in sort(collect(sh[k]), by = first)
            push!(rows, (s, y, k, it, v))
        end
    end
    for k in ("farm", "se", "cpi")
        push!(rows, (s, y, k, "", sh[k]))
    end
    for (h, d) in sort(collect(sh["pgroup"]), by = first), g in MS_GROUPS
        push!(rows, (s, y, "price_" * g, h, d[g]))
    end
    rows
end

# ================================================================================================= simulation
_gumbel(rng, dims...) = -log.(-log.(rand(rng, dims...)))

"One draw for one scenario-year: household weights, welfare, occupations, income components."
function ms_simulate(M::MicroModel, sh, rng, opt)
    H = M.H
    nh = nrow(H)
    w_h = [H.wgt[i] * get(sh["pop"], H.cgehh[i], 1.0) for i in 1:nh]
    if opt[:price_effects]
        pidx = [exp(sum(M.W[i, k] * log(sh["pgroup"][H.cgehh[i]][MS_GROUPS[k]]) for k in eachindex(MS_GROUPS))) for i in 1:nh]
    else
        pidx = ones(nh)
    end
    y0 = Float64.(H.income)
    if M.P === nothing
        ratio = [get(sh["income_pc"], H.cgehh[i], 1.0) for i in 1:nh]
        welfare = Float64.(H.welfare) .* ratio ./ pidx
        comp = Dict("wage" => zeros(nh), "farm" => zeros(nh), "se" => zeros(nh), "other" => y0 .* ratio, "pidx" => pidx)
        return w_h, welfare, Int[], comp
    end
    P = M.P
    np_ = nrow(P)
    ph = M.ph
    w_p = w_h[ph]
    wb_p = Float64.(H.wgt)[ph]
    occ0 = Int.(P.occ)
    occ = copy(occ0)
    lab = string.(P.labtype)
    if opt[:occupational_choice] && !isempty(M.wa)
        score = M.logp .+ _gumbel(rng, size(M.logp)...)
        wapos = Dict(p => k for (k, p) in enumerate(M.wa))
        for Lt in M.labtypes
            inL = [p for p in M.wa if lab[p] == Lt]
            isempty(inL) && continue
            for e in (1, 2, 3)
                g = e == 3 ? get(sh["emp_ag"], Lt, 1.0) : get(sh["emp_nag"], Lt, 1.0)
                base_n = sum(wb_p[p] for p in inL if occ0[p] == e; init = 0.0)
                current = sum(w_p[p] for p in inL if occ[p] == e; init = 0.0)
                δ = base_n * g - current
                abs(δ) < 1e-9 && continue
                if δ < 0
                    cand = [p for p in inL if occ[p] == e]
                    sort!(cand, by = p -> score[wapos[p], e])                 # least attached leave first
                else
                    cand = [p for p in inL if occ[p] == 4]
                    sort!(cand, by = p -> -score[wapos[p], e])                # most attracted enter first
                end
                isempty(cand) && continue
                cw = cumsum(w_p[cand])
                k = searchsortedfirst(cw, abs(δ))
                k = min(k, length(cand))
                for p in cand[1:k]
                    occ[p] = δ < 0 ? 4 : e
                end
            end
        end
    end
    # wages
    wg = [get(sh["wage"], l, 1.0) for l in lab]
    wage = zeros(np_)
    for p in 1:np_
        if occ[p] == 1
            wage[p] = occ0[p] == 1 ? P.wage[p] * wg[p] : exp(P.lnw_hat[p] + M.sigma * randn(rng)) * wg[p]
        end
    end
    if opt[:wage_recalibration]
        for Lt in M.labtypes
            m1 = [p for p in 1:np_ if lab[p] == Lt && occ[p] == 1]
            m0 = [p for p in 1:np_ if lab[p] == Lt && occ0[p] == 1]
            (isempty(m1) || isempty(m0)) && continue
            base_mean = sum(P.wage[m0] .* wb_p[m0]) / sum(wb_p[m0])
            sim_mean = sum(wage[m1] .* w_p[m1]) / sum(w_p[m1])
            sim_mean > 0 && (wage[m1] .*= base_mean * get(sh["wage"], Lt, 1.0) / sim_mean)
        end
    end
    wage_h = zeros(nh); n_farm = zeros(nh); n_se = zeros(nh)
    for p in 1:np_
        i = ph[p]
        wage_h[i] += wage[p]
        occ[p] == 3 && (n_farm[i] += 1)
        occ[p] == 2 && (n_se[i] += 1)
    end
    farm_h = M.fpw .* n_farm .* sh["farm"]
    se_h = M.spw .* n_se .* sh["se"]
    oth = [H.other_inc[i] * get(sh["other"], H.cgehh[i], 1.0) for i in 1:nh]
    y1 = wage_h .+ farm_h .+ se_h .+ oth
    ratio = [y0[i] > 0 ? clamp(y1[i] / y0[i], 0.05, 20.0) : 1.0 for i in 1:nh]
    welfare = Float64.(H.welfare) .* ratio ./ pidx
    comp = Dict("wage" => wage_h, "farm" => farm_h, "se" => se_h, "other" => oth, "pidx" => pidx)
    w_h, welfare, occ, comp
end

"Median welfare over iterations (+ macro consistency); occupations of the first draw; mean income components."
function ms_point(M::MicroModel, sh, opt, n_iter, seed)
    rng = MersenneTwister(seed)
    wels = Vector{Vector{Float64}}(); occs = Vector{Vector{Int}}(); comps = Vector{Dict{String,Vector{Float64}}}()
    w_h = Float64[]
    for _ in 1:(M.P === nothing ? 1 : max(1, n_iter))      # no random component without persons
        w_h, wel, occ, comp = ms_simulate(M, sh, rng, opt)
        push!(wels, wel); push!(occs, occ); push!(comps, comp)
    end
    welfare = length(wels) == 1 ? wels[1] : [wmedian([w[i] for w in wels]) for i in eachindex(wels[1])]
    if opt[:macro_consistency]
        H = M.H
        for h in unique(H.cgehh)
            m = H.cgehh .== h
            pw0 = H.wgt[m] .* H.hsize[m]; pw1 = w_h[m] .* H.hsize[m]
            mean0 = sum(H.welfare[m] .* pw0) / sum(pw0)
            mean1 = sum(welfare[m] .* pw1) / sum(pw1)
            mean1 > 0 && (welfare[m] .*= mean0 * get(sh["cons"], h, 1.0) / mean1)
        end
    end
    comp = Dict(k => sum(c[k] for c in comps) ./ length(comps) for k in keys(comps[1]))
    w_h, welfare, occs[1], comp
end

# ================================================================================================= driver
"""Files for the distributive analysis (dasp_report.jl): households by scenario and year;
hh[(s, y)] = (population factor by household type, welfare, income components)."""
function dasp_export(folder, country, tag, mb, M, sims, yrs, by, hh)
    H = M.H; n = nrow(H)
    ys = [y for y in yrs if y == by || y % 5 == 0 || y == yrs[end]]
    g9(x) = isfinite(x) ? @sprintf("%.9g", x) : ""
    D = DataFrame(hhid = string.(H.hhid), area = string.(H.area), region = string.(H.region), cgehh = string.(H.cgehh),
        hsize = g9.(Float64.(H.hsize)), wgt = g9.(Float64.(H.wgt)), pline = g9.(Float64.(H.pline)))
    ed = fill(NaN, n)
    if M.P !== nothing
        for i in 1:nrow(M.P)
            e = M.P.educ_years[i]
            (M.P.age[i] >= 15 && !ismissing(e) && isfinite(e)) || continue
            h = M.ph[i]
            (isnan(ed[h]) || e > ed[h]) && (ed[h] = e)
        end
    end
    D.educ = [isnan(e) ? "" : @sprintf("%g", e) for e in ed]
    for g in MS_GROUPS
        D[!, "w_" * g] = g9.(Float64.(H[!, "w_" * g]))
    end
    W = DataFrame(scenario = String[], year = Int[], cgehh = String[], factor = String[])
    for s in sims, y in ys
        haskey(hh, (s, y)) || continue
        f, wel, comp = hh[(s, y)]
        for h in sort(collect(keys(f)))
            push!(W, (s, y, string(h), @sprintf("%.12g", f[h])))
        end
        D[!, "y|$s|$y"] = g9.(wel)
        if M.P !== nothing
            for (k, c) in (("wage", "wage"), ("farm", "farm"), ("se", "se"), ("oth", "other"))
                D[!, "$k|$s|$y"] = g9.(comp[c])
            end
        end
    end
    CSV.write(joinpath(folder, "dasp_data.csv"), D)
    CSV.write(joinpath(folder, "dasp_weights.csv"), W)
    _writejson(joinpath(folder, "dasp_meta.json"), Dict{String,Any}("country" => country, "tag" => tag, "tier" => mb.tier,
        "survey" => get(mb.meta, "survey", ""), "welfare_unit" => get(mb.meta, "welfare_unit", ""), "base_year" => by,
        "final_year" => yrs[end], "years" => ys, "scenarios" => collect(String, sims)))
    nothing
end

"""
    microsim(c, run_id; iterations=5, seed=20240101, occupational_choice=true, wage_recalibration=true,
             price_effects=true, macro_consistency=true, years=nothing, progress) -> Dict

Runs the microsimulation on the results of run `run_id` (needs microlink.csv, written by runs from this version on)
and writes countries/<c>/results/<run_id>/microsim/: summary, deciles, gic, labour, income, shocks (CSV), info.json,
log.txt and the Excel report SDGSIM-Microsim-<c>-<run_id>.xlsx. `years`: nothing (survey year, every 5th year and the
last year), "all", or a vector of years.
"""
function microsim(c::AbstractString, run_id::AbstractString; iterations = 5, seed = 20240101, occupational_choice = true,
    wage_recalibration = true, price_effects = true, macro_consistency = true, years = nothing,
    progress = (msg, frac) -> nothing, dasp = true, dasp_options = nothing)
    t0 = time()
    rdir = joinpath(country_dir(c), "results", run_id)
    lf = joinpath(rdir, "microlink.csv")
    isfile(lf) || error("run $run_id has no microlink.csv (made before the microsimulation was added) - run the scenarios again")
    out = joinpath(rdir, "microsim")
    mkpath(out)
    logv = String[]
    say(m, f) = (push!(logv, m); progress(m, f))
    say("Microsimulation of $c, run $run_id - reading the micro database", 0.02)
    b = get_base(c)
    C = b.C
    mb = load_microbase(c)
    mb === nothing && error("no micro database and no poverty data for $c")
    say("micro database: $(mb.tier) - $(get(mb.meta, "survey", "")) ($(nrow(mb.H)) households" *
        (mb.P === nothing ? ")" : ", $(nrow(mb.P)) persons)"), 0.05)
    M = MicroModel(mb; logv = logv)
    progress(logv[end], 0.1)
    L = LinkData(CSV.read(lf, DataFrame; stringtype = String, missingstring = nothing,
            types = Dict(:item => String, :var => String, :scenario => String)), C)
    sims = vcat([s for s in L.scenarios if s == "base"], [s for s in L.scenarios if s != "base"])
    ry = L.years
    sy = Int(something(get(mb.meta, "survey_year", nothing), ry[1]))
    by = clamp(sy, ry[1], ry[end])
    yrs = years === nothing ? [y for y in ry if y >= by && (y == by || y % 5 == 0 || y == ry[end])] :
          years == "all" ? [y for y in ry if y >= by] : sort(unique([Int(y) for y in years if by <= Int(y) <= ry[end] && Int(y) in ry]))
    by in yrs || pushfirst!(yrs, by)
    # a scenario is simulated only for the years that the CGE model solved
    solved = Dict(s => _solved(L, s) for s in sims)
    notes = Any[get(mb.meta, "notes", String[])...]
    for s in sims
        miss = [y for y in yrs if !(y in solved[s])]
        isempty(miss) && continue
        msg = !(by in solved[s]) ? "Scenario $s is left out: the CGE model has no solution for the reference year $by." :
              "Scenario $s: the CGE model has no solution for $(join(miss, ", ")); these years are left out (no growth incidence curve and income table if the final year is missing)."
        push!(notes, msg)
        say("*** " * msg, 0.1)
    end
    sims = [s for s in sims if by in solved[s]]
    isempty(sims) && error("no scenario has CGE results for the reference year $by")
    opt = Dict(:occupational_choice => occupational_choice && M.P !== nothing, :wage_recalibration => wage_recalibration,
        :price_effects => price_effects, :macro_consistency => macro_consistency)
    say("survey year $sy, reference year $by; years $(join(yrs, ", ")); scenarios $(join(sims, ", "))", 0.1)
    H = M.H
    z = Float64.(H.pline)
    groups = ["National", "Rural", "Urban"]
    gmask = Dict("National" => trues(nrow(H)), "Rural" => H.area .== "rural", "Urban" => H.area .== "urban")
    regs = sort(unique(filter(!=(""), string.(H.region))))
    if 2 <= length(regs) <= 20
        for r in regs
            push!(groups, r); gmask[r] = string.(H.region) .== r
        end
    end
    summ = DataFrame(scenario = String[], year = Int[], group = String[], metric = String[], value = Float64[])
    dec = DataFrame(scenario = String[], year = Int[], decile = Int[], mean_welfare = Float64[])
    labt = DataFrame(scenario = String[], year = Int[], labtype = String[], occupation = String[], persons = Float64[])
    inc = DataFrame(scenario = String[], decile = Int[], wage = Float64[], farm = Float64[], selfemp = Float64[],
        other = Float64[], price_index = Float64[])
    shk = DataFrame(scenario = String[], year = Int[], shock = String[], item = String[], ratio = Float64[])
    store = Dict{Tuple{String,Int},Tuple{Vector{Float64},Vector{Float64}}}()
    hhr = Dict{Tuple{String,Int},Any}()          # households of every scenario and year for the distributive analysis
    npts = length(sims) * length(yrs); k = 0
    for (si, s) in enumerate(sims)
        for y in yrs
            k += 1
            y in solved[s] || continue
            sh = ms_shocks(L, C, s, y, by)
            foreach(r -> push!(shk, r), shock_rows(sh, s, y))
            # common random numbers: the same draws for every scenario in a year, so that scenario
            # differences come from the shocks only (not from sampling noise)
            w_h, wel, occ, comp = ms_point(M, sh, opt, iterations, seed + y)
            pw = w_h .* Float64.(H.hsize)
            for g in groups
                m = gmask[g]
                any(m) || continue
                for (met, v) in ms_summary(wel[m], z[m], pw[m])
                    push!(summ, (s, y, g, met, v))
                end
            end
            for (d, v) in enumerate(quantile_means(wel, pw, 10))
                push!(dec, (s, y, d, v))
            end
            store[(s, y)] = (wel, pw)
            hhr[(s, y)] = (sh["pop"], wel, comp)
            if M.P !== nothing
                wp = w_h[M.ph]
                for Lt in M.labtypes, o in 1:4
                    msk = [i for i in 1:nrow(M.P) if M.P.labtype[i] == Lt && M.P.working_age[i] == 1 && occ[i] == o]
                    push!(labt, (s, y, Lt, OCC_NAMES[o], sum(wp[msk]; init = 0.0)))
                end
            end
            if y == yrs[end]
                o = sortperm(Float64.(H.welfare))
                pw0 = Float64.(H.wgt .* H.hsize)
                cw = cumsum(pw0[o]) ./ sum(pw0)
                grp = zeros(Int, nrow(H))
                grp[o] = min.(floor.(Int, cw .* 10 .- 1e-12), 9)
                for d in 0:9
                    m = grp .== d
                    ww = w_h[m]
                    av(v) = sum(v[m] .* ww) / sum(ww)
                    push!(inc, (s, d + 1, av(comp["wage"]), av(comp["farm"]), av(comp["se"]), av(comp["other"]), av(comp["pidx"])))
                end
            end
            nat = filter(r -> r.group == "National" && r.scenario == s && r.year == y, summ)
            g(mt) = nat.value[findfirst(==(mt), nat.metric)]
            say(@sprintf("  %-14s %d  headcount %6.2f%%  Gini %5.2f   (%.0f s)", s, y, g("p0"), g("gini"), time() - t0), 0.1 + 0.85 * k / npts)
        end
    end
    fy = yrs[end]
    gic = DataFrame(scenario = String[], percentile = Int[], growth = Float64[], vs_base = Float64[])
    b0 = haskey(store, ("base", fy)) ? quantile_means(store[("base", fy)]..., 100) : nothing
    for s in sims
        haskey(store, (s, fy)) || continue
        a = quantile_means(store[(s, by)]..., 100)
        bq = quantile_means(store[(s, fy)]..., 100)
        for p in 1:100
            push!(gic, (s, p, 100 * (bq[p] / a[p] - 1), (b0 === nothing || s == "base") ? NaN : 100 * (bq[p] / b0[p] - 1)))
        end
    end
    dasp_export(out, c, "$(c)-$(run_id)", mb, M, sims, yrs, by, hhr)
    tabs = Dict(:summary => summ, :deciles => dec, :gic => gic, :labour => labt, :income => inc, :shocks => shk)
    for (n, df) in tabs
        CSV.write(joinpath(out, "$(n).csv"), df)
    end
    info = Dict{String,Any}("country" => c, "run_id" => run_id, "tier" => mb.tier, "survey" => get(mb.meta, "survey", ""),
        "survey_year" => sy, "base_year" => by, "final_year" => fy, "years" => yrs, "scenarios" => sims, "groups" => groups,
        "households" => nrow(H), "persons" => M.P === nothing ? 0 : nrow(M.P),
        "population_million" => sum(H.wgt .* H.hsize) / 1e6, "welfare_unit" => get(mb.meta, "welfare_unit", ""),
        "options" => Dict(string(k) => v for (k, v) in opt), "iterations" => iterations, "seed" => seed,
        "mlogit_pseudo_r2" => isnan(M.pseudo_r2) ? nothing : M.pseudo_r2,
        "notes" => notes, "generated" => string(now()), "seconds" => round(time() - t0, digits = 1))
    rep = joinpath(out, "SDGSIM-Microsim-$(c)-$(run_id).xlsx")
    try
        write_microsim_report(rep, tabs, info)
        info["report"] = rep
    catch e
        push!(logv, "Excel report not written: " * sprint(showerror, e))
    end
    _writejson(joinpath(out, "info.json"), info)
    say(@sprintf("done in %.0f s", time() - t0), dasp ? 0.9 : 1.0)
    if dasp
        try
            DaspReport.run(out; options = something(dasp_options, Dict{String,Any}()), progress = (m, f) -> say(m, 0.9 + 0.1 * f))
        catch e          # the microsimulation results stay valid
            say("*** distributive analysis (DASP) failed: " * sprint(showerror, e), 1.0)
        end
    end
    write(joinpath(out, "log.txt"), join(logv, "\n"))
    info
end

"Result table of the microsimulation of a run (:summary, :deciles, :gic, :labour, :income, :shocks) or :info (Dict)."
function microsim_results(c::AbstractString, run_id::AbstractString, table::Symbol)
    d = joinpath(country_dir(c), "results", run_id, "microsim")
    table == :info && return _todict(JSON3.read(read(joinpath(d, "info.json"), String)))
    f = joinpath(d, "$(table).csv")
    isfile(f) || error("no microsimulation table $table for run $run_id of $c")
    CSV.read(f, DataFrame; stringtype = String, missingstring = nothing,
        types = Dict(:scenario => String, :group => String, :item => String, :labtype => String), validate = false)
end

"""Distributive analysis (DASP) of the simulated households of a run: inequality, poverty, curves, decompositions, dominance,
polarization, pro-poor growth, targeting, elasticities, progressivity, multidimensional measures. `options`: see DaspReport.OPTIONS.
The microsimulation runs it with the default options."""
run_dasp(c::AbstractString, run_id::AbstractString; options = Dict{String,Any}(), progress = (msg, frac) -> nothing) =
    DaspReport.run(joinpath(country_dir(c), "results", run_id, "microsim"); options = options, progress = progress)

"Results of the distributive analysis: :index, :tables, :curves, :notes (DataFrames) or :info (Dict)."
function dasp_results(c::AbstractString, run_id::AbstractString, table::Symbol)
    d = joinpath(country_dir(c), "results", run_id, "microsim")
    table == :info && return _todict(JSON3.read(read(joinpath(d, "dasp_info.json"), String)))
    df = CSV.read(joinpath(d, "dasp_$(table).csv"), DataFrame; types = String, missingstring = nothing)
    for n in ("value", "x", "y", "lb", "ub")
        n in names(df) && (df[!, n] = [something(tryparse(Float64, v), NaN) for v in df[!, n]])
    end
    df
end
has_dasp(c::AbstractString, run_id::AbstractString) = isfile(joinpath(country_dir(c), "results", run_id, "microsim", "dasp_info.json"))
can_dasp(c::AbstractString, run_id::AbstractString) = DaspReport.has_data(joinpath(country_dir(c), "results", run_id, "microsim"))

"true if the run has microsimulation results."
has_microsim(c::AbstractString, run_id::AbstractString) = isfile(joinpath(country_dir(c), "results", run_id, "microsim", "info.json"))
"true if the run can be microsimulated (has microlink.csv)."
can_microsim(c::AbstractString, run_id::AbstractString) = isfile(joinpath(country_dir(c), "results", run_id, "microlink.csv"))

# ================================================================================================= Excel report
function write_microsim_report(path, tabs, info)
    S = tabs[:summary]
    lab = Dict(m => l for (m, l, _) in MS_METRICS)
    # headline: national indicators, scenario x metric rows, years in columns
    yrs = sort(unique(S.year))
    head = DataFrame(scenario = String[], indicator = String[])
    for y in yrs
        head[!, string(y)] = Float64[]
    end
    for s in unique(S.scenario), (m, l, _) in MS_METRICS
        row = Any[s, l]
        for y in yrs
            i = findfirst(r -> r.scenario == s && r.year == y && r.group == "National" && r.metric == m, eachrow(S))
            push!(row, i === nothing ? NaN : S.value[i])
        end
        push!(head, row)
    end
    S2 = copy(S); S2.indicator = [get(lab, m, m) for m in S2.metric]
    cover = DataFrame(item = ["Country", "Run", "Micro database", "Survey", "Survey year", "Reference year (shocks = 1)",
            "Final year", "Scenarios", "Households", "Persons", "Population represented (million)", "Welfare unit",
            "Options", "Iterations", "Occupation logit pseudo-R2", "Generated"],
        value = string.([info["country"], info["run_id"], info["tier"], info["survey"], info["survey_year"], info["base_year"],
            info["final_year"], join(info["scenarios"], ", "), info["households"], info["persons"],
            round(info["population_million"], digits = 3), info["welfare_unit"],
            join(["$k=$v" for (k, v) in info["options"]], "; "), info["iterations"],
            something(info["mlogit_pseudo_r2"], "-"), info["generated"]]))
    method = DataFrame(step = ["1 Reweighting", "2 Occupations", "3 Incomes", "4 Prices", "5 Welfare", "Notes"],
        description = [
            "Household weights grow with the CGE population of rural / urban households (h-rur / h-urb).",
            "Persons tier only: multinomial logit (wage employee / non-farm self-employed / farmer / not working) on working-age " *
            "persons; job queuing (random Gumbel draws) moves people until employment of each labour type (f-labn/f-labs/f-labt) " *
            "matches the CGE change in agricultural (farmers) and non-agricultural (wage, self-employed) employment.",
            "Persons tier: wages scale with the CGE average wage of the labour type (new wage earners: Mincer wage + random " *
            "residual; mean re-calibrated); farm / self-employment income per worker with CGE value added per worker in " *
            "agriculture / informal activities; other income with CGE non-labour income per capita. Other tiers: CGE " *
            "per-capita income of the household type.",
            "Household Cobb-Douglas price index over 5 consumption groups (food, health+education, housing+energy, durables, " *
            "other) with CGE composite prices (PQ) weighted by CGE household consumption.",
            "Welfare = base welfare x income ratio / price index; median over iterations; optional macro consistency: mean of " *
            "rural / urban welfare rescaled to the CGE change in real per-capita consumption.",
            join(info["notes"], " ")])
    labour = nrow(tabs[:labour]) > 0 ? tabs[:labour] :
             DataFrame(note = ["No person-level micro data (tier $(info["tier"])): no labour-market results."])
    XLSX.writetable(path, "Cover" => cover, "Headline" => head, "Summary" => S2, "Deciles" => tabs[:deciles],
        "GIC" => tabs[:gic], "Labour market" => labour, "Income sources" => tabs[:income],
        "CGE shocks" => tabs[:shocks], "Method" => method; overwrite = true)
    path
end
