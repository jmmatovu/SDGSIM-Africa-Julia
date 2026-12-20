#=
LES / household-survey parameters for SDGSIM-Africa country models.
Julia port of SDGSIM-Africa/builder/surveys/estimate_les_africa.py (+ extract_zip.py).

    julia --project=<SDGSIM-Africa-Julia> builder/surveys.jl <extracted-survey-root> [ISO3 ...] [--out DIR]
    julia --project=<SDGSIM-Africa-Julia> builder/surveys.jl list <zip>
    julia --project=<SDGSIM-Africa-Julia> builder/surveys.jl extract <zip> <destdir> [pattern ...]

<extracted-survey-root> holds one sub-folder per survey (BEN BFA CIV MLI NER SEN TGO MWI TZA5 UGA NGA ETH GHA),
extracted from the (untrusted) survey zips with `extract` (members with absolute paths, '..' or ':' are refused).

Method (identical to the Python script)
  1. Working-Leser Engel curves by WLS (household weights), separately for rural and urban households:
         w_ig = a_g + b_g ln(x_i/n_i) + c_g ln(n_i) + e_ig
  2. eta_g = 1 + b_g / mean(w_g)  (weighted means).
  3. Engel aggregation imposed by a proportional adjustment (sum_g w_g eta_g = 1).
  4. Frisch = -36 * cpc^-0.36, cpc = mean annual per-capita consumption in US$ (WDI PA.NUS.FCRF, survey years).
  5. Households, population, mean household size, poverty headcount, Gini of the survey welfare measure.
Outputs: <out>/<iso3>-les-parameters.csv, <iso3>-survey-summary.csv, survey_index.csv (GHA -> <out>/flagged/).

Numerical replication notes (so that the 4-decimal outputs match the Python/pandas/numpy run digit for digit):
  * .dta columns keep their storage type (Int8/Int16/Int32/Float32/Float64); integer columns with Stata missing
    values (incl. extended .a-.z) become Float64 with NaN, Float32 stays Float32 (pandas.read_stata behaviour).
  * numpy semantics are reproduced where they matter: pairwise summation (np.sum, incl. float32 accumulation and the
    8192-element buffered chunks when casting float32 -> float64 in np.average), sequential np.cumsum, np.log of an
    int8 array computed in float16, int8 x float32 -> float32 products, numpy rounding round(np.float64, n) =
    rint(x*10^n)/10^n, pandas groupby/pivot sums with Kahan compensation, DataFrame.sum(axis=1) left to right.
  * CSVs are written like pandas.to_csv (CRLF, minimal quoting, Python float repr).
=#

using ReadStatTables, DataFrames, CSV, JSON3, ZipFile, Statistics, LinearAlgebra, Printf

const SURVEYS_JL_ROOT = dirname(@__DIR__)
const SURVEYS_OUT = joinpath(SURVEYS_JL_ROOT, "data", "surveys")
const WDI_DIR = joinpath(SURVEYS_JL_ROOT, "data", "surveys", "wdi")
const GROUPS = ["g_food", "g_hlthedu", "g_housing", "g_durables", "g_other"]

# =============================================================================================== numpy-like numerics
"numpy pairwise summation (loops_utils.h.src), accumulating in eltype(a)."
function _pairwise(a::AbstractVector{T}, lo::Int, n::Int) where {T}
    if n < 8
        res = zero(T)
        @inbounds for i in 0:n-1
            res += a[lo+i]
        end
        return res
    elseif n <= 128
        @inbounds begin
            r1 = a[lo]; r2 = a[lo+1]; r3 = a[lo+2]; r4 = a[lo+3]
            r5 = a[lo+4]; r6 = a[lo+5]; r7 = a[lo+6]; r8 = a[lo+7]
            i = 8
            while i < n - (n % 8)
                r1 += a[lo+i]; r2 += a[lo+i+1]; r3 += a[lo+i+2]; r4 += a[lo+i+3]
                r5 += a[lo+i+4]; r6 += a[lo+i+5]; r7 += a[lo+i+6]; r8 += a[lo+i+7]
                i += 8
            end
            res = ((r1 + r2) + (r3 + r4)) + ((r5 + r6) + (r7 + r8))
            while i < n
                res += a[lo+i]
                i += 1
            end
        end
        return res
    else
        n2 = n ÷ 2
        n2 -= n2 % 8
        return _pairwise(a, lo, n2) + _pairwise(a, lo + n2, n - n2)
    end
end

"np.sum(a) for a float array (no casting): pairwise in the array's own precision."
npsum(a::AbstractVector{T}) where {T<:AbstractFloat} = zero(T) + _pairwise(a, 1, length(a))
npsum(a::AbstractVector{<:Integer}) = sum(Int64, a)

"np.sum(a, dtype=float64) of a non-float64 array: buffered cast in 8192-element chunks, pairwise per chunk."
function npsum_cast64(a::AbstractVector)
    a isa AbstractVector{Float64} && return npsum(a)
    b = Float64.(a)
    s = 0.0
    i = 1
    while i <= length(b)
        m = min(8192, length(b) - i + 1)
        s += _pairwise(b, i, m)
        i += m
    end
    return s
end

"numpy result dtype of a binary op between arrays of eltypes A and B (only the cases used here)."
function np_result(A::Type, B::Type)
    A === B && return A
    (A === Float64 || B === Float64) && return Float64
    if A === Float32 || B === Float32
        o = A === Float32 ? B : A
        return o in (Int8, Int16, UInt8, UInt16, Float16) ? Float32 : Float64
    end
    return promote_type(A, B)
end

"np.average(a, weights=w)."
function npaverage(a::AbstractVector, w::AbstractVector)
    A, W = eltype(a), eltype(w)
    R = A <: Integer ? Float64 : np_result(A, W)          # numpy: integer a -> result_type(a, w, 'f8')
    if R === Float64
        scl = npsum_cast64(w)
        prod = Float64.(a) .* Float64.(w)
        return npsum(prod) / scl
    else                                                    # float32 arithmetic
        scl = npsum(R.(w))
        prod = R.(a) .* R.(w)
        return npsum(prod) / scl
    end
end

"np.cumsum: sequential."
function npcumsum(a::AbstractVector{T}) where {T}
    out = similar(a)
    s = zero(T)
    @inbounds for i in eachindex(a)
        s += a[i]
        out[i] = s
    end
    return out
end

"np.log of an array: int8/uint8 -> float16, int16 -> float32, else float64 (numpy ufunc type resolution)."
function nplog(a::AbstractVector{T}) where {T}
    if T in (Int8, UInt8, Bool)
        return [Float16(log(Float32(x))) for x in a]
    elseif T in (Int16, UInt16, Float32)
        return [log(Float32(x)) for x in a]
    else
        return [log(Float64(x)) for x in a]
    end
end

"round(np.float64(x), n) / round(np.float32(x), n): numpy's rint(x*10^n)/10^n in the value's precision."
function npround(x::T, n::Integer) where {T<:AbstractFloat}
    f = T(10.0^n)
    return round(x * f) / f            # RoundNearest = ties to even = rint
end
npround(x::Float64) = round(Int, x)    # round(np.float64) -> int, half to even

"Python float repr (shortest round-trip, Python layout)."
function pyrepr(x::AbstractFloat)
    isnan(x) && return "nan"
    isinf(x) && return x > 0 ? "inf" : "-inf"
    s = repr(x)
    s = replace(s, r"f0$" => "")
    neg = startswith(s, "-")
    s = lstrip(s, '-')
    if occursin(r"[ef]", s)
        mant, ex = split(s, r"[ef]")
        e = parse(Int, ex)
    else
        mant, e = s, 0
    end
    ip, fp = occursin('.', mant) ? split(mant, '.') : (mant, "")
    digits = ip * fp
    point = length(ip) + e
    k = findfirst(!=('0'), digits)
    k === nothing && return (neg ? "-" : "") * "0.0"
    digits = digits[k:end]
    point -= k - 1
    digits = rstrip(digits, '0')
    exp10 = point - 1
    body = if -4 <= exp10 < 16
        if point <= 0
            "0." * "0"^(-point) * digits
        elseif point >= length(digits)
            digits * "0"^(point - length(digits)) * ".0"
        else
            digits[1:point] * "." * digits[point+1:end]
        end
    else
        m = length(digits) == 1 ? digits : digits[1:1] * "." * digits[2:end]
        m * "e" * (exp10 < 0 ? "-" : "+") * lpad(string(abs(exp10)), 2, '0')
    end
    return (neg ? "-" : "") * body
end
pyrepr(x::Integer) = string(x)

"Python format(x, ',.0f')."
function fmt_thousands(x::Real)
    s = @sprintf("%.0f", x)
    neg = startswith(s, "-")
    d = lstrip(s, '-')
    parts = String[]
    while length(d) > 3
        pushfirst!(parts, d[end-2:end])
        d = d[1:end-3]
    end
    pushfirst!(parts, d)
    return (neg ? "-" : "") * join(parts, ",")
end
f3(x) = @sprintf("%.3f", x)
f4(x) = @sprintf("%.4f", x)
g4(x) = @sprintf("%.4g", x)

"pandas Series.median (NaN skipped)."
function nanmedian(v::AbstractVector)
    x = sort(filter(!isnan, Float64.(v)))
    n = length(x)
    n == 0 && return NaN
    return isodd(n) ? x[(n+1)÷2] : (x[n÷2] + x[n÷2+1]) / 2
end

# =============================================================================================== tables
"Minimal column table (ordered names + column vectors), standing in for a pandas DataFrame."
mutable struct Tab
    names::Vector{String}
    cols::Dict{String,AbstractVector}
end
Tab() = Tab(String[], Dict{String,AbstractVector}())
Base.getindex(t::Tab, k::AbstractString) = haskey(t.cols, k) ? t.cols[k] : error("column $k not found")
function Base.setindex!(t::Tab, v::AbstractVector, k::AbstractString)
    haskey(t.cols, k) || push!(t.names, String(k))
    t.cols[String(k)] = v
end
Base.haskey(t::Tab, k::AbstractString) = haskey(t.cols, k)
nrows(t::Tab) = isempty(t.names) ? 0 : length(t.cols[t.names[1]])
rows(t::Tab, idx) = Tab(copy(t.names), Dict{String,AbstractVector}(k => v[idx] for (k, v) in t.cols))

"pandas.read_stata(path, convert_categoricals=False) restricted to `cols` (nothing = all, in file order)."
function rd(path::AbstractString; cols=nothing)
    tb = cols === nothing ? readstat(path; apply_value_labels=false) :
         readstat(path; usecols=Symbol.(cols), apply_value_labels=false)
    df = DataFrame(tb; copycols=false)
    t = Tab()
    for n in names(df)
        t[n] = pycol(df[!, n])
    end
    return t
end

function pycol(v::AbstractVector)
    T = nonmissingtype(eltype(v))
    if T <: AbstractString
        return String[ismissing(x) ? "" : String(x) for x in v]
    elseif T <: Integer
        if any(ismissing, v)
            return Float64[ismissing(x) ? NaN : Float64(x) for x in v]
        end
        return Vector{T}(collect(v))
    elseif T === Float32
        return Float32[ismissing(x) ? NaN32 : x for x in v]
    elseif T <: Real
        return Float64[ismissing(x) ? NaN : Float64(x) for x in v]
    else
        return collect(v)
    end
end

asf(v::AbstractVector) = Float64.(v)
"fillna(0)"
f0(v::AbstractVector{<:AbstractFloat}) = [isnan(x) ? zero(x) : x for x in v]
f0(v::AbstractVector) = v
"DataFrame[cols].fillna(0).sum(axis=1): columns added left to right in float64 (exact for integer columns)."
function rowsum(cols::AbstractVector...)
    n = length(cols[1])
    out = zeros(Float64, n)
    for c in cols
        c0 = f0(c)
        @inbounds for i in 1:n
            out[i] += Float64(c0[i])
        end
    end
    return out
end
rowsum(t::Tab, names::AbstractVector{<:AbstractString}) = rowsum((t[n] for n in names)...)

"key normalisation for joins/groupbys: numbers -> Float64 (int32 and float64 ids match), strings as is"
_key(x::AbstractString) = String(x)
_key(x::Real) = Float64(x)
_isnakey(x) = x isa Float64 && isnan(x)

"pandas groupby(keys).sum() (Kahan-compensated cython group_sum, NaN skipped, NaN keys dropped)."
function groupsum(keys::AbstractVector, vals::AbstractVector)
    sumx = Dict{Any,Float64}()
    comp = Dict{Any,Float64}()
    for i in eachindex(keys)
        k = _key(keys[i])
        _isnakey(k) && continue
        s = get!(sumx, k, 0.0)
        c = get!(comp, k, 0.0)
        val = Float64(vals[i])
        isnan(val) && continue
        y = val - c
        t = s + y
        c = (t - s) - y
        c != c && (c = 0.0)
        comp[k] = c
        sumx[k] = t
    end
    return sumx
end

"pivot_table(index=keys, columns=g, values=vals, aggfunc='sum', fill_value=0): Dict key => Dict g => sum"
function pivotsum(keys::AbstractVector, g::AbstractVector, vals::AbstractVector)
    s = groupsum([(_key(keys[i]), g[i]) for i in eachindex(keys)], vals)
    out = Dict{Any,Dict{Any,Float64}}()
    for ((k, gg), v) in s
        _isnakey(k) && continue
        get!(out, k, Dict{Any,Float64}())[gg] = v
    end
    return out
end
_key(x::Tuple) = x
_isnakey(x::Tuple) = false

"rows of `t` whose key is in `lookup` (inner join, left order) and the matching right-row positions"
function _match(t::Tab, key::AbstractString, lookup::Dict)
    li = Int[]
    ri = Any[]
    for (i, k) in enumerate(t[key])
        kk = _key(k)
        haskey(lookup, kk) && (push!(li, i); push!(ri, lookup[kk]))
    end
    return li, ri
end

"unique-key index of a Tab column"
function keyindex(t::Tab, key::AbstractString)
    d = Dict{Any,Int}()
    for (i, k) in enumerate(t[key])
        kk = _key(k)
        _isnakey(kk) && continue
        haskey(d, kk) && error("duplicate key $kk in join column $key")
        d[kk] = i
    end
    return d
end

"left.join(right[cols], how=:inner|:left) on key columns (right keys unique)"
function tjoin(left::Tab, lkey::AbstractString, right::Tab, rkey::AbstractString, cols; how=:inner)
    ix = keyindex(right, rkey)
    if how === :inner
        li, ri = _match(left, lkey, ix)
        out = rows(left, li)
        for c in cols
            out[c] = right[c][Int.(ri)]
        end
        return out
    else
        out = rows(left, 1:nrows(left))
        pos = [get(ix, _key(k), 0) for k in left[lkey]]
        for c in cols
            v = right[c]
            if all(>(0), pos)
                out[c] = v[pos]
            else
                out[c] = Float64[p == 0 ? NaN : Float64(v[p]) for p in pos]
            end
        end
        return out
    end
end

"inner join of a Tab with a pivot (Dict key => Dict g => value); adds columns `gcols` (missing cells = 0)"
function pjoin(left::Tab, lkey::AbstractString, piv::Dict, gcols)
    li = [i for (i, k) in enumerate(left[lkey]) if haskey(piv, _key(k))]
    out = rows(left, li)
    ks = [_key(k) for k in out[lkey]]
    for g in gcols
        out[g] = Float64[get(piv[k], g, 0.0) for k in ks]
    end
    return out
end

"Series.reindex(index).fillna(0) for a groupby result"
reindex0(s::Dict, keys::AbstractVector) = Float64[get(s, _key(k), 0.0) for k in keys]

where_(c, a, b) = [x ? a : b for x in c]

# =============================================================================================== WDI
function wdi(fname, iso, years)
    d = JSON3.read(read(joinpath(WDI_DIR, fname), String))[2]
    v = Dict{String,Float64}()
    for r in d
        if r["countryiso3code"] == iso && r["value"] !== nothing
            v[String(r["date"])] = Float64(r["value"])
        end
    end
    return npsum([v[string(y)] for y in years]) / length(years)
end
exr(iso, years) = wdi("wdi_PA.NUS.FCRF.json", iso, years)
cpi(iso, years) = wdi("wdi_FP.CPI.TOTL.json", iso, years)

# =============================================================================================== loaders
# Each loader returns (df::Tab, meta::NamedTuple). df: one row per household with columns
#   area ('rural'/'urban'), hhsize, wta_hh, wta_pop, g_* , pc, welfare, poor (0/1)

const EHCVM_POV = ["BEN" => 38.5, "BFA" => 41.4, "CIV" => 39.4, "MLI" => 42.1, "NER" => 40.8, "SEN" => 37.8,
                   "TGO" => 45.5]

function ehcvm_group(codpr)
    map(codpr) do c
        if c < 200
            "g_food"
        elseif c in (642, 643, 651) || 661 <= c <= 692
            "g_hlthedu"
        elseif c in (202, 203, 204, 205, 206, 303, 304, 331, 332, 333, 334, 601, 602, 608, 609, 610, 611, 648, 649)
            "g_housing"
        elseif 801 <= c <= 843 || 612 <= c <= 622 || 633 <= c <= 636
            "g_durables"
        else
            "g_other"
        end
    end
end

function load_ehcvm(src, iso)
    d = joinpath(src, iso)
    l = lowercase(iso)
    w = rd(joinpath(d, "ehcvm_welfare_$(l)2018.dta"))
    c = rd(joinpath(d, "ehcvm_conso_$(l)2018.dta"); cols=["hhid", "codpr", "depan"])
    g = ehcvm_group(c["codpr"])
    piv = pivotsum(c["hhid"], g, c["depan"])
    gcols = [x for x in GROUPS if any(haskey(v, x) for v in values(piv))]
    df = pjoin(w, "hhid", piv, gcols)
    df["area"] = where_(df["milieu"] .== 1, "urban", "rural")
    df["wta_hh"] = df["hhweight"]
    df["wta_pop"] = df["hhweight"] .* df["hhsize"]
    df["pc"] = df["dtot"] ./ df["hhsize"]
    df["welfare"] = df["pcexp"]
    df["poor"] = Float64.(df["pcexp"] .< df["zref"])
    ratio = rowsum(df, GROUPS) ./ df["dtot"]
    pov = Dict(EHCVM_POV)[iso]
    meta = (survey="EHCVM 2018/19", year=2018, years=(2018, 2019),
            files="ehcvm_welfare_$(l)2018.dta; ehcvm_conso_$(l)2018.dta ($(iso)_2018_EHCVM_v0x_M_Stata.zip)",
            notes="Consumption: EHCVM harmonised aggregate; groups built from ehcvm_conso (codpr/depan, all modes " *
                  "incl. own-consumption, gifts, imputed rent, durable use value); sum(depan)/dtot median " *
                  "$(f3(nanmedian(ratio))) (festival meals/clothing 152/521 included in conso items). " *
                  "Poverty: pcexp<zref (national line $(fmt_thousands(df["zref"][1])) FCFA/person/yr, spatially+temporally " *
                  "deflated per-capita welfare); published national $(pyrepr(pov))%. Currency FCFA (XOF).")
    return df, meta
end

function load_mwi(src)
    f = joinpath(src, "MWI", "MWI_2016_IHS-IV_v04_M_STATA14", "consumption_aggregate", "ihs4 consumption aggregate.dta")
    df = rd(f)
    r(k...) = rowsum(df, ["rexp_cat$x" for x in k])
    df["g_food"] = r("011", "012", "021", "111")
    df["g_hlthedu"] = r("061", "062", "063", "101")
    df["g_housing"] = r("041", "042", "044", "045")
    df["g_durables"] = r("051", "052", "053", "054", "055", "071", "091", "092")
    tot_all = r("01", "02", "03", "04", "05", "06", "07", "08", "09", "10", "11", "12")
    df["g_other"] = tot_all .- rowsum(df, ["g_food", "g_hlthedu", "g_housing", "g_durables"])
    df["area"] = where_(df["urban"] .== 1, "urban", "rural")
    df["wta_hh"] = df["hh_wgt"]
    df["wta_pop"] = df["hh_wgt"] .* df["hhsize"]             # float32 * int8 -> float32 (as numpy)
    df["pc"] = df["expagg"] ./ df["hhsize"]
    df["welfare"] = df["rexpaggpc"]
    df["poor"] = Float64.(df["poor"] .> 0)
    meta = (survey="IHS4 2016/17", year=2016, years=(2016, 2017),
            files="consumption_aggregate/ihs4 consumption aggregate.dta (MWI_2016_IHS-IV_v04_M_STATA14.zip)",
            notes="IHS4 (Apr 2016-Apr 2017) chosen over IHS5 2019/20 as closer to the 2017 base year. " *
                  "Consumption: NSO/WB IHS4 aggregate, components rexp_cat* (real, April 2016 prices; shares unaffected " *
                  "since one deflator per household). food=011+012+021(alcohol)+111(restaurants); hlthedu=06+10; " *
                  "housing=041+042(imputed rent)+044+045; durables=05(furnishings/appliances)+071+091+092 " *
                  "(IHS4 aggregate has no separate durable use value); other=rest. Frisch uses nominal expagg. " *
                  "Poverty: official 'poor' flag (pline_2016 = MWK 137,428 per capita/yr); published IHS4 51.5% " *
                  "(rural 59.5, urban 17.7). Gini of rexpaggpc. Currency MWK.")
    return df, meta
end

function load_tza(src)
    df = rd(joinpath(src, "TZA5", "consumption_real_y4.dta"))
    df["g_food"] = rowsum(df, ["foodIN", "foodOUT"])
    df["g_hlthedu"] = rowsum(df, ["health", "educa"])
    df["g_housing"] = rowsum(df, ["rent_exp", "nf_utilities"])
    df["g_durables"] = asf(f0(df["dur_exp"]))
    df["g_other"] = rowsum(df, ["nf_clothing", "nf_hhexpenses", "nf_transport", "nf_communic", "nf_recreat", "nf_other"])
    resid = (df["expm"] .- rowsum(df, GROUPS)) ./ df["expm"]
    df["area"] = where_(df["urban"] .== 2, "urban", "rural")
    df["wta_hh"] = df["hhweight"]
    df["wta_pop"] = df["hhweight"] .* df["hhsize"]
    df["pc"] = df["expm"] ./ df["hhsize"]
    lam = cpi("TZA", (2014, 2015)) / cpi("TZA", (2017, 2018))
    zline = 49320 * lam
    df["poor"] = Float64.(df["expmR_pae"] .< zline)
    df["welfare"] = df["expmR_pae"] .* df["adulteq"] ./ df["hhsize"]
    meta = (survey="NPS Wave 4 2014/15", year=2014, years=(2014, 2015),
            files="consumption_real_y4.dta (NPS4 aggregate re-released with NPS5, TZA_2020_NPS-R5_v02_M_STATA14.zip)",
            notes="NPS4 (Oct 2014-Nov 2015) used as the NPS wave closest to 2017 (NPS5 2020/21 also on disk); the " *
                  "NPS5-release revision of the NPS4 aggregate is used because it adds durable user cost and " *
                  "imputed rent. food=foodIN+foodOUT (incl. alcohol); hlthedu=health+educa; housing=rent_exp+" *
                  "nf_utilities (water, kerosene, lighting); durables=dur_exp (user cost); other=clothing, hh " *
                  "expenses, transport, communication, recreation, other. Groups vs expm residual median " *
                  "$(f4(nanmedian(resid))). Poverty: NO line in the file; HBS 2017/18 basic-needs line 49,320 " *
                  "TZS/AE/28d deflated by CPI ($(f3(lam))) = $(fmt_thousands(zline)) applied to expmR_pae (approximation; " *
                  "official HBS: 28.2% 2011/12, 26.4% 2017/18, mainland). Currency TZS.")
    return df, meta
end

function load_uga(src)
    b = joinpath(src, "UGA", "HH")
    p = rd(joinpath(src, "UGA", "pov2018_19.dta"))
    g1 = rd(joinpath(b, "GSEC1.dta"); cols=["hhid", "wgt"])
    B = rd(joinpath(b, "GSEC15B.dta"); cols=["hhid", "CEB07", "CEB09", "CEB11", "CEB013"])
    C = rd(joinpath(b, "GSEC15C.dta"); cols=["hhid", "CEC05", "CEC07", "CEC09", "coicop_2"])
    D = rd(joinpath(b, "GSEC15D.dta"); cols=["hhid", "CED03", "CED04", "CED05", "coicop_2"])
    vB = rowsum(B, ["CEB07", "CEB09", "CEB11", "CEB013"]) .* 52
    vC = rowsum(C, ["CEC05", "CEC07", "CEC09"]) .* 12
    vD = rowsum(D, ["CED03", "CED04", "CED05"])
    gB = fill("g_food", nrows(B))
    grp(c) = c in (6, 10) ? "g_hlthedu" : c == 4 ? "g_housing" : "g_other"
    gC = map(grp, C["coicop_2"])
    gD = map(grp, D["coicop_2"])
    gD = [c in (5, 7, 8, 9) ? "g_durables" : x for (c, x) in zip(D["coicop_2"], gD)]
    gC = [c in (1, 2, 11) ? "g_food" : x for (c, x) in zip(C["coicop_2"], gC)]
    piv = pivotsum(vcat(B["hhid"], C["hhid"], D["hhid"]), vcat(gB, gC, gD), vcat(vB, vC, vD))
    gcols = [x for x in GROUPS if any(haskey(v, x) for v in values(piv))]
    df = pjoin(p, "hhid", piv, gcols)
    df = tjoin(df, "hhid", g1, "hhid", ["wgt"]; how=:left)
    df = rows(df, findall(.!isnan.(df["welfare"]) .& .!isnan.(df["wgt"])))
    ratio = rowsum(df, GROUPS) ./ (df["nrrexp30"] .* 12)
    df["hhsize"] = df["hsize"]
    df["area"] = where_(df["urban"] .== 1, "urban", "rural")
    df["wta_hh"] = df["wgt"]
    df["wta_pop"] = df["wgt"] .* df["hsize"]
    df["pc"] = df["nrrexp30"] .* 12 ./ df["hsize"]
    df["poor"] = Float64.(df["welfare"] .< df["spline"])
    df["welfare"] = df["cpexp30"] ./ df["hsize"]
    meta = (survey="UNPS 2018/19", year=2018, years=(2018, 2019),
            files="pov2018_19.dta; HH/GSEC1.dta; HH/GSEC15B/C/D.dta (UGA_2018_UNPS_v02_M_STATA14.zip)",
            notes="UNPS 2018/19 used (closer to 2017 than 2019/20; both on disk). pov2018_19 has only the total and " *
                  "a food aggregate, so the 5 groups are rebuilt from the COICOP-coded consumption modules " *
                  "(15B food x52 incl. purchases at/away home, own produce, in-kind; 15C non-durables x12; 15D " *
                  "semi-durables/durables 12m; 15E non-consumption excluded). hlthedu=COICOP 06+10; housing=COICOP 04 " *
                  "(rent, imputed rent, water, energy); durables=15D COICOP 05/07/08/09 (purchases, no use value). " *
                  "Rebuilt total / official nrrexp30*12 median $(f3(nanmedian(ratio))). Frisch uses official nrrexp30. " *
                  "Poverty: welfare (per AE, 2009/10 prices) < spline (UBOS national line); UBOS UNHS 2019/20 20.3%. " *
                  "Weights: GSEC1 wgt (cross-section). Currency UGX.")
    return df, meta
end

function load_nga(src)
    df = rd(joinpath(src, "NGA", "Household", "totcons.dta"))
    fc = vcat([c for c in df.names if startswith(c, "food_own") || startswith(c, "food_purch")], ["food_meals20"])
    df["g_food"] = rowsum(df, fc)
    df["g_hlthedu"] = rowsum(df, ["edu29", "edu30", "health31", "health32"])
    df["g_housing"] = rowsum(df, ["rent33", "nonfood22", "nonfood23"])
    df["g_durables"] = asf(f0(df["nonfood26"]))
    df["g_other"] = rowsum(df, ["nonfood21", "nonfood24", "nonfood25", "nonfood27", "nonfood28"])
    resid = rowsum(df, GROUPS) ./ (df["totcons_pc"] .* df["hhsize"])
    df["area"] = where_(df["sector"] .== 1, "urban", "rural")
    df["wta_hh"] = df["wt_final"]
    df["wta_pop"] = df["popw"]
    df["pc"] = df["totcons_pc"]
    df["welfare"] = df["totcons_adj"]
    df["poor"] = Float64.(df["totcons_adj"] .< 137430)
    meta = (survey="NLSS 2018/19", year=2018, years=(2018, 2019),
            files="Household/totcons.dta (NGA_2018_LSS_v01_M_Stata.zip)",
            notes="Nigeria Living Standards Survey 2018/19 (NBS official poverty survey, 22,110 hh, Borno excluded) " *
                  "used instead of GHS-Panel W4 2018/19 because it carries the official consumption aggregate and " *
                  "poverty line. food=all food_own*/food_purch* (incl. alcohol) + meals out; hlthedu=edu29-30+" *
                  "health31-32; housing=rent33 (actual+imputed)+fuel+electricity; durables=nonfood26 'household " *
                  "items' (PROXY: aggregate excludes durables); other=transport, entertainment, services, clothing, " *
                  "petrol. Sum of groups / (totcons_pc*hhsize) median $(f4(nanmedian(resid))). Poverty: totcons_adj " *
                  "< NGN 137,430 per capita/yr (official); published 40.1% (rural 52.1, urban 18.0), Gini 35.1. " *
                  "Currency NGN.")
    return df, meta
end

function load_eth(src)
    d = joinpath(src, "ETH")
    df = rd(joinpath(d, "cons_agg_w4.dta"))
    a = rd(joinpath(d, "sect7a_hh_w4.dta"); cols=["household_id", "s7q02", "item_cd_30day"])
    b = rd(joinpath(d, "sect7b_hh_w4.dta"); cols=["household_id", "s7q04", "item_cd_12months"])
    h = rd(joinpath(d, "sect3_hh_w4.dta"); cols=["household_id", "s3q18"])
    av = f0(a["s7q02"]) .* 12
    bv = asf(f0(b["s7q04"]))
    sel(m) = findall(m)
    ir = sel(a["item_cd_30day"] .== 13)
    i_f = sel([x in (3, 7, 8, 9) for x in a["item_cd_30day"]])
    i_d = sel([x in (5, 6, 7, 8) for x in b["item_cd_12months"]])
    rent = groupsum(a["household_id"][ir], av[ir])
    fuel = groupsum(a["household_id"][i_f], av[i_f])
    dur = groupsum(b["household_id"][i_d], bv[i_d])
    health = groupsum(h["household_id"], h["s3q18"])
    ids = df["household_id"]
    df["rent"] = reindex0(rent, ids)
    df["fuel"] = reindex0(fuel, ids)
    df["dur"] = reindex0(dur, ids)
    df["health"] = reindex0(health, ids)
    nf = f0(df["nonfood_cons_ann"])
    fuelnf = min.(df["fuel"], nf)
    df["g_food"] = f0(df["food_cons_ann"]) .+ f0(df["fafh_cons_ann"])
    df["g_hlthedu"] = f0(df["educ_cons_ann"]) .+ df["health"]
    df["g_housing"] = f0(df["utilities_cons_ann"]) .+ df["rent"] .+ fuelnf
    df["g_durables"] = min.(df["dur"], max.(nf .- fuelnf, 0))
    df["g_other"] = max.(nf .- fuelnf .- df["g_durables"], 0)
    df = rows(df, findall(df["hh_size"] .> 0))
    df["hhsize"] = df["hh_size"]
    df["area"] = where_(df["saq14"] .== 2, "urban", "rural")
    df["wta_hh"] = df["pw_w4"]
    df["wta_pop"] = df["pw_w4"] .* df["hh_size"]
    df["pc"] = df["total_cons_ann"] ./ df["hh_size"]
    lam = cpi("ETH", (2018, 2019)) / cpi("ETH", (2015, 2016))
    zline = 7184 * lam
    df["poor"] = Float64.(df["spat_totcons_aeq"] .< zline)
    df["welfare"] = df["spat_totcons_aeq"] .* df["adulteq"] ./ df["hh_size"]
    meta = (survey="ESS Wave 4 2018/19", year=2018, years=(2018, 2019),
            files="cons_agg_w4.dta; sect7a_hh_w4.dta; sect7b_hh_w4.dta; sect3_hh_w4.dta (ETH_2018_ESS_v04_M_Stata.zip)",
            notes="ESS4 (Sep 2018-Aug 2019; new sample, urban representative). The ESS aggregate has only food, " *
                  "food away, education, utilities and 'selected' non-food; health (sect3 s3q18, 12m) and rent " *
                  "(sect7a item 13 x12) are ADDED from the modules; fuels (7a items 3,7,8,9) and durables (7b items " *
                  "5-8: kitchen equipment, linens, furniture, lamps; PURCHASES, no use value) are carved out of " *
                  "nonfood_cons_ann. Poverty: ESS has NO poverty line; HCES 2015/16 national line 7,184 birr/AE/yr " *
                  "inflated by CPI ($(f3(lam))) = $(fmt_thousands(zline)) applied to spat_totcons_aeq (food-price spatial " *
                  "adjustment only) - APPROXIMATE, not comparable with official HCES 2015/16 23.5% (rural 25.6, urban " *
                  "14.8). Currency ETB.")
    return df, meta
end

function load_gha(src)
    d = joinpath(src, "GHA")
    a = rd(joinpath(d, "agg", "aggregated_expenditure.dta"))
    p = rd(joinpath(d, "agg", "percapita_expenditure.dta"); cols=["hhno", "hhsize", "adult_eq_hhsize"])
    k = rd(joinpath(d, "GHA_2009_GSPS_v01_M_STATA8", "key_hhld_info.dta"); cols=["hhno", "urbrur", "hhweight3"])
    c = rd(joinpath(d, "agg", "consumption_expenditure.dta"); cols=["hhno", "item_id", "s11c"])
    keep = findall(.!isnan.(Float64.(c["item_id"])))
    piv = pivotsum(c["hhno"][keep], Float64.(c["item_id"][keep]), c["s11c"][keep])
    for x in 1.0:13.0
        any(haskey(v, x) for v in values(piv)) || error("GHA: item_id $x missing from S11C pivot")
    end
    # it[[...]].sum(axis=1): left to right over the columns; transfers/house_it of households absent from S11C -> 0
    trans = Dict{Any,Float64}(h => rowsum([[get(v, x, 0.0)] for x in 1.0:5.0]...)[1] for (h, v) in piv)
    house = Dict{Any,Float64}(h => rowsum([[get(v, x, 0.0)] for x in 6.0:13.0]...)[1] for (h, v) in piv)
    df = tjoin(a, "hhno", p, "hhno", ["hhsize", "adult_eq_hhsize"])
    df = tjoin(df, "hhno", k, "hhno", ["urbrur", "hhweight3"])
    df["transfers"] = reindex0(trans, df["hhno"])
    df["house_it"] = reindex0(house, df["hhno"])
    m = 12
    df["g_food"] = (f0(df["food_exp"]) .+ f0(df["own_produce"])) .* m
    df["g_hlthedu"] = f0(df["education_expenditure"]) .+ f0(df["health_expenses"]) .* m
    df["g_housing"] = (f0(df["dwelling_expenses"]) .+ f0(df["fuel_exp"]) .+ df["house_it"]) .* m
    df["g_durables"] = zeros(nrows(df))
    oth = rowsum(df, ["children_exp", "elderly_exp", "maleAdults_exp", "femaleAdults_exp", "otherItems_exp"])
    df["g_other"] = max.(oth .- df["transfers"] .- df["house_it"], 0.0) .* m
    df = rows(df, findall((df["hhsize"] .> 0) .& .!isnan.(Float64.(df["hhweight3"]))))
    df["area"] = where_(df["urbrur"] .== 1, "urban", "rural")
    df["wta_hh"] = df["hhweight3"]
    df["wta_pop"] = df["hhweight3"] .* df["hhsize"]
    tot = rowsum(df, GROUPS)
    df["pc"] = tot ./ df["hhsize"]
    lam = cpi("GHA", (2009, 2010)) / cpi("GHA", (2005, 2006))
    zline = 370.89 * lam
    df["poor"] = Float64.(tot ./ df["adult_eq_hhsize"] .< zline)
    df["welfare"] = df["pc"]
    meta = (survey="GSPS Wave 1 2009/10", year=2009, years=(2009, 2010),
            files="Consumption Aggregates_STATA8.zip (aggregated_expenditure.dta, percapita_expenditure.dta); " *
                  "key_hhld_info.dta (GHA_2009_GSPS_v01_M_STATA8.zip)",
            notes="OLD SURVEY (2009/10): LOW CONFIDENCE. Researcher-built (not GSS) aggregate; no spatial " *
                  "deflator, no durable use value or durable purchases (durables group = 0, elasticity undefined, " *
                  "reported as 1). food=food_exp+own_produce (monthly x12); hlthedu=education (yearly)+health " *
                  "(monthly x12); housing=dwelling_expenses (housing module; heavily right-skewed, mean 144 vs median " *
                  "26 GHS/month, not cleaned)+fuel+S11C rent/owner-occupied rent/water/sewerage/minor repairs; other=" *
                  "clothing by member group + remaining S11C items; S11C remittances/gifts/donations (items 1-5) " *
                  "and gifts_given excluded as transfers. Poverty: GSPS has no line; GLSS5 upper " *
                  "line GHS 370.89/AE/yr (2005/06) x CPI ($(f3(lam))) = $(fmt_thousands(zline)) on nominal per-AE consumption " *
                  "- APPROXIMATE (GLSS5 2005/06 28.5%, GLSS6 2012/13 24.2%). Currency GHS (new cedi).")
    return df, meta
end

# =============================================================================================== estimation
function wls(y, X, w)
    W = Float64.(sqrt.(w))                       # np.sqrt in the weights' own precision
    return (X .* W) \ (y .* W)
end

function gini(x::AbstractVector, w::AbstractVector)
    o = sortperm(x)
    x, w = x[o], w[o]
    cw = npcumsum(w) ./ npsum(w)
    xw = Float64.(x) .* Float64.(w)
    cx = npcumsum(xw) ./ npsum(xw)
    dw = cw .- vcat(zero(eltype(cw)), cw[1:end-1])
    sx = cx .+ vcat(0.0, cx[1:end-1])
    return 1 - npsum(Float64.(dw) .* sx)
end

"""
    estimate(df, iso, meta, exrate) -> (par::Vector{NamedTuple}, summ::Vector{NamedTuple}, nat)

WLS Working-Leser Engel curves per area, Engel-aggregation adjusted elasticities, Frisch, poverty, Gini.
"""
function estimate(df::Tab, iso, meta, exrate)
    df = rows(df, 1:nrows(df))
    for g in GROUPS
        df[g] = [isnan(v) ? v : max(v, zero(v)) for v in Float64.(df[g])]
    end
    df["tot"] = rowsum(df, GROUPS)
    hs = df["hhsize"]
    df = rows(df, findall((df["tot"] .> 0) .& (hs .> 0) .& (df["wta_hh"] .> 0)))
    par, summ = NamedTuple[], NamedTuple[]
    for area in ("rural", "urban")
        s = rows(df, findall(df["area"] .== area))
        w = s["wta_hh"]
        n = nrows(s)
        lx = log.(s["tot"] ./ s["hhsize"])
        ln = nplog(s["hhsize"])
        X = hcat(ones(n), lx, Float64.(ln))
        eta, shr = Dict{String,Float64}(), Dict{String,Float64}()
        for g in GROUPS
            y = s[g] ./ s["tot"]
            β = wls(y, X, w)
            wbar = npaverage(y, w)
            shr[g] = wbar
            eta[g] = wbar > 0 ? 1 + β[2] / wbar : 1.0
        end
        agg = 0.0
        for g in GROUPS
            agg += shr[g] * eta[g]
        end
        for g in GROUPS
            push!(par, (area=area, group=g[3:end], budget_share=npround(shr[g], 4),
                        elasticity_raw=npround(eta[g], 4), elasticity=npround(eta[g] / agg, 4),
                        survey=meta.survey, year=meta.year))
        end
        wp = s["wta_pop"]
        pcusd = npaverage(s["pc"], wp) / exrate
        frisch = -36 * pcusd^(-0.36)
        wel = Float64.(s["welfare"])
        ok = findall(.!isnan.(wel) .& (wel .> 0))
        push!(summ, (area=area, households=round(Int, npsum(w)), population=round(Int, npsum(wp)),
                     hhsize=npround(npaverage(s["hhsize"], w), 2),
                     poverty_p0=npround(npaverage(s["poor"], wp), 4),
                     gini=npround(gini(wel[ok], wp[ok]), 4),
                     pc_consumption_usd=npround(pcusd, 1), frisch=npround(frisch, 3), obs=n,
                     survey=meta.survey, year=meta.year))
    end
    wel = Float64.(df["welfare"])
    pos = findall(wel .> 0)
    nat = (p0=npaverage(df["poor"], df["wta_pop"]), gini=gini(wel[pos], df["wta_pop"][pos]))
    return par, summ, nat
end

function checks(par)
    flags = String[]
    for r in par
        if r.group == "food" && !(0.4 <= r.budget_share <= 0.7)
            push!(flags, "$(r.area) food share $(f3(r.budget_share)) outside 0.4-0.7")
        end
        if r.group == "food" && !(0 < r.elasticity < 1)
            push!(flags, "$(r.area) food elasticity $(f3(r.elasticity)) not in (0,1)")
        end
        if r.group == "durables" && r.budget_share > 0 && r.elasticity <= 1
            push!(flags, "$(r.area) durables elasticity $(f3(r.elasticity)) <= 1")
        end
        if r.group == "durables" && r.budget_share == 0
            push!(flags, "$(r.area) durables not observed (elasticity undefined, set 1)")
        end
        if r.budget_share > 0 && r.elasticity <= 0
            push!(flags, "$(r.area) $(r.group) elasticity $(f3(r.elasticity)) <= 0")
        end
    end
    return flags
end

const LOADERS = Dict{String,Function}(iso => (src -> load_ehcvm(src, iso)) for (iso, _) in EHCVM_POV)
merge!(LOADERS, Dict{String,Function}("MWI" => load_mwi, "TZA" => load_tza, "UGA" => load_uga, "NGA" => load_nga,
                                      "ETH" => load_eth, "GHA" => load_gha))
const LOADER_ORDER = vcat(first.(EHCVM_POV), ["MWI", "TZA", "UGA", "NGA", "ETH", "GHA"])

const FLAGGED = Dict("GHA" => "FLAGGED (low confidence; outputs in data/surveys/flagged/, not for use without review): GSPS " *
                              "2009/10 researcher-built aggregate gives urban food share 0.32 and housing 0.45 (dwelling_expenses " *
                              "outliers), no durables, p0 ~14% vs official 24-28%")
const STATUS_NOTE = Dict(
    "ETH" => "OK (caution: ESS aggregate is partial - rural food share 0.84; poverty p0 uses a CPI-inflated " *
             "HCES 2015/16 line and is NOT an official figure)",
    "TZA" => "OK (caution: poverty line is a CPI-deflated HBS 2017/18 line, not official for NPS4)",
    "NGA" => "OK (durables group is a proxy: 'household items' purchases)")

const NO_DATA = "no household consumption microdata on disk (not in D:/EDIP/Data/HouseholdSurveys; AICTEM raw/ is empty)"
const SKIPPED = let s = Pair{String,NTuple{4,String}}[
        "ZAF" => ("IHS (PSLSD) 1993", "1993", "ZAF_1993_IHS_v01_M_STATA.ZIP",
                  "skipped: only survey on disk is the 1993 PSLSD, 24 years before the 2017 base and pre-democracy; " *
                  "use StatsSA LCS 2014/15 or IES 2010/11 if obtained")]
    for (iso, n) in ["EGY" => 0, "MAR" => 0, "TUN" => 0, "DZA" => 0, "GIN" => 0, "GNQ" => 0, "GAB" => 0, "COM" => 0,
                     "MDG" => 0, "MUS" => 0, "BWA" => 0, "SWZ" => 0, "CMR" => 7, "CAF" => 4, "TCD" => 7, "COG" => 4,
                     "COD" => 1, "KEN" => 16, "RWA" => 1, "MOZ" => 6, "SDN" => 5, "ZMB" => 1, "ZWE" => 8, "NAM" => 2]
        push!(s, iso => ("", "", "", "skipped: " * NO_DATA * (n > 0 ?
              "; coverage catalogue lists $n survey(s) online, none downloaded" : "; none listed in coverage catalogue")))
    end
    s
end

# =============================================================================================== CSV output
function csvfield(x)
    s = x isa AbstractFloat ? pyrepr(x) : x isa Missing || x === nothing ? "" : string(x)
    if occursin(r"[,\"\r\n]", s)
        s = "\"" * replace(s, "\"" => "\"\"") * "\""
    end
    return s
end

function write_csv(path, header::Vector{String}, rowsv)
    open(path, "w") do io
        write(io, join(csvfield.(header), ","), "\r\n")
        for r in rowsv
            write(io, join(csvfield.(r), ","), "\r\n")
        end
    end
end

function write_nt(path, nts::Vector{NamedTuple})
    header = [String(k) for k in keys(nts[1])]
    write_csv(path, header, [collect(values(r)) for r in nts])
end

function print_nt(nts)
    ks = [k for k in keys(nts[1]) if !(k in (:survey, :year))]
    println(join(string.(ks), "  "))
    for r in nts
        println(join([csvfield(getproperty(r, k)) for k in ks], "  "))
    end
end

# =============================================================================================== main
"""
    main(src_root, isos...; out=SURVEYS_OUT)

Run the loaders for `isos` (all 13 when none given), write <out>/<iso>-les-parameters.csv, <iso>-survey-summary.csv
(flagged countries to <out>/flagged/) and update <out>/survey_index.csv.
"""
function main(src_root::AbstractString, isos::AbstractString...; out::AbstractString=SURVEYS_OUT)
    isos = isempty(isos) ? LOADER_ORDER : [uppercase(String(i)) for i in isos]
    mkpath(out)
    idx_path = joinpath(out, "survey_index.csv")
    cols = ["survey", "year", "files_used", "status", "notes"]
    idx_keys = String[]
    idx = Dict{String,Vector{String}}()
    if isfile(idx_path)
        t = CSV.File(idx_path; types=String, strict=true)
        for r in t
            k = coalesce(r.iso3, "")
            push!(idx_keys, k)
            idx[k] = [coalesce(getproperty(r, Symbol(c)), "") for c in cols]
        end
    end
    setidx!(k, v) = (haskey(idx, k) || push!(idx_keys, k); idx[k] = v)
    for iso in isos
        haskey(LOADERS, iso) || error("no loader for $iso")
        df, meta = LOADERS[iso](src_root)
        xr = exr(iso, meta.years)
        par, summ, nat = estimate(df, iso, meta, xr)
        od = haskey(FLAGGED, iso) ? joinpath(out, "flagged") : out
        mkpath(od)
        write_nt(joinpath(od, "$(lowercase(iso))-les-parameters.csv"), par)
        write_nt(joinpath(od, "$(lowercase(iso))-survey-summary.csv"), summ)
        flags = checks(par)
        println("\n===== $iso $(meta.survey)  exr=$(f3(xr))  national p0=$(f4(nat.p0)) gini=$(f4(nat.gini))")
        print_nt(par)
        print_nt(summ)
        println("FLAGS: ", flags)
        flagtxt = isempty(flags) ? "none" : join(flags, "; ")
        yrs = join(string.(meta.years), "/")
        note = meta.notes * " Exchange rate " * g4(xr) * " LCU/US\$ (WDI PA.NUS.FCRF, mean of " * yrs *
               "). National p0 " * f3(nat.p0) * ", Gini " * f3(nat.gini) * " (this " *
               "estimate; Gini of real per-capita welfare, population weighted). Sanity flags: " * flagtxt * "."
        status = get(FLAGGED, iso, get(STATUS_NOTE, iso, "OK"))
        setidx!(iso, [meta.survey, string(meta.year), meta.files, status, note])
    end
    for (iso, (sv, yr, fl, why)) in SKIPPED
        setidx!(iso, [sv, yr, fl, why, ""])
    end
    write_csv(idx_path, vcat(["iso3"], cols), [vcat([k], idx[k]) for k in idx_keys])
    return nothing
end

# =============================================================================================== safe zip extraction
"members of an (untrusted) zip that are safe to extract: no absolute paths, no '..' components, no ':'"
function safe_members(z::ZipFile.Reader)
    out = ZipFile.ReadableFile[]
    for m in z.files
        n = replace(m.name, "\\" => "/")
        if startswith(n, "/") || ".." in split(n, "/") || occursin(':', n)
            println("REFUSED ", n)
            continue
        end
        push!(out, m)
    end
    return out
end

function zip_list(zp::AbstractString)
    z = ZipFile.Reader(zp)
    try
        for m in z.files
            println(lpad(string(m.uncompressedsize), 12), " ", m.name)
        end
    finally
        close(z)
    end
end

function zip_extract(zp::AbstractString, dest::AbstractString, patterns::AbstractString...)
    pats = lowercase.(collect(patterns))
    z = ZipFile.Reader(zp)
    try
        mkpath(dest)
        for m in safe_members(z)
            endswith(replace(m.name, "\\" => "/"), "/") && continue          # directory entry
            !isempty(pats) && !any(p -> occursin(p, lowercase(m.name)), pats) && continue
            outp = joinpath(dest, split(replace(m.name, "\\" => "/"), "/")...)
            mkpath(dirname(outp))
            open(outp, "w") do dst
                while !eof(m)
                    write(dst, read(m, 1 << 20))
                end
            end
            println("x ", m.name)
        end
    finally
        close(z)
    end
end

function cli(args::Vector{String})
    if isempty(args)
        println(stderr, "usage: surveys.jl <extracted-survey-root> [ISO3 ...] [--out DIR] | list <zip> | " *
                        "extract <zip> <destdir> [pattern ...]")
        exit(2)
    end
    if args[1] == "list"
        zip_list(args[2])
    elseif args[1] == "extract"
        zip_extract(args[2], args[3], args[4:end]...)
    else
        out = SURVEYS_OUT
        rest = String[]
        i = 1
        while i <= length(args)
            if args[i] == "--out"
                out = args[i+1]
                i += 2
            else
                push!(rest, args[i])
                i += 1
            end
        end
        main(rest[1], rest[2:end]...; out=out)
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    cli(ARGS)
end
