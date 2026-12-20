#=
Micro databases for the SDGSIM microsimulation (src/microsim.jl), one per country with household survey microdata.

    julia --project=. builder/microbase.jl <extracted-survey-root> [Country ...]

Writes countries/<Country>/microsim/: households.csv, persons.csv (persons tier), meta.json, build_log.txt.
Countries without a micro database use the synthetic tier (built at run time from the poverty module).

Tiers and sources
  persons     Benin, BurkinaFaso, CotedIvoire, Mali, Niger, Senegal, Togo  EHCVM 2018/19 (ehcvm_welfare, _conso, _individu)
              Uganda       UNPS 2019/20 micro database of the Excel version (SDGSIM-Excel/microsim/data/microbase)
              SierraLeone  SLIHS 2018 (SDGSIM-SierraLeone/data/survey/SLIHS2018: consexp + ind)
  households  Malawi (IHS4), Tanzania (NPS4), Nigeria (NLSS), Ethiopia (ESS4): consumption aggregates of
              builder/surveys.jl (no person-level labour data extracted)
<extracted-survey-root> = folder with one sub-folder per survey, extracted with `builder/surveys.jl extract`
(EHCVM: BEN BFA CIV MLI NER SEN TGO; MWI, TZA5, NGA, ETH).

Method (as build_microbase.py of the Excel version)
  * labour type: f-labn (no or primary education), f-labs (secondary), f-labt (post-secondary)
  * occupation of working-age persons (15-64): wage employee > non-farm self-employed > farmer > not working
  * wages: reported wage; Mincer regression (OLS of log wage on years of education, its square, age, its square,
    female, urban, regions) predicts wages of wage earners without a reported wage and of new wage earners
  * household income = max(consumption, wages); the rest is split into farm / non-farm self-employment income
    (by number of workers) and other income (OTHER_SHARE = 15% if the household has self-employed members, else 100%)
  * budget shares over 5 groups: food, health+education, housing+energy, durables, other
  * poverty line: survey line where the welfare measure carries one (EHCVM zref, UNPS spline), otherwise the line that
    reproduces the survey poverty headcount on the welfare measure
=#

include("surveys.jl")          # loaders of the LES estimation (load_ehcvm, load_mwi, ...); main() not run on include
using Statistics, Random, Dates

const MB_ROOT = dirname(@__DIR__)
const OTHER_SHARE = 0.15
const EHCVM_COUNTRIES = Dict("BEN" => "Benin", "BFA" => "BurkinaFaso", "CIV" => "CotedIvoire", "MLI" => "Mali",
    "NER" => "Niger", "SEN" => "Senegal", "TGO" => "Togo")
const HH_TIER = Dict("MWI" => "Malawi", "TZA" => "Tanzania", "NGA" => "Nigeria", "ETH" => "Ethiopia")
const UGA_MB = normpath(joinpath(MB_ROOT, "..", "SDGSIM-Excel", "microsim", "data", "microbase"))
const SLE_SURVEY = normpath(joinpath(MB_ROOT, "..", "SDGSIM-SierraLeone", "data", "survey", "SLIHS2018"))
const GSH = ["w_food", "w_hlthedu", "w_housing", "w_durables", "w_other"]

labtype(e) = e in ("n", "p") ? "f-labn" : e == "s" ? "f-labs" : "f-labt"
fnum(x) = x === missing || x === nothing ? NaN : Float64(x)

"weighted quantile"
function wquantile(x, w, q)
    o = sortperm(x)
    cw = cumsum(w[o]) ./ sum(w)
    x[o][min(searchsortedfirst(cw, q), length(x))]
end

"poverty line reproducing the weighted headcount of the flag `poor` on the welfare measure"
function pline_from_flag(welfare, poor, popw)
    p0 = sum(popw .* poor) / sum(popw)
    wquantile(welfare, popw, p0)
end

"Mincer wage equation on wage earners with a reported wage: (lnw_hat for everybody, sigma, R2, n)."
function mincer(P::DataFrame)
    regs = sort(unique(P.region))
    X(df) = hcat(ones(nrow(df)), df.educ_years, df.educ_years .^ 2, df.age, df.age .^ 2, Float64.(df.female),
        Float64.(df.urban), [Float64.(df.region .== r) for r in regs[2:end]]...)
    sel = (P.occ .== 1) .& (P.wage_obs .> 0)
    Xs = X(P[sel, :])
    y = log.(P.wage_obs[sel])
    β = Xs \ y
    r = y .- Xs * β
    σ = sqrt(sum(r .^ 2) / max(1, length(y) - size(Xs, 2)))
    r2 = 1 - sum(r .^ 2) / sum((y .- mean(y)) .^ 2)
    X(P) * β, σ, r2, count(sel)
end

"Household income by source from persons (wages, occupations) and household consumption `cons`."
function incomes!(H::DataFrame, P::DataFrame)
    idx = Dict(h => i for (i, h) in enumerate(H.hhid))
    n = nrow(H)
    wage_inc = zeros(n); n_wage = zeros(Int, n); n_se = zeros(Int, n); n_farm = zeros(Int, n); n_wa = zeros(Int, n)
    for r in eachrow(P)
        i = idx[r.hhid]
        wage_inc[i] += r.wage
        n_wage[i] += r.occ == 1; n_se[i] += r.occ == 2; n_farm[i] += r.occ == 3; n_wa[i] += r.working_age
    end
    H.wage_inc = wage_inc; H.n_wage = n_wage; H.n_se = n_se; H.n_farm = n_farm; H.n_wa = n_wa
    H.income = max.(H.cons, wage_inc)
    resid = H.income .- wage_inc
    nself = n_se .+ n_farm
    osh = [k > 0 ? OTHER_SHARE : 1.0 for k in nself]
    H.other_inc = resid .* osh
    selfinc = resid .* (1 .- osh)
    H.farm_inc = [nself[i] > 0 ? selfinc[i] * n_farm[i] / nself[i] : 0.0 for i in 1:n]
    H.se_inc = [nself[i] > 0 ? selfinc[i] * n_se[i] / nself[i] : 0.0 for i in 1:n]
    H
end

"Finish persons (labour type, Mincer wages) and households (incomes); returns (meta additions, log lines)."
function finish_persons!(H, P, note)
    P.labtype = labtype.(P.educ)
    P.working_age = Int.((P.age .>= 15) .& (P.age .<= 64))
    P.occ = [P.working_age[i] == 1 ? P.occ[i] : 4 for i in 1:nrow(P)]
    P.wage_obs = [P.occ[i] == 1 ? P.wage_obs[i] : 0.0 for i in 1:nrow(P)]
    lnw, σ, r2, nw = mincer(P)
    P.lnw_hat = lnw
    P.wage_imputed = Int.((P.occ .== 1) .& (P.wage_obs .<= 0))
    P.wage = [P.occ[i] == 1 ? (P.wage_obs[i] > 0 ? P.wage_obs[i] : exp(lnw[i])) : 0.0 for i in 1:nrow(P)]
    note(@sprintf("Mincer regression: %d wage earners with a reported wage, R2 = %.3f, sigma = %.3f", nw, r2, σ))
    note(@sprintf("wage employees: %d (wage imputed for %d)", count(==(1), P.occ), sum(P.wage_imputed)))
    incomes!(H, P)
    w = H.wgt
    tot = Dict(k => sum(H[!, k] .* w) for k in ("wage_inc", "farm_inc", "se_inc", "other_inc"))
    s = sum(values(tot))
    note("income composition (weighted): " * join(["$k $(@sprintf("%.1f", 100 * tot[k] / s))%" for k in ("wage_inc", "farm_inc", "se_inc", "other_inc")], ", "))
    pw = Dict{Tuple{String,Int},Float64}()
    hix = Dict(h => i for (i, h) in enumerate(H.hhid))
    wp = H.wgt[[hix[h] for h in P.hhid]]
    for (i, r) in enumerate(eachrow(P))
        r.working_age == 1 || continue
        pw[(r.labtype, r.occ)] = get(pw, (r.labtype, r.occ), 0.0) + wp[i]
    end
    note("working-age persons by labour type x occupation (weighted, '000; 1 wage, 2 self-employed, 3 farmer, 4 not working):")
    for L in ("f-labn", "f-labs", "f-labt")
        note("  $L: " * join(["$o: $(round(Int, get(pw, (L, o), 0.0) / 1000))" for o in 1:4], "  "))
    end
    Dict{String,Any}("mincer_sigma" => σ, "mincer_r2" => r2)
end

function write_mb(country, H, P, meta, log)
    d = joinpath(MB_ROOT, "countries", country, "microsim")
    mkpath(d)
    H.cgehh = [a == "urban" ? "h-urb" : "h-rur" for a in H.area]
    H.popw = H.wgt .* H.hsize
    # budget shares
    tot = sum(Matrix(H[!, GSH]), dims = 2)[:, 1]
    avg = [sum(H[!, g] .* H.wgt) for g in GSH]; avg ./= sum(avg)
    for (k, g) in enumerate(GSH)
        H[!, g] = [tot[i] > 0 ? H[i, g] / tot[i] : avg[k] for i in 1:nrow(H)]
    end
    hc = 100 * sum(H.popw .* (H.welfare .< H.pline)) / sum(H.popw)
    push!(log, @sprintf("poverty headcount at the poverty line: %.2f%% (rural %.2f%%, urban %.2f%%)", hc,
        [100 * sum(H.popw[m] .* (H.welfare[m] .< H.pline[m])) / sum(H.popw[m]) for m in (H.area .== "rural", H.area .== "urban")]...))
    push!(log, @sprintf("households %d, population represented %.2f million", nrow(H), sum(H.popw) / 1e6))
    push!(log, "budget shares (weighted): " * join(["$(g[3:end]) $(@sprintf("%.1f", 100 * avg[k]))%" for (k, g) in enumerate(GSH)], ", "))
    hcols = ["hhid", "area", "cgehh", "region", "hsize", "wgt", "popw", "welfare", "pline", "income"]
    P === nothing || append!(hcols, ["wage_inc", "farm_inc", "se_inc", "other_inc", "n_wage", "n_se", "n_farm", "n_wa"])
    append!(hcols, GSH)
    CSV.write(joinpath(d, "households.csv"), H[!, hcols])
    if P !== nothing
        P.urban = Int.(P.urban)
        CSV.write(joinpath(d, "persons.csv"), P[!, ["hhid", "pid", "female", "head", "married", "age", "educ", "educ_years",
            "labtype", "working_age", "occ", "wage", "wage_obs", "wage_imputed", "lnw_hat", "urban", "region"]])
    else
        rm(joinpath(d, "persons.csv"); force = true)
    end
    meta["headcount"] = hc
    meta["built"] = string(Dates.now())
    meta["notes"] = vcat(get(meta, "notes", String[]), log[1:min(end, 3)])
    open(io -> JSON3.pretty(io, JSON3.write(meta)), joinpath(d, "meta.json"), "w")
    write(joinpath(d, "build_log.txt"), join(log, "\n"))
    println("OK $country: $(meta["tier"]) - $(nrow(H)) households" * (P === nothing ? "" : ", $(nrow(P)) persons") *
            @sprintf(", headcount %.1f%%", hc))
end

# ================================================================================================= EHCVM (persons)
function ehcvm_educ(e)
    e === missing && return ("n", 0.0)
    e in (1, 2) ? ("n", 0.0) : e == 3 ? ("p", 6.0) : e in (4, 5) ? ("s", 10.0) : e in (6, 7) ? ("s", 13.0) :
    e == 8 ? ("t", 15.0) : e == 9 ? ("t", 17.0) : ("n", 0.0)
end

function build_ehcvm(src, iso)
    country = EHCVM_COUNTRIES[iso]
    log = String[]; note(m) = push!(log, m)
    l = lowercase(iso)
    note("SDGSIM micro database - $country, EHCVM 2018/19 ($(Dates.now()))")
    df, meta = load_ehcvm(src, iso)
    regtb = DataFrame(readstat(joinpath(src, iso, "ehcvm_welfare_$(l)2018.dta"); usecols = [:hhid, :region]))
    reglab = Dict(string(Int(h)) => titlecase(string(r)) for (h, r) in zip(regtb.hhid, valuelabels(regtb.region)))
    hh = string.(Int.(df["hhid"]))
    H = DataFrame(hhid = hh, area = String.(df["area"]), region = [get(reglab, h, "") for h in hh],
        hsize = Float64.(df["hhsize"]), wgt = Float64.(df["hhweight"]), welfare = Float64.(df["pcexp"]),
        pline = Float64.(df["zref"]), cons = Float64.(df["dtot"]))
    for g in GROUPS
        H[!, "w_"*g[3:end]] = haskey(df, g) ? [isnan(x) ? 0.0 : Float64(x) for x in df[g]] : zeros(nrow(H))
    end
    H = H[(H.wgt .> 0) .& .!isnan.(H.welfare) .& (H.hsize .> 0), :]
    I = DataFrame(readstat(joinpath(src, iso, "ehcvm_individu_$(l)2018.dta");
        usecols = [:hhid, :numind, :resid, :sexe, :age, :lien, :mstat, :milieu, :educ_hi, :activ7j, :activ12m, :branch, :csp,
            :salaire], apply_value_labels = false))
    I = I[coalesce.(I.resid, 0) .== 1, :]
    I.hhid = string.(Int.(I.hhid))
    hset = Set(H.hhid)
    I = I[[h in hset for h in I.hhid], :]
    rg = Dict(zip(H.hhid, H.region))
    ed = ehcvm_educ.(I.educ_hi)
    working = [(coalesce(a, 0) == 1) || (coalesce(b, 0) in (1, 2)) for (a, b) in zip(I.activ7j, I.activ12m)]
    occ = map(eachindex(working)) do i
        working[i] || return 4
        c = coalesce(I.csp[i], 0); br = coalesce(I.branch[i], 0)
        c in 1:6 && return 1
        br in (1, 2) ? 3 : 2
    end
    P = DataFrame(hhid = I.hhid, pid = Int.(I.numind), female = Int.(coalesce.(I.sexe, 1) .== 2),
        head = Int.(coalesce.(I.lien, 0) .== 1), married = Int.(in.(coalesce.(I.mstat, 0), Ref((2, 3, 4)))),
        age = Float64.(coalesce.(I.age, 30)), educ = first.(ed), educ_years = last.(ed), occ = occ,
        wage_obs = [fnum(x) for x in I.salaire], urban = Int.(coalesce.(I.milieu, 2) .== 1), region = [rg[h] for h in I.hhid])
    P.wage_obs = [isnan(x) ? 0.0 : x for x in P.wage_obs]
    note(@sprintf("households %d, resident persons %d", nrow(H), nrow(P)))
    m = finish_persons!(H, P, note)
    merge!(m, Dict{String,Any}("tier" => "persons", "survey" => "EHCVM 2018/19", "survey_year" => 2018,
        "welfare_unit" => "FCFA per person per year (spatially and temporally deflated, pcexp)", "currency" => "XOF",
        "notes" => ["Persons tier: EHCVM 2018/19 harmonised files (ehcvm_welfare, ehcvm_conso, ehcvm_individu); poverty line zref " *
                    "(national); occupation from activity status (7 days / 12 months), socio-professional category (csp 1-6 = " *
                    "wage employee) and branch (agriculture/livestock/fishing = farmer); wages = annual main-job wage (salaire)."]))
    write_mb(country, H, P, m, log)
end

# ================================================================================================= Uganda (Excel microbase)
const UGA_GROUP = Dict("c-agr" => "food", "c-fsh" => "food", "c-food" => "food", "c-hotelrest" => "food",
    "c-edu" => "hlthedu", "c-health" => "hlthedu", "c-realestate" => "housing", "c-elegaswat" => "housing", "c-for" => "housing",
    "c-machineryeq" => "durables", "c-metal" => "durables", "c-nonmetallic" => "durables", "c-woodpaper" => "durables")

function build_uganda()
    log = String[]; note(m) = push!(log, m)
    note("SDGSIM micro database - Uganda, UNPS 2019/20 micro database of the Excel version ($UGA_MB)")
    Hx = CSV.read(joinpath(UGA_MB, "households.csv"), DataFrame; types = Dict(:hhid => String))
    Px = CSV.read(joinpath(UGA_MB, "persons.csv"), DataFrame; types = Dict(:hhid => String))
    mx = JSON3.read(read(joinpath(UGA_MB, "microbase_meta.json"), String))
    H = DataFrame(hhid = Hx.hhid, area = [u == 1 ? "urban" : "rural" for u in Hx.urban], region = String.(Hx.region_name),
        hsize = Float64.(Hx.hsize), wgt = Float64.(Hx.wgt), welfare = Float64.(Hx.welfare), pline = Float64.(Hx.spline),
        cons = Float64.(Hx.nrrexp30), income = Float64.(Hx.income), wage_inc = Float64.(Hx.wage_inc),
        farm_inc = Float64.(Hx.farm_inc), se_inc = Float64.(Hx.se_inc), other_inc = Float64.(Hx.other_inc),
        n_wage = Int.(Hx.n_wage), n_se = Int.(Hx.n_se), n_farm = Int.(Hx.n_farm), n_wa = Int.(Hx.n_wa))
    for g in GSH
        H[!, g] = zeros(nrow(H))
    end
    for c in names(Hx)
        startswith(c, "w_c-") || continue
        g = "w_" * get(UGA_GROUP, c[3:end], "other")
        H[!, g] .+= coalesce.(Hx[!, c], 0.0)
    end
    regname = Dict(1 => "Central", 2 => "Eastern", 3 => "Northern", 4 => "Western")
    P = DataFrame(hhid = Px.hhid, pid = Px.pid, female = Px.female, head = Px.head, married = Px.married, age = Float64.(Px.age),
        educ = String.(Px.educ), educ_years = Float64.(Px.educ_years), labtype = labtype.(String.(Px.educ)),
        working_age = Px.working_age, occ = Px.occ, wage = Float64.(Px.wage), wage_obs = Float64.(coalesce.(Px.wage_obs, 0.0)),
        wage_imputed = Px.wage_imputed, lnw_hat = Float64.(Px.lnw_hat), urban = Px.urban,
        region = [get(regname, r, "Other") for r in Px.region])
    note(@sprintf("households %d, persons %d (income by source and Mincer wages as built by build_microbase.py)", nrow(H), nrow(P)))
    note("labour types f-lab-{r,u}{n,p} -> f-labn, {s} -> f-labs, {t} -> f-labt; 29 commodity budget shares -> 5 groups")
    m = Dict{String,Any}("tier" => "persons", "survey" => "UNPS 2019/20", "survey_year" => 2019,
        "mincer_sigma" => Float64(mx["mincer_sigma"]),
        "welfare_unit" => "UGX per adult equivalent per month (2009/10 prices)", "currency" => "UGX",
        "notes" => ["Persons tier: UNPS 2019/20 micro database of the SDGSIM Excel version (build_microbase.py: official " *
                    "welfare and poverty line, occupations, Mincer wages, income by source)."])
    write_mb("Uganda", H, P, m, log)
end

# ================================================================================================= Sierra Leone (SLIHS 2018)
function sle_educ(b8)
    s = lowercase(strip(string(coalesce(b8, ""))))
    s == "" || s == "none" ? ("n", 0.0) :
    startswith(s, "npse") ? ("p", 6.0) :
    s == "bece" ? ("s", 9.0) :
    startswith(s, "vocational") ? ("s", 11.0) :
    s in ("wassce", "gce o level") ? ("s", 12.0) :
    s == "gce a level" ? ("s", 13.0) :
    startswith(s, "first degree") ? ("t", 16.0) :
    startswith(s, "higher") ? ("t", 18.0) : ("t", 14.0)      # teaching, nursing, technical, other certificate/diploma
end

const SLE_FARM = r"(?i)growing|farming|animal|raising|fishing|aquaculture|forestry|logging|support activities for crop|plant propagation|hunting"

function build_sierraleone()
    log = String[]; note(m) = push!(log, m)
    note("SDGSIM micro database - Sierra Leone, SLIHS 2018 ($SLE_SURVEY)")
    c = CSV.read(joinpath(SLE_SURVEY, "slihs2018_consexp.csv"), DataFrame; stringtype = String)
    c = c[coalesce.(c.consexp, 0) .> 0, :]
    hh = string.(c._cluster, "_", c._hhno)
    H = DataFrame(hhid = hh, area = lowercase.(String.(c.rururb)), region = String.(c.region), hsize = Float64.(c.hhsize),
        wgt = Float64.(c.wta_hh), welfare = Float64.(c.welfare), cons = Float64.(c.consexp),
        w_food = Float64.(coalesce.(c.foodexp, 0)), w_hlthedu = Float64.(coalesce.(c.hltheduc, 0)),
        w_housing = Float64.(coalesce.(c.housing, 0)), w_durables = Float64.(coalesce.(c.durables, 0)),
        w_other = Float64.(coalesce.(c.purchase, 0)))
    H.pline = fill(pline_from_flag(H.welfare, Float64.(coalesce.(c.poor_abs, 0)), H.wgt .* H.hsize), nrow(H))
    I = CSV.read(joinpath(SLE_SURVEY, "slihs2018_ind.csv"), DataFrame; stringtype = String,
        select = [:_cluster, :_hhno, :_indno, :a1, :a2, :a4, :a6, :b8, :h4, :h13b, :h15, :h22a, :h22b, :h23a, :h23b])
    I.hhid = string.(I._cluster, "_", I._hhno)
    hset = Set(H.hhid)
    I = I[[h in hset for h in I.hhid], :]
    rg = Dict(zip(H.hhid, H.region)); ar = Dict(zip(H.hhid, H.area))
    ed = sle_educ.(I.b8)
    sstr(x) = lowercase(strip(string(coalesce(x, ""))))
    occ = map(1:nrow(I)) do i
        w = sstr(I.h4[i])
        (startswith(w, "yes") || startswith(w, "no, home")) || return 4
        st = sstr(I.h15[i])
        (startswith(st, "employee") || startswith(st, "paid appr")) && return 1
        startswith(w, "no, home") && return 3
        occursin(SLE_FARM, string(coalesce(I.h13b[i], ""))) ? 3 : 2
    end
    per = Dict("month" => 12.0, "week" => 52.0, "day" => 250.0, "hour" => 2000.0, "year" => 1.0)
    num(x) = x isa Number ? Float64(x) : something(tryparse(Float64, string(coalesce(x, ""))), NaN)
    wage = map(1:nrow(I)) do i
        a = num(I.h22a[i]); b = num(I.h22b[i]); u = num(I.h23a[i]); p = get(per, sstr(I.h23b[i]), NaN)
        v = (isnan(a) ? 0.0 : a) + (isnan(b) ? 0.0 : b)
        (v <= 0 || isnan(p)) ? 0.0 : v * p / (isnan(u) || u <= 0 ? 1.0 : u)
    end
    P = DataFrame(hhid = I.hhid, pid = Int.(I._indno), female = Int.(sstr.(I.a2) .== "female"), head = Int.(sstr.(I.a1) .== "head"),
        married = Int.(startswith.(sstr.(I.a6), "married") .| startswith.(sstr.(I.a6), "informal")),
        age = [isnan(num(x)) ? 30.0 : num(x) for x in I.a4], educ = first.(ed), educ_years = last.(ed), occ = occ, wage_obs = wage,
        urban = Int.([ar[h] == "urban" for h in I.hhid]), region = [rg[h] for h in I.hhid])
    # pay recorded in Leones instead of thousand Leones (consumption aggregate unit): > 150 million Le a year and > 5 times
    # the household's consumption
    cons = Dict(zip(H.hhid, H.cons))
    fixu = [P.wage_obs[i] > 150_000 && P.wage_obs[i] > 5 * cons[P.hhid[i]] for i in 1:nrow(P)]
    P.wage_obs[fixu] ./= 1000
    note(@sprintf("households %d, persons %d; %d wages recorded in Leones rescaled to thousand Leones", nrow(H), nrow(P), count(fixu)))
    m = finish_persons!(H, P, note)
    merge!(m, Dict{String,Any}("tier" => "persons", "survey" => "SLIHS 2018", "survey_year" => 2018,
        "welfare_unit" => "thousand Leones per adult equivalent per year (welfare, deflated)", "currency" => "SLL",
        "notes" => ["Persons tier: SLIHS 2018 (consexp aggregate, individual file: education b8, labour h4/h13b/h15, cash and " *
                    "in-kind pay h22-h23); poverty line reproduces poor_abs (absolute poverty)."]))
    write_mb("SierraLeone", H, P, m, log)
end

# ================================================================================================= households tier
function build_hh(src, iso)
    country = HH_TIER[iso]
    log = String[]; note(m) = push!(log, m)
    df, meta = LOADERS[iso](src)
    note("SDGSIM micro database - $country, $(meta.survey) consumption aggregate (households tier; $(Dates.now()))")
    n = nrows(df)
    H = DataFrame(hhid = string.(1:n), area = String.(df["area"]), region = fill("", n), hsize = Float64.(df["hhsize"]),
        wgt = Float64.(df["wta_hh"]), welfare = Float64.(df["welfare"]), poor = Float64.(df["poor"]))
    for g in GROUPS
        H[!, "w_"*g[3:end]] = haskey(df, g) ? [isnan(x) ? 0.0 : Float64(x) for x in df[g]] : zeros(n)
    end
    H = H[(H.wgt .> 0) .& .!isnan.(H.welfare) .& (H.welfare .> 0) .& (H.hsize .> 0), :]
    H.pline = fill(pline_from_flag(H.welfare, H.poor, H.wgt .* H.hsize), nrow(H))
    H.income = H.welfare .* H.hsize
    note(@sprintf("households %d; poverty line %.1f reproduces the survey headcount on the welfare measure", nrow(H), H.pline[1]))
    m = Dict{String,Any}("tier" => "households", "survey" => meta.survey, "survey_year" => meta.year,
        "welfare_unit" => "local currency per person per year (survey welfare measure)",
        "notes" => ["Households tier: $(meta.survey) consumption aggregate and budget shares (builder/surveys.jl); no person-level " *
                    "labour data, so incomes follow the CGE per-capita income of rural / urban households (no occupational choice)."])
    write_mb(country, H, nothing, m, log)
end

function main_mb(args)
    src = isempty(args) ? "" : args[1]
    todo = length(args) > 1 ? args[2:end] :
           vcat(collect(values(EHCVM_COUNTRIES)), ["Uganda", "SierraLeone"], collect(values(HH_TIER)))
    inv = Dict(v => k for (k, v) in merge(EHCVM_COUNTRIES, HH_TIER))
    for c in todo
        try
            c == "Uganda" ? build_uganda() : c == "SierraLeone" ? build_sierraleone() :
            haskey(EHCVM_COUNTRIES, get(inv, c, "")) ? build_ehcvm(src, inv[c]) :
            haskey(HH_TIER, get(inv, c, "")) ? build_hh(src, inv[c]) : println("SKIP $c: no survey microdata")
        catch e
            println("FAILED $c: ", sprint(showerror, e))
        end
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    main_mb(ARGS)
end
