# Distributive analysis (DASP) in Julia: port of sdgsim/dasp.py, itself a port of the R package daspr (version 0.1.0) and so of
# the Stata package DASP of Abdelkrim Araar and Jean-Yves Duclos (PEP, World Bank, UNDP, Universite Laval).  Licence GPL-3.
#
# All estimators give design-based standard errors (Taylor linearisation).
# Results: Table (rows, columns), Curve (grid x, series, confidence band; extra: results of a test), Surface.
#
# Sums, cumulated sums, grids and interpolation follow numpy to the last bit (pairwise summation, sequential cumsum): the quantile
# groups and the allocation of transfers depend on ties that another rounding would break in another way.
module Dasp

using Printf

Base.Experimental.@optlevel 1               # less time for compilation; the loops that matter are in Kernels

const NA = NaN
const Vec = Vector{Float64}

# ============================================================================================ kernels
module Kernels
Base.Experimental.@optlevel 3
export ksum, wsum, csum, pw, nexp, fin, kern, S2PI, gap, ksdens, cross!, _ksums, _gain
const Vec = Vector{Float64}

"sum of f(1) ... f(n) with the pairwise scheme of numpy (no allocation)"
@inline ksum(f::F, n::Int) where {F} = _ksum(f, 0, n)
@inline ksum(v::AbstractVector) = ksum(i -> @inbounds(v[i]), length(v))
@inline _add8(r, f::F, j) where {F} = ntuple(k -> r[k] + f(j + k), Val(8))
function _ksum(f::F, o::Int, n::Int) where {F}
    if n < 8
        s = 0.0
        for i in 1:n
            s += f(o + i)
        end
        return s
    elseif n <= 128
        r, m = ntuple(k -> Float64(f(o + k)), Val(8)), n - n % 8
        for i in 8:8:m-1
            r = _add8(r, f, o + i)
        end
        s = ((r[1] + r[2]) + (r[3] + r[4])) + ((r[5] + r[6]) + (r[7] + r[8]))
        for i in m+1:n
            s += f(o + i)
        end
        return s
    end
    h = n ÷ 2
    h -= h % 8
    _ksum(f, o, h) + _ksum(f, o + h, n - h)
end

"sum of the products of two or three vectors"
@inline wsum(a, b) = ksum(i -> @inbounds(a[i] * b[i]), length(a))
@inline wsum(a, b, c) = ksum(i -> @inbounds(a[i] * b[i] * c[i]), length(a))

function csum(v::AbstractVector)
    out, s = Vec(undef, length(v)), 0.0
    @inbounds for i in eachindex(v)
        out[i] = s += v[i]
    end
    out
end

@inline pw(x::Float64, a::Real) = a == 1 ? x : a == 2 ? x * x : a == 0 ? 1.0 : x^a

"exp(x) for x <= 0 without branches, so that loops over it are vectorised"
@inline function nexp(x::Float64)
    k = x * 1.4426950408889634 + 6.755399441055744e15
    b = reinterpret(Int64, k)
    k -= 6.755399441055744e15
    r = muladd(k, -1.90821492927058770002e-10, muladd(k, -6.93147180369123816490e-01, x))
    p = @evalpoly(r, 1.0, 1.0, 0.5, 1 / 6, 1 / 24, 1 / 120, 1 / 720, 1 / 5040, 1 / 40320, 1 / 362880, 1 / 3628800, 1 / 39916800, 1 / 479001600)
    ifelse(x < -700.0, 0.0, p * reinterpret(Float64, (b << 52) + 4607182418800017408))      # bits of 1.0
end

@inline fin(x) = ifelse(isfinite(x), x, 0.0)

const S2PI = sqrt(2pi)
@inline kern(y, h, x) = nexp(-0.5 * abs2((x - y) / h)) / (h * S2PI)

"Poverty gap term ((z - y)/z)^a (a = 0: 1 if poor)"
@inline gap(y::Float64, z, a, nor=true) = z > y ? (a == 0 ? 1.0 : pw(nor ? (z - y) / z : z - y, a)) : 0.0

"sums of the Gaussian kernel over the sorted y (each pair once; the kernel is < 3e-18 beyond 9 h)"
function _ksums(y::Vec, fw::Vec, h::Float64)
    n, fk, hi = length(y), copy(fw), 1
    @inbounds for i in 1:n
        yi, wi, s = y[i], fw[i], 0.0
        hi = max(hi, i)
        while hi < n && y[hi+1] <= yi + 9h
            hi += 1
        end
        @simd ivdep for j in i+1:hi
            K = nexp(-0.5 * abs2((yi - y[j]) / h))
            s += fw[j] * K
            fk[j] += wi * K
        end
        fk[i] += s
    end
    fk
end

function _gain(yp::Vec, wp::Vec, t, al, pl)          # weighted fall of the gap term after a transfer t
    n = length(yp)
    al == 0 && return ksum(i -> @inbounds(wp[i] * (yp[i] + t > pl)), n)
    al == 1 && return ksum(i -> @inbounds(wp[i] * (min(t, pl - yp[i]) / pl)), n)
    ksum(i -> @inbounds(wp[i] * (pw((pl - yp[i]) / pl, al) - pw((pl - min(yp[i] + t, pl)) / pl, al))), n)
end

"sum of the Gaussian density at x over the y, with weights fw"
function ksdens(y::Vec, fw::Vec, x::Float64, h::Float64)
    s = 0.0
    @inbounds @simd for i in eachindex(y, fw)
        s += fw[i] * kern(y[i], h, x)
    end
    s
end

"V += n/(n - 1) times the cross products of the columns of T in deviation from their means (T is overwritten)"
function cross!(V::Matrix{Float64}, T::Matrix{Float64})
    n, K = size(T)
    @inbounds for a in 1:K
        m = 0.0
        @simd for i in 1:n
            m += T[i, a]
        end
        m /= n
        @simd for i in 1:n
            T[i, a] -= m
        end
    end
    @inbounds for a in 1:K, b in a:K
        t = 0.0
        @simd for i in 1:n
            t += T[i, a] * T[i, b]
        end
        V[a, b] += n / (n - 1) * t
        V[b, a] = V[a, b]
    end
end
end
using .Kernels

# ============================================================================================ containers
struct Table
    rows::Vector{String}
    cols::Vector{Pair{String,Vec}}
    index::String
    extra::Dict{Symbol,Any}
end
Table(rows, cols, index="") = Table(String[string(r) for r in rows], Pair{String,Vec}[string(k) => Vec(v) for (k, v) in cols], index, Dict{Symbol,Any}())

function Base.getindex(t::Table, col::AbstractString)
    j = findfirst(c -> c.first == col, t.cols)
    j === nothing ? throw(KeyError(col)) : t.cols[j].second
end

struct Curve
    x::Vec
    series::Vector{Pair{String,Vec}}
    xlab::String
    ylab::String
    title::String
    ref45::Bool
    lb::Union{Nothing,Vec}
    ub::Union{Nothing,Vec}
    extra::Dict{Symbol,Any}
    Curve(x, series, xlab, ylab, title, ref45=false, lb=nothing, ub=nothing, extra=Dict{Symbol,Any}()) =
        new(x, Pair{String,Vec}[k => v for (k, v) in series], xlab, ylab, title, ref45, lb, ub, extra)
end

struct Surface
    z1::Vec
    z2::Vec
    dif::Matrix{Float64}
    se::Matrix{Float64}
    conclusion::String
end

# ============================================================================================ elementwise expressions
# Every distinct broadcast expression costs about 0.5 s of compilation, a plain loop 0.05 s, and this file has some 200 of them.
# @loops rewrites the dotted expressions of a function as loops: scalars and vectors of numbers; the result is a vector of Float64,
# of Bool if the outermost operation is a comparison.  Left as they are: assignments to anything but a name.
@inline _el(x::AbstractVector, i) = @inbounds x[i]
@inline _el(x::Real, i) = x
_len(x::AbstractVector, r...) = length(x)
_len(x::Real, r...) = _len(r...)

const BOOLOPS = (:(==), :(!=), :<, :(<=), :>, :(>=), :&, :|, :isfinite)
_isdot(e) = e isa Expr && (e.head == :call && e.args[1] isa Symbol && _undot(e.args[1]) !== nothing ||
                           e.head == :. && length(e.args) == 2 && Meta.isexpr(e.args[2], :tuple))
_undot(s::Symbol) = (t = string(s); length(t) > 1 && t[1] == '.' && t[2] != '.' ? Symbol(t[2:end]) : nothing)
_parts(e) = e.head == :call ? (_undot(e.args[1]), e.args[2:end]) : (e.args[1], e.args[2].args)

function _body(e, i, leaves)                # expression for element i; the parts without dots are evaluated once, before the loop
    if _isdot(e)
        f, a = _parts(e)
        return Expr(:call, f, (_body(x, i, leaves) for x in a)...)
    end
    e isa Number && return e
    v = gensym(:v)
    push!(leaves, v => _loops(e))
    :(_el($v, $i))
end
function _loop(e, target=nothing, op=nothing)
    leaves, i, out = Pair{Symbol,Any}[], gensym(:i), gensym(:out)
    body = _body(e, i, leaves)
    n = target === nothing ? Expr(:call, :_len, first.(leaves)...) : :(length($out))
    T = _isdot(e) && _parts(e)[1] in BOOLOPS ? Bool : Float64
    rhs = op === nothing ? body : Expr(:call, op, :($out[$i]), body)
    Expr(:let, Expr(:block, (:($v = $x) for (v, x) in leaves)..., :($out = $(target === nothing ? :(Vector{$T}(undef, $n)) : target))),
         :(@inbounds(@simd(for $i in 1:length($out)
             $out[$i] = $rhs
         end)); $out))
end
function _loops(e)
    e isa Expr || return e
    _isdot(e) && return _loop(e)
    h = string(e.head)
    if h[1] == '.' && h[end] == '=' && e.args[1] isa Symbol
        return _loop(e.args[2], e.args[1], h == ".=" ? nothing : Symbol(h[2:end-1]))
    end
    Expr(e.head, map(_loops, e.args)...)
end
macro loops(f)
    esc(_loops(f))
end

# ============================================================================================ numerics
function linspace(lo, hi, n::Int)          # n + 1 points
    a, b = Float64(lo), Float64(hi)
    st = (b - a) / n
    x = [st == 0 ? i / n * (b - a) + a : i * st + a for i in 0:n]
    x[end] = b
    x
end

"linear interpolation; constant outside the range"
function interp(p::Vec, xp::Vec, fp::Vec)
    n = length(xp)
    map(p) do x
        isnan(x) && return x
        x > xp[n] && return fp[n]
        j = searchsortedlast(xp, x)
        j == 0 && return fp[1]
        (j == n || xp[j] == x) && return fp[j]
        (fp[j+1] - fp[j]) / (xp[j+1] - xp[j]) * (x - xp[j]) + fp[j]
    end
end

@loops order(v::AbstractVector) = sortperm(v .+ 0.0)          # stable; + 0.0: -0.0 and 0.0 are ties
function lgam(x::Float64)                   # Stirling series
    s = 0.0
    while x < 20
        s -= log(x)
        x += 1
    end
    u = 1 / (x * x)
    s + (x - 0.5) * log(x) - x + 0.9189385332046727 + @evalpoly(u, 1 / 12, -1 / 360, 1 / 1260, -1 / 1680, 1 / 1188, -691 / 360360) / x
end

_tiny(v) = abs(v) > 1e-300 ? v : 1e-300
function _betacf(a, b, x)
    c, d = 1.0, 1 / _tiny(1 - (a + b) * x / (a + 1))
    h = d
    for m in 1:499
        aa = m * (b - m) * x / ((a + 2m - 1) * (a + 2m))
        d = 1 / _tiny(1 + aa * d)
        c = _tiny(1 + aa / c)
        h *= d * c
        aa = -(a + m) * (a + b + m) * x / ((a + 2m) * (a + 2m + 1))
        d = 1 / _tiny(1 + aa * d)
        c = _tiny(1 + aa / c)
        h *= d * c
        abs(d * c - 1) < 1e-15 && break
    end
    h
end

function _pt_upper(t, df)                   # P(T > t), t >= 0
    x = df / (df + t * t)
    a, b = df / 2, 0.5
    x >= 1 && return 0.5
    ln = lgam(a + b) - lgam(a) - lgam(b) + a * log(x) + b * log1p(-x)
    0.5 * (x < (a + 1) / (a + b + 2) ? exp(ln) * _betacf(a, b, x) / a : 1 - exp(ln) * _betacf(b, a, 1 - x) / b)
end

function _qt(p, df)
    lo, hi, q = 0.0, 1.0, 1 - p
    while _pt_upper(hi, df) > q
        hi *= 2
    end
    for _ in 1:200
        m = 0.5 * (lo + hi)
        _pt_upper(m, df) > q ? (lo = m) : (hi = m)
        hi - lo < 1e-14 * hi && break
    end
    0.5 * (lo + hi)
end

const QT, QTLOCK = Dict{Tuple{Float64,Int},Float64}(), ReentrantLock()

"quantile of Student's t (p > 0.5)"
qt(p::Float64, df::Int) = lock(() -> get!(() -> _qt(p, df), QT, (p, df)), QTLOCK)
tq(level, df) = qt(1 - (100 - level) / 200, df)

"quantile of the normal distribution (Wichura 1988, AS 241)"
function qnorm(p::Float64)
    q = p - 0.5
    if abs(q) <= 0.425
        r = 0.180625 - q * q
        return q * @evalpoly(r, 3.3871328727963666080e0, 1.3314166789178437745e2, 1.9715909503065514427e3, 1.3731693765509461125e4,
                             4.5921953931549871457e4, 6.7265770927008700853e4, 3.3430575583588128105e4, 2.5090809287301226727e3) /
               @evalpoly(r, 1.0, 4.2313330701600911252e1, 6.8718700749205790830e2, 5.3941960214247511077e3, 2.1213794301586595867e4,
                         3.9307895800092710610e4, 2.8729085735721942674e4, 5.2264952788528545610e3)
    end
    r = sqrt(-log(q <= 0 ? p : 1 - p))
    x = if r <= 5
        r -= 1.6
        @evalpoly(r, 1.42343711074968357734e0, 4.63033784615654529590e0, 5.76949722146069140550e0, 3.64784832476320460504e0,
                  1.27045825245236838258e0, 2.41780725177450611770e-1, 2.27238449892691845833e-2, 7.74545014278341407640e-4) /
        @evalpoly(r, 1.0, 2.05319162663775882187e0, 1.67638483018380384940e0, 6.89767334985100004550e-1, 1.48103976427480074590e-1,
                  1.51986665636164571966e-2, 5.47593808499534494600e-4, 1.05075007164441684324e-9)
    else
        r -= 5
        @evalpoly(r, 6.65790464350110377720e0, 5.46378491116411436990e0, 1.78482653991729133580e0, 2.96560571828504891230e-1,
                  2.65321895265761230930e-2, 1.24266094738807843860e-3, 2.71155556874348757815e-5, 2.01033439929228813265e-7) /
        @evalpoly(r, 1.0, 5.99832206555887937690e-1, 1.36929880922735805310e-1, 1.48753612908506148525e-2, 7.86869131145613259100e-4,
                  1.84631831751005468180e-5, 1.42151175831644588870e-7, 2.04426310338993978564e-15)
    end
    q < 0 ? -x : x
end

# ============================================================================================ groups and survey design
"labels (sorted) and code of the group of each record"
struct Grp
    labs::Vector{String}
    code::Vector{Int}
end
_codes(v) = (u = sort!(unique(v)); ix = Dict(x => i for (i, x) in enumerate(u)); (u, [ix[x] for x in v]))
Grp(v::AbstractVector) = Grp(_codes(String[string(x) for x in v])...)
Grp(g::Grp) = g
function Base.getindex(g::Grp, keep::AbstractVector)
    u, c = _codes(g.code[keep])
    Grp(g.labs[u], c)
end
Base.eachindex(g::Grp) = eachindex(g.labs)
@loops member(g::Grp, k::Int) = g.code .== k
mask(g::Grp, k::Int) = Vec(member(g, k))             # 1 / 0

"Sampling weights, strata and primary sampling units (nothing: every record is its own unit in one stratum)"
mutable struct Design
    const weight::Vec
    const strata::Union{Nothing,Vector{Int}}
    const psu::Union{Nothing,Vector{Int}}
    units::Union{Nothing,Tuple{Vector{Int},Vector{Int}}}          # unit of each record, stratum of each unit
end
Design(w, strata=nothing, psu=nothing) =
    Design(Vec(w), strata === nothing ? nothing : _codes(strata)[2], psu === nothing ? nothing : _codes(psu)[2], nothing)
_at(v, i) = v === nothing ? nothing : v[i]
sub(d::Design, i) = Design(d.weight[i], _at(d.strata, i), _at(d.psu, i), nothing)
simple(d::Design) = d.strata === nothing && d.psu === nothing

@loops function units(d::Design)::Tuple{Vector{Int},Vector{Int}}
    d.units === nothing || return d.units
    n = length(d.weight)
    st, ps = something(d.strata, ones(Int, n)), something(d.psu, 1:n)
    u, inv = _codes(st .* (maximum(ps; init=0) + 1) .+ ps)
    s = zeros(Int, length(u))
    s[inv] = st
    d.units = (inv, s)
end

function dof(d::Design)
    simple(d) && return max(length(d.weight) - 1, 1)
    s = units(d)[2]
    max(length(s) - length(unique(s)), 1)
end

"design variance of the sum of the (weighted) contributions c (c is overwritten)"
@loops function vari(d::Design, c::Vec)
    c .= fin.(c)
    simple(d) || return _covc(d, reshape(c, :, 1))[1]
    n = length(c)
    n < 2 && return 0.0
    m = ksum(c) / n
    s = 0.0
    @simd for x in c
        s += abs2(x - m)
    end
    n / (n - 1) * s
end

"covariance matrix of the totals of the columns of the contributions C (overwritten)"
@loops function _covc(d::Design, C0::Matrix{Float64})
    K = size(C0, 2)
    C, V, H, s = C0, zeros(K, K), 1, Int[]
    if !simple(d)
        inv, s = units(d)
        H, C = maximum(s; init=0), zeros(length(s), K)
        @inbounds for k in 1:K, i in eachindex(inv)
            C[inv[i], k] += C0[i, k]
        end
    end
    for h in 1:H
        T = H == 1 ? C : C[s .== h, :]
        size(T, 1) > 1 && cross!(V, T)
    end
    V
end

"Design variance of the weighted total of u, or covariance matrix of the totals of the columns of a matrix"
@loops cov(d::Design, u::Vec) = vari(d, u .* d.weight)
function cov(d::Design, Z::Matrix{Float64})
    w, C = d.weight, similar(Z)
    @inbounds for k in axes(Z, 2), i in axes(Z, 1)
        C[i, k] = fin(Z[i, k] * w[i])
    end
    _covc(d, C)
end

_arr(v, n) = v === nothing ? ones(n) : v isa Real ? fill(Float64(v), n) : Vec(v)

"values, household size, design and group of the records k without missing values"
struct Prep
    y::Vec
    hs::Vec
    d::Design
    g::Union{Nothing,Grp}
    k::Vector{Bool}
end
prep(x; weight=nothing, hsize=nothing, design=nothing, group=nothing, positive=false) =
    _prep(Vec(x), _arr(hsize, length(x)), design === nothing ? Design(_arr(weight, length(x))) : design, group === nothing ? nothing : Grp(group), positive)
@loops "a prepared sample can take the place of the values x (and of weight, hsize, design) in every estimator of one variable"
prep(p::Prep; group=nothing, positive=false) =
    group === nothing && !positive ? p : _prep(p.y, p.hs, p.d, group === nothing ? p.g : Grp(group), positive)
function _prep(y::Vec, hs::Vec, d::Design, g::Union{Nothing,Grp}, positive::Bool)
    k = isfinite.(y) .& isfinite.(d.weight) .& isfinite.(hs)
    positive && (k .&= y .> 0)
    all(k) ? Prep(y, hs, d, g, k) : Prep(y[k], hs[k], sub(d, k), _at(g, k), k)
end

"Ratio of two weighted totals and its linearised standard error"
@loops function ratio_se(d::Design, a::Vec, b::Vec)::Tuple{Float64,Float64}
    w = d.weight
    Ta, Tb = wsum(w, a), wsum(w, b)
    Tb == 0 && return NA, NA
    R = Ta / Tb
    R, sqrt(max(vari(d, (a .- R .* b) ./ Tb .* w), 0.0))
end

function means(d::Design, Z::Matrix{Float64})
    w = d.weight
    W = ksum(w)
    m = [ksum(i -> @inbounds(w[i] * Z[i, k]), length(w)) / W for k in axes(Z, 2)]
    C = similar(Z)
    @inbounds for k in axes(Z, 2), i in axes(Z, 1)
        C[i, k] = fin((Z[i, k] - m[k]) / W * w[i])
    end
    m, _covc(d, C)
end

dvar(g, V) = sum(g[i] * V[i, j] * g[j] for i in eachindex(g), j in eachindex(g))
_sq(v) = v >= 0 ? sqrt(v) : v > -1e-18 ? 0.0 : NA

"Delta method with a numeric gradient"
function fun_se(d::Design, Z::Matrix{Float64}, @nospecialize(g))::Tuple{Float64,Float64}
    m, V = means(d, Z)
    gr = similar(m)
    for k in eachindex(m)
        e = max(abs(m[k]) * 1e-6, 1e-8)
        a, b = copy(m), copy(m)
        a[k] += e
        b[k] -= e
        gr[k] = (g(a)::Float64 - g(b)::Float64) / 2e
    end
    g(m)::Float64, _sq(dvar(gr, V))
end

"Weighted quantiles: first y at which the cumulated population share reaches p"
@loops function wq(y::Vec, w::Vec, p::AbstractVector)
    o = order(y)
    cw = csum(view(w, o)) ./ ksum(w)
    [y[o[min(searchsortedfirst(cw, q), length(y))]] for q in p]
end
wq(y::Vec, w::Vec, p::Real) = wq(y, w, [p])[1]

"Silverman rule on min(IQR/1.34, sd)"
function bandwidth(y::Vec, fw::Vec)
    n, W = length(y), ksum(fw)
    m = wsum(fw, y) / W
    sd = sqrt(ksum(i -> @inbounds((fw[i] * n / W) * abs2(y[i] - m)), n) / (n - 1))
    q = wq(y, fw, [0.25, 0.75])
    0.9 * min((q[2] - q[1]) / 1.34, sd) * n^(-0.2)
end

dens(y::Vec, fw::Vec, x, h=bandwidth(y, fw)) = ksdens(y, fw, Float64(x), h) / ksum(fw)

@loops gapn(y::Vec, z, a, nor=true) = gap.(y, z, a, nor)
fgt0(y::Vec, fw::Vec, z, a, nor=true) = ksum(i -> @inbounds(fw[i] * gap(y[i], z, a, nor)), length(y)) / ksum(fw)

gfmt(x) = @sprintf("%g", x)
_tab(rows, names, R, index) = Table(rows, [c => [Float64(r[j]) for r in R] for (j, c) in enumerate(names)], index)

@loops function _est_table(labs, R, d, level, index, extra=())
    t, e, s = tq(level, dof(d)), Float64[r[1] for r in R], Float64[r[2] for r in R]
    Table(labs, ["Estimate" => e, "STE" => s, "LB" => e .- t .* s, "UB" => e .+ t .* s, extra...], index)
end

"Table of an index for the groups and the population; core(hsize) -> (estimate, se, ...)"
@loops function _grouped(@nospecialize(core), p::Prep, index, level=95, extra=())
    g, R = p.g, Any[]
    if g !== nothing
        for k in eachindex(g)
            push!(R, core(p.hs .* mask(g, k)))
        end
    end
    push!(R, core(p.hs))
    _est_table(g === nothing ? [index] : [g.labs; "Population"], R, p.d, level, index, [c => [r[2+j] for r in R] for (j, c) in enumerate(extra)])
end

# ============================================================================================ inequality
"upper partial sums (from i to n)"
function _upper(v)
    s = csum(v)
    t = s[end]
    @inbounds for i in length(s):-1:2
        s[i] = t - s[i-1]
    end
    s[1] = t
    s
end

"Gini contributions of the sorted values v, and their weighted mean value mu"
@loops function _alienation(v::Vec, fw::Vec)
    W, sw, sy = ksum(fw), csum(fw), csum(v .* fw)
    mu, out = sy[end] / W, similar(v)
    @inbounds for i in eachindex(v)
        l1 = i == 1 ? 0.0 : sy[i-1]
        out[i] = mu + v[i] * ((2 * sw[i] - fw[i]) / W - 1) - (2 * l1 + fw[i] * v[i]) / W
    end
    out, mu
end

"v, hs, fw sorted by the ranking variable: (vec_a, xi, mu)"
@loops function _gini_parts(v::Vec, hs::Vec, fw::Vec)
    W = ksum(fw)
    ca, mu = _alienation(v, fw)
    xi, a, b = wsum(fw, ca) / W, _upper(fw .* v), _upper(fw)
    @inbounds for i in eachindex(ca)
        ca[i] = hs[i] == 0 ? 0.0 : hs[i] * (ca[i] + (v[i] - mu) + (a[i] - b[i] * v[i]) * (2 / W) - xi)
    end
    ca, xi, mu
end

@loops function gini_vec(y::Vec, hs::Vec, d::Design, rank=nothing, typ=:rel)
    o = order(rank === nothing ? y : rank)
    y2, h2, d2 = y[o], hs[o], sub(d, o)
    a, xi, mu = _gini_parts(y2, h2, h2 .* d2.weight)
    b = typ == :abs ? 2 .* h2 : 2 .* h2 .* y2
    est = typ == :abs ? xi / 2 : mu != 0 ? xi / (2mu) : NA
    (; est, se=ratio_se(d2, a, b)[2], a, b, o, d=d2)
end
_es(r) = (r.est, r.se)

function igini(x; group=nothing, rank=nothing, typ=:rel, level=95, kw...)
    p = prep(x; group, kw...)
    rk = rank === nothing ? nothing : Vec(rank)[p.k]
    _grouped(h -> _es(gini_vec(p.y, h, p.d, rk, typ)), p, (typ == :abs ? "Absolute " : "") * (rank === nothing ? "Gini" : "Concentration"), level)
end

@loops function _atkinson(y, hs, d, e)
    if e != 1
        (a, b, c), V = means(d, [hs .* y .^ (1 - e) hs hs .* y])
        p, q = 1 / (1 - e), 1 + 1 / (e - 1)
        return 1 - a^p * b^q / c, _sq(dvar([-p * a^(p - 1) * b^q / c, -q * a^p * b^(1 / (e - 1)) / c, a^p * b^q / c^2], V))
    end
    (a, b, c), V = means(d, [hs .* log.(y) hs hs .* y])
    x = exp(a / b)
    1 - x * (b / c), _sq(dvar([-x * (1 / b) * (b / c), x * (a / b^2) * (b / c) - x * (1 / c), x * (b / c^2)], V))
end

function iatkinson(x; epsilon=0.5, level=95, kw...)
    p = prep(x; positive=true, kw...)
    _grouped(h -> _atkinson(p.y, h, p.d, epsilon), p, "Atkinson", level)
end

@loops _fent(y, t) = t == 0 ? log.(y) : t == 1 ? y .* log.(y) : pw.(y, t)

@loops function _entropy(y, hs, d, t)
    (a, b, c), V = means(d, [hs .* _fent(y, t) hs hs .* y])
    t == 0 && return log(c / b) - a / b, _sq(dvar([-1 / b, (a - b) / b^2, 1 / c], V))
    t == 1 && return a / c - log(c / b), _sq(dvar([1 / c, 1 / b, -(a + c) / c^2], V))
    k = 1 / (t * (t - 1))
    k * ((a / b) / (c / b)^t - 1), _sq(dvar([k * b^(t - 1) / c^t, (1 / t) * a * b^(t - 2) / c^t, (1 / (1 - t)) * (a * b^(t - 1)) / c^(t + 1)], V))
end

function ientropy(x; theta=1, level=95, kw...)
    p = prep(x; positive=true, kw...)
    _grouped(h -> _entropy(p.y, h, p.d, theta), p, "Generalized entropy", level)
end

@loops function icvar(x; level=95, kw...)
    p = prep(x; kw...)
    _grouped(p, "Coefficient of variation", level) do h
        (a, b, c), V = means(p.d, [h .* p.y .^ 2 h h .* p.y])
        i = a * b / c^2 - 1
        sqrt(i), 0.5 * i^-0.5 * _sq(dvar([b / c^2, a / c^2, -2 * a * b / c^3], V))
    end
end

# ============================================================================================ poverty
@loops function _fgt(y, hs, d, pline, a, nor, opl, prop, perc, ede)
    fw = hs .* d.weight
    if opl == :none
        est, se = fgt0(y, fw, pline, a, nor), ratio_se(d, hs .* gapn(y, pline, a, nor), hs)[2]
    else
        pc = opl == :median ? 0.5 : perc
        q = opl == :mean ? wsum(fw, y) / ksum(fw) : wq(y, fw, pc)
        z = prop * q
        pp = a == 0 ? dens(y, fw, z) : a * fgt0(y, fw, z, a - 1, false)
        num = hs .* gapn(y, z, a, false)
        if opl == :mean
            sn, hy = pp .* hs .* (prop .* y .- z), prop .* hs .* y
        else
            i, fq = (q .> y) .- pc, dens(y, fw, q)
            sn, hy = -pp .* hs .* prop .* i ./ fq, -hs .* prop .* i ./ fq .+ hs .* z
        end
        r = nor && a != 0
        est, se = fgt0(y, fw, z, a, nor), fun_se(d, [num sn hy hs], m -> (m[1] / m[4] + m[2] / m[4]) / (r ? (m[3] / m[4])^a : 1.0))[2]
    end
    ede && a != 0 ? (est^(1 / a), est > 0 ? (1 / a) * est^(1 / a - 1) * se : NA) : (est, se)
end

function ifgt(x, pline=nothing, alpha=0; typ=:nor, opl=:none, prop=0.5, perc=0.4, index=:fgt, level=95, kw...)
    p = prep(x; kw...)
    _grouped(h -> _fgt(p.y, h, p.d, pline, alpha, typ == :nor, opl, prop, perc, index == :ede), p,
             "$(index == :ede ? "FGT-EDE" : "FGT")(alpha=$(gfmt(alpha)))", level)
end

@loops function iwatts(x, pline; level=95, kw...)
    p = prep(x; positive=true, kw...)
    v = [pline > y ? log(pline) - log(y) : 0.0 for y in p.y]
    _grouped(h -> ratio_se(p.d, h .* v, h), p, "Watts", level)
end

@loops function isst(x, pline; level=95, kw...)
    p = prep(x; kw...)
    o = order(p.y)
    d2 = sub(p.d, o)
    cg = [pline > y ? 1 - y / pline : 0.0 for y in p.y[o]]
    _grouped(p, "Sen-Shorrocks-Thon", level) do h
        h2 = h[o]
        a = _gini_parts(cg, h2, h2 .* d2.weight)[1]
        r, se = ratio_se(d2, a .- 2 .* h2 .* cg, 2 .* h2)          # (0 - mean) instead of (gap - mean), minus the gap
        -r, se
    end
end

# ============================================================================================ curves
@loops function lorenz_ord(x::Vec, fw::Vec, rank, typ, p::Vec)
    o = order(rank === nothing ? x : rank)
    y, w = x[o], fw[o]
    W = ksum(w)
    typ == :abs && (y .-= wsum(w, y) / W)
    cw, cy = csum(w) ./ W, csum(w .* y)
    interp(p, [0.0; cw], [0.0; cy ./ (typ == :rel ? cy[end] : W)])
end

"series of f(values, weights, kept records) for all records or by group"
@loops function _curve(f, x, weight, hsize, group)
    y = Vec(x)
    fw = _arr(weight, length(y)) .* _arr(hsize, length(y))
    k = isfinite.(y) .& isfinite.(fw)
    group === nothing && return ["curve" => f(y[k], fw[k], k)]
    g = Grp(group)
    M = [g.labs[s] => k .& member(g, s) for s in eachindex(g)]
    [l => f(y[i], fw[i], i) for (l, i) in M if any(i)]
end

function clorenz(x; weight=nothing, hsize=nothing, group=nothing, rank=nothing, typ=:rel, lo=0.0, hi=1.0, n=100)
    p = linspace(lo, hi, n)
    s = _curve((y, w, k) -> lorenz_ord(y, w, rank === nothing ? nothing : Vec(rank)[k], typ, p), x, weight, hsize, group)
    yl = (rel="L(p)", gen="GL(p)", abs="AL(p)")[typ]
    rank === nothing || return Curve(p, s, "Percentiles (p)", replace(yl, "L" => "C"), "Concentration curve", typ == :rel)
    Curve(p, s, "Percentiles (p)", yl, (rel="Lorenz curve", gen="Generalized Lorenz curve", abs="Absolute Lorenz curve")[typ], typ == :rel)
end

_grid(x, lo, hi, n) = linspace(lo === nothing ? minimum(filter(!isnan, x)) : lo, hi === nothing ? maximum(filter(!isnan, x)) : hi, n)

function cfgt(x, alpha=0; weight=nothing, hsize=nothing, group=nothing, typ=:nor, lo=nothing, hi=nothing, n=100)
    z, nor, a = _grid(x, lo, hi, n), typ == :nor, gfmt(alpha)
    s = _curve((y, w, k) -> [zz != 0 || alpha == 0 || !nor ? fgt0(y, w, zz, alpha, nor) : 0.0 for zz in z], x, weight, hsize, group)
    Curve(z, s, "Poverty line (z)", "FGT(z, alpha=$a)", "FGT curve (alpha = $a)")
end

function ccdf(x; kw...)
    c = cfgt(x, 0; typ=:abs, kw...)
    Curve(c.x, c.series, "y", "F(y)", "CDF curve")
end

@loops function cquantile(x; weight=nothing, hsize=nothing, group=nothing, typ=:none, lo=0.0, hi=1.0, n=100)
    p = linspace(lo, hi, n)
    s = _curve(x, weight, hsize, group) do y, w, k
        o = order(y)
        mu, q = wsum(w, y) / ksum(w), y[o]
        interp(p, csum(w[o]) ./ ksum(w), typ == :nor ? q ./ mu : typ == :abs ? q .- mu : q)
    end
    Curve(p, s, "Percentiles (p)", (none="Q(p)", nor="Q(p)/mean", abs="Q(p) - mean")[typ],
          (none="Quantile curve", nor="Normalised quantile curve", abs="Absolute quantile curve")[typ])
end

function cdensity(x; weight=nothing, hsize=nothing, group=nothing, lo=nothing, hi=nothing, n=100)
    z = _grid(x, lo, hi, n)
    s = _curve((y, w, k) -> (h = bandwidth(y, w); [dens(y, w, zz, h) for zz in z]), x, weight, hsize, group)
    Curve(z, s, "y", "f(y)", "Density curve")
end

# ============================================================================================ decompositions
function _gmeans(y, fw, g)
    m = [(i = member(g, k); wsum(fw[i], y[i]) / ksum(fw[i])) for k in eachindex(g)]
    m[g.code]
end

pct(r) = (100 * r[1], 100 * r[2])

@loops function dfgt_group(x, group, pline, alpha=0; kw...)
    (; y, hs, d, g) = prep(x; group, kw...)
    num = hs .* gapn(y, pline, alpha)
    R = map(eachindex(g)) do k
        i = mask(g, k)
        (ratio_se(d, num .* i, hs .* i)..., ratio_se(d, hs .* i, hs)..., ratio_se(d, num .* i, hs)..., pct(ratio_se(d, num .* i, num))...)
    end
    t = ratio_se(d, num, hs)
    push!(R, (t..., 1.0, 0.0, t..., 100.0, 0.0))
    _tab([g.labs; "Population"], ["FGT", "FGT_SE", "Pop.Share", "Share_SE", "Abs.Contr", "Abs_SE", "Rel.Contr%", "Rel_SE"], R,
         "FGT poverty by groups (alpha=$(gfmt(alpha)))")
end

"standard errors of the within and the between component"
@loops function _entropy_bw(y, muk, hs, d, t)
    fw = hs .* d.weight
    S = ksum(fw)
    mu = wsum(fw, y) / S
    wm(v) = wsum(fw, v) / S
    if t == 0
        a = log.(mu ./ muk) .- (1 ./ muk) .* (y .- muk) .+ (1 / mu) .* (y .- mu)
        c = log.(mu ./ y) .+ (1 / mu) .* (y .- mu)
    elseif t == 1
        g1, g2 = wm(.-(1 ./ muk) .* (y ./ mu)), wm(.-(y ./ mu^2) .* log.(y ./ muk))
        g3 = wm(.-(y ./ mu^2) .* log.(y ./ mu) .- (1 / mu) .* (y ./ mu))
        a = (y ./ mu) .* log.(y ./ muk) .+ g1 .* (y .- muk) .+ g2 .* (y .- mu)
        c = (y ./ mu) .* log.(y ./ mu) .+ g3 .* (y .- mu)
        return ratio_se(d, hs .* a, hs)[2], ratio_se(d, hs .* (c .- a), hs)[2]
    else
        cf = 1 / (t * (t - 1))
        g1 = t .* muk .^ (t - 1) ./ mu^t
        g2, g3 = wm(-t * mu^(-t - 1) .* muk .^ t), wm(-t * mu^(-t - 1) .* y .^ t)
        a = cf .* (muk .^ t ./ mu^t .- 1 .+ g1 .* (y .- muk) .+ g2 .* (y .- mu))
        c = cf .* (y .^ t ./ mu^t .- 1 .+ g3 .* (y .- mu))
    end
    ratio_se(d, hs .* (c .- a), hs)[2], ratio_se(d, hs .* a, hs)[2]
end

@loops function dentropy_group(x, group, theta=0; kw...)
    (; y, hs, d, g) = prep(x; group, positive=true, kw...)
    t, f, tot = theta, _fent(y, theta), _entropy(y, hs, d, theta)
    fac(m) = t == 0 ? 1.0 : ((m[1] / m[2]) / (m[4] / m[5]))^t
    ent(s, n, f) = t == 0 ? log(s / n) - f / n : t == 1 ? f / s - log(s / n) : 1 / (t * (t - 1)) * ((f / n) * (n / s)^t - 1)
    gabs(m) = ent(m[1], m[2], m[3]) * (m[2] / m[5]) * fac(m)
    ac, rc, R = 0.0, 0.0, Vec[]
    for k in eachindex(g)
        h = hs .* mask(g, k)
        Z = [h .* y h h .* f hs .* y hs hs .* f]
        a, r = fun_se(d, Z, gabs), fun_se(d, Z, m -> gabs(m) / ent(m[4], m[5], m[6]))
        ac += a[1]
        rc += r[1]
        push!(R, [_entropy(y, h, d, t)..., ratio_se(d, h, hs)..., fun_se(d, Z, fac)..., a..., pct(r)...])
    end
    muk = _gmeans(y, hs .* d.weight, g)
    b = _entropy(muk, hs, d, t)
    swit, sbet = _entropy_bw(y, muk, hs, d, t)
    push!(R, [NA, NA, NA, NA, NA, NA, ac, swit, 100 * rc, NA], [b..., NA, NA, NA, NA, b[1], sbet, 100 * b[1] / tot[1], NA],
          [tot..., 1, 0, NA, NA, tot..., 100, 0])
    _tab([g.labs; "Within"; "Between"; "Population"], ["Entropy", "Ent_SE", "Pop.Share", "Share_SE", "(muk/mu)^t", "Fac_SE", "Abs.Contr",
         "Abs_SE", "Rel.Contr%", "Rel_SE"], R, "Generalized entropy by groups (theta=$(gfmt(t)))")
end

@loops function dgini_group(x, group; typ=:rel, kw...)
    (; y, hs, d, g) = prep(x; group, kw...)
    G, Gs = _es(gini_vec(y, hs, d, nothing, typ))
    ac, R, hy = 0.0, Vec[], hs .* y
    for k in eachindex(g)
        h = hs .* mask(g, k)
        v = gini_vec(y, h, d, nothing, typ)
        a = fun_se(v.d, [v.a h[v.o] hs[v.o] hy[v.o]], m -> 0.5 * m[1] * m[2] / (m[3] * m[4]))
        ac += a[1]
        push!(R, [v.est, v.se, ratio_se(d, h, hs)..., ratio_se(d, h .* y, hy)..., a..., 100 * a[1] / G, 100 * a[2] / G])
    end
    b = gini_vec(_gmeans(y, hs .* d.weight, g), hs, d, nothing, typ).est
    for v in (ac, b, G - b - ac)
        push!(R, [NA, NA, NA, NA, NA, NA, v, NA, 100 * v / G, NA])
    end
    push!(R, [G, Gs, 1, 0, 1, 0, G, Gs, 100, 0])
    _tab([g.labs; "Within"; "Between"; "Overlap"; "Population"], ["Gini", "Gini_SE", "Pop.Share", "Share_SE", "Inc.Share", "IncSh_SE",
         "Abs.Contr", "Abs_SE", "Rel.Contr%", "Rel_SE"], R, "Gini by groups")
end

_split(sources) = (String[string(k) for (k, _) in sources], Vec[Vec(v) for (_, v) in sources])
@loops _total(S) = foldl((a, b) -> a .+ b, S)

"sources: pairs name => vector"
@loops function dgini_source(sources; kw...)
    names, S = _split(sources)
    tot = _total(S)
    (; hs, d) = prep(tot; kw...)
    G, Gs = _es(gini_vec(tot, hs, d))
    R = map(S) do yk
        c, k = gini_vec(yk, hs, d, tot), gini_vec(yk, hs, d)
        ia, ib = similar(yk), similar(yk)
        ia[k.o], ib[k.o] = k.a, k.b
        r = fun_se(c.d, [c.a c.b ia[c.o] ib[c.o]], m -> (m[1] / m[2]) / (m[3] / m[4]))
        a = fun_se(c.d, [(2 .* hs .* yk)[c.o] (2 .* hs .* tot)[c.o] c.a c.b], m -> (m[1] / m[2]) * (m[3] / m[4]))
        [ratio_se(d, hs .* yk, hs .* tot)..., k.est, k.se, c.est, c.se, r..., a..., 100 * a[1] / G, 100 * a[2] / G]
    end
    push!(R, [1, 0, G, Gs, G, Gs, 1, 0, G, Gs, 100, 0])
    _tab([names; "Total"], ["Inc.Share", "IncSh_SE", "Own.Gini", "OwnG_SE", "Concentr", "Conc_SE", "Gini.Corr", "Corr_SE",
         "Abs.Contr", "Abs_SE", "Rel.Contr%", "Rel_SE"], R, "Gini by sources (Rao / Lerman-Yitzhaki)")
end

"Transient and chronic poverty.  M: matrix records x periods; approach :jr (Jalan-Ravallion) or :dag (Duclos-Araar-Giles)"
@loops function dtcpov(M::AbstractMatrix, pline, alpha; approach=:jr, level=95, kw...)
    T, nm = size(M, 2), "Transient / chronic FGT poverty"
    (; hs, d, k) = prep(vec(sum(M; dims=2)); kw...)
    X = [M[k, j] for j in 1:T]
    tga, tg1 = _total([hs .* gapn(x, pline, alpha) for x in X]), _total([hs .* gapn(x, pline, 1) for x in X])
    nsi = hs .* T
    if approach == :jr
        cga = hs .* gapn(_total(X) ./ T, pline, alpha)
        return _est_table(["Transient", "Chronic", "Total"], [ratio_se(d, tga .- T .* cga, nsi), ratio_se(d, cga, hs), ratio_se(d, tga, nsi)], d, level, nm)
    end
    f, e = ratio_se(d, tga, nsi), 1 / alpha
    tf, sf = f[1]^e, f[1] > 0 ? f[2] * e * f[1]^(e - 1) : NA
    th = fin.(hs .* ((tga ./ (T .* hs)) .^ e .- tg1 ./ (T .* hs)))
    sg = tg1 ./ T
    tr, ga = ratio_se(d, th, hs), ratio_se(d, sg, hs)
    Z = [tga sg th nsi hs]
    c1 = fun_se(d, Z, q -> max(q[1] / q[4], 0.0)^e - q[3] / q[5])
    c2 = fun_se(d, Z, q -> max(q[1] / q[4], 0.0)^e - q[3] / q[5] - q[2] / q[5])
    _est_table(["Gamma_1", "C_alpha", "Transient", "Chronic", "Total"], [ga, (tf - tr[1] - ga[1], c2[2]), tr, (tf - tr[1], c1[2]), (tf, sf)], d, level, nm)
end

# ============================================================================================ dominance
"two distributions (y, hs, d, rank) and true if they are two groups of one sample"
@loops function _two(x1, x2, weight1, hsize1, weight2, hsize2, group, design1, design2, r1=nothing, r2=nothing)
    if x2 !== nothing
        a, b = prep(x1; weight=weight1, hsize=hsize1, design=design1), prep(x2; weight=weight2, hsize=hsize2, design=design2)
        return (a.y, a.hs, a.d, _at(r1, a.k)), (b.y, b.hs, b.d, _at(r2, b.k)), false
    end
    (; y, hs, d, g, k) = prep(x1; weight=weight1, hsize=hsize1, design=design1, group)
    length(g.labs) == 2 || throw(ArgumentError("group must have exactly two distinct values"))
    r = _at(r1, k)
    (y, hs .* mask(g, 1), d, r), (y, hs .* mask(g, 2), d, r), true
end

@loops function _verdict(x0, dif0, kind)
    f = isfinite.(dif0)
    x, dif = x0[f], dif0[f]
    tol = max(1e-9, 1e-7 * maximum(abs, dif))
    pos, neg = any(>(tol), dif), any(<(-tol), dif)
    s = [abs(v) <= tol ? 0.0 : sign(v) for v in dif]
    cr = Float64[x[i] - dif[i] * (x[i+1] - x[i]) / (dif[i+1] - dif[i]) for i in 1:length(dif)-1 if s[i] != 0 && s[i+1] != 0 && s[i] != s[i+1]]
    p = kind == :pov
    c = if !pos && !neg
        p ? "Identical distributions: no dominance." : "Identical curves: no dominance."
    elseif !neg
        p ? "Distribution 1 dominates distribution 2 (lower poverty over the range)." : "Curve 2 lies above curve 1: distribution 2 dominates (Lorenz)."
    elseif !pos
        p ? "Distribution 2 dominates distribution 1 (lower poverty over the range)." : "Curve 1 lies above curve 2: distribution 1 dominates (Lorenz)."
    else
        "Curves cross: no dominance over the range."
    end
    c, cr
end

@loops function _pvar(d1, d2, paired, u1::Vec, u2::Vec)
    paired || return cov(d1, u1) + cov(d2, u2)
    cov(d1, u2 .- u1)
end

@loops function _mkdiff(d1, d2, paired, x, e1, e2, se, level, kind, xlab, ylab, title)
    df = paired ? dof(d1) : dof(d1) + dof(d2)
    dif, t = e2 .- e1, tq(level, df)
    c, cr = _verdict(x, dif, kind)
    Curve(x, ["Difference" => dif], xlab, ylab, title, false, dif .- t .* se, dif .+ t .* se,
          Dict{Symbol,Any}(:curve1 => e1, :curve2 => e2, :se => se, :conclusion => c, :intersections => cr, :df => df))
end

"Difference of two FGT curves of alpha = order - 1 (dicfgt) and the conclusion of the dominance test (dompov)"
@loops function dompov(x1, x2=nothing; order=1, weight1=nothing, hsize1=nothing, weight2=nothing, hsize2=nothing, group=nothing, design1=nothing,
                design2=nothing, typ=:nor, lo=nothing, hi=nothing, n=100, level=95)
    al, nor = order - 1, typ == :nor
    (y1, h1, d1, _), (y2, h2, d2, _), pa = _two(x1, x2, weight1, hsize1, weight2, hsize2, group, design1, design2)
    z = _grid(pa ? y1 : [y1; y2], lo, hi, n)
    T1, T2 = wsum(d1.weight, h1), wsum(d2.weight, h2)
    e1, e2, se = zeros(n + 1), zeros(n + 1), zeros(n + 1)
    for (k, zz) in enumerate(z)
        zz == 0 && al != 0 && nor && continue
        n1, n2 = h1 .* gapn(y1, zz, al, nor), h2 .* gapn(y2, zz, al, nor)
        a, b = wsum(d1.weight, n1) / T1, wsum(d2.weight, n2) / T2
        n1 .= (n1 .- a .* h1) ./ T1
        n2 .= (n2 .- b .* h2) ./ T2
        e1[k], e2[k], se[k] = a, b, sqrt(_pvar(d1, d2, pa, n1, n2))
    end
    _mkdiff(d1, d2, pa, z, e1, e2, se, level, :pov, "Poverty line (z)", "FGT2 - FGT1  (alpha = $(gfmt(al)))", "Poverty dominance test (order s = $order)")
end

"Difference between two FGT curves (alpha instead of order)"
dicfgt(x1, x2=nothing; alpha=0, kw...) = dompov(x1, x2; order=alpha + 1, kw...)

"nonparametric regression E[y | x = x0]"
function _kreg(x::Vec, y::Vec, fw::Vec, x0, h=bandwidth(x, fw))
    K = [nexp(-0.5 * abs2((x0 - v) / h)) for v in x]
    wsum(fw, K, y) / wsum(fw, K)
end

"influence of the records on the ordinate p of a Lorenz curve; r: ranking variable, q: its quantile, e: the mean of y at q"
function _linf(y::Vec, hs::Vec, d::Design, r::Vec, p, q, e, gen)
    w = d.weight
    num = [@inbounds(hs[i] * (p * e + (y[i] - e) * (r[i] < q))) for i in eachindex(y)]
    Td = gen ? wsum(w, hs) : ksum(i -> @inbounds(w[i] * (hs[i] * y[i])), length(y))
    t = wsum(w, num) / Td
    @inbounds for i in eachindex(num)
        num[i] = (num[i] - t * (gen ? hs[i] : hs[i] * y[i])) / Td
    end
    num
end

"Difference of two Lorenz or concentration curves (diclorenz) and the conclusion of the dominance test (domineq)"
@loops function domineq(x1, x2=nothing; weight1=nothing, hsize1=nothing, weight2=nothing, hsize2=nothing, group=nothing, rank1=nothing, rank2=nothing,
                 design1=nothing, design2=nothing, typ=:rel, lo=0.0, hi=1.0, n=100, level=95)
    A, B, pa = _two(x1, x2, weight1, hsize1, weight2, hsize2, group, design1, design2, rank1, rank2)
    p, se, gen = linspace(lo, hi, n), zeros(n + 1), typ == :gen
    P = map((A, B)) do (y, hs, d, rk)           # curve, ranking variable, its quantiles, means of y at the quantiles
        fw, r = d.weight .* hs, rk === nothing ? y : Vec(rk)
        q = wq(r, fw, p)
        (; y, hs, d, r, q, L=lorenz_ord(y, fw, rk, typ, p), e=rk === nothing ? q : (h = bandwidth(r, fw); [_kreg(r, y, fw, v, h) for v in q]))
    end
    for (k, q) in enumerate(p)
        0 < q < 1 || continue
        u1, u2 = (_linf(a.y, a.hs, a.d, a.r, q, a.q[k], a.e[k], gen) for a in P)
        se[k] = sqrt(_pvar(A[3], B[3], pa, u1, u2))
    end
    _mkdiff(A[3], B[3], pa, p, P[1].L, P[2].L, se, level, :ineq, "Percentile (p)", gen ? "GL2 - GL1" : "L2 - L1", "Lorenz dominance test")
end
const diclorenz = domineq

"Bidimensional poverty dominance of two groups of one sample (difference surface)"
@loops function dombdpov(a1, b1, group; design::Design, alpha1=0, alpha2=0, hsize=nothing, lo1=nothing, hi1=nothing, lo2=nothing, hi2=nothing, par1=20, par2=20)
    g, w = Grp(group), design.weight
    hs = _arr(hsize, length(w))
    h1, h2 = hs .* mask(g, 1), hs .* mask(g, 2)
    z1, z2 = _grid(a1, lo1, hi1, par1), _grid(b1, lo2, hi2, par2)
    T1, T2 = wsum(w, h1), wsum(w, h2)
    D, S, f = zeros(par1 + 1, par2 + 1), zeros(par1 + 1, par2 + 1), zeros(length(w))
    for (i, p) in enumerate(z1), (j, q) in enumerate(z2)
        f .= gap.(a1, p, alpha1) .* gap.(b1, q, alpha2)
        R1, R2 = wsum(w, h1, f) / T1, wsum(w, h2, f) / T2
        D[i, j] = R2 - R1
        S[i, j] = sqrt(cov(design, (h2 .* f .- R2 .* h2) ./ T2 .- (h1 .* f .- R1 .* h1) ./ T1))
    end
    tol = max(1e-9, 1e-7 * maximum(abs, D))
    pos, neg = any(>(tol), D), any(<(-tol), D)
    Surface(z1, z2, D, S, !pos && !neg ? "Identical surfaces: no bidimensional dominance." :
                          !neg ? "Distribution 1 dominates distribution 2 over the grid (lower bidim. poverty)." :
                          !pos ? "Distribution 2 dominates distribution 1 over the grid (lower bidim. poverty)." :
                          "Surfaces intersect: no bidimensional dominance over the grid.")
end

# ============================================================================================ polarization
"bandwidth of DASP for the polarization index"
@loops function _oph(y, fw, al)
    k = fw .!= 0
    yy, ww = y[k], fw[k]
    n, W = length(yy), ksum(ww)
    m, wn = wsum(ww, yy) / W, ww .* n ./ W
    d2 = ksum(i -> @inbounds(wn[i] * abs2(yy[i] - m)), n)
    sd, m2 = sqrt(d2 / (n - 1)), d2 / n
    sk = m2 > 0 ? ksum(i -> @inbounds(wn[i] * (yy[i] - m)^3), n) / n / m2^1.5 : 0.0
    sk > 6 || return 4.7 * n^-0.5 * sd * al^0.1
    q, ly = wq(yy, ww, [0.25, 0.75]), log.(yy)
    lm = wsum(ww, ly) / W
    ls = sqrt(ksum(i -> @inbounds(wn[i] * abs2(ly[i] - lm)), n) / (n - 1))
    n^-0.5 * (q[2] - q[1]) * (3.76 + 14.7 * ls) / ((1 + 1.09e-4 * ls)^(7268 + 15323 * al))
end

"Duclos-Esteban-Ray index, se, alienation, identification, correlation"
@loops function _der(y0, hs0, d, al)
    o = order(y0)
    hs, d2, n = hs0[o], sub(d, o), length(y0)
    fw = hs .* d2.weight
    W = ksum(fw)
    y = y0[o]
    y ./= wsum(fw, y) / W
    aa, mu = _alienation(y, fw)[1], wsum(fw, y) / W
    fk = ones(n)
    if al != 0
        h = _oph(y, fw, al)
        fk .= pw.(_ksums(y, fw, h) ./ (h * S2PI * W), al)
    end
    alien, ident = wsum(fw, aa) / W / (2mu), ksum(fk) / n
    ca = fk .* aa
    te = wsum(fw, ca) / W
    pol = te / (2 * mu^(1 - al))
    u1, u2 = _upper(fw .* fk .* y), _upper(fw .* fk)
    s1, s2 = wsum(fw, fk) / W, wsum(fw, y, fk) / W
    a = [hs[i] == 0 ? 0.0 : hs[i] * ((1 + al) * ca[i] + (y[i] * s1 - s2) + (u1[i] - u2[i] * y[i]) * (2 / W) - (1 + al) * te) for i in 1:n]
    m, V = means(d2, [a hs .* y hs])
    g = [1 / (m[2]^(1 - al) * m[3]^al), m[1] * (al - 1) / (m[2]^(2 - al) * m[3]^al), -al * m[1] / (m[2]^(1 - al) * m[3]^(al + 1))]
    pol, _sq(dvar(g, V)) / 2, alien, ident, pol / (alien * ident) - 1
end

function ipola(x, alpha=0.5; level=95, kw...)
    p = prep(x; kw...)
    _grouped(h -> _der(p.y, h, p.d, alpha), p, "Duclos-Esteban-Ray polarization", level)
end

function dipola(x, alpha=0.5; level=95, kw...)
    p = prep(x; kw...)
    _grouped(h -> _der(p.y, h, p.d, alpha), p, "Duclos-Esteban-Ray polarization (decomposition)", level, ("Alienation", "Identification", "Correlation"))
end

@loops function ipolfw(x; level=95, kw...)
    p = prep(x; kw...)
    o = order(p.y)
    y, d2 = p.y[o], sub(p.d, o)
    _grouped(p, "Foster-Wolfson polarization", level) do h
        hs = h[o]
        fw = hs .* d2.weight
        W, q = ksum(fw), wq(y, fw, 0.5)
        fq = dens(y, fw, q)
        aa, mu = _alienation(y, fw)
        xi = wsum(fw, aa) / W
        th = (_upper(fw .* y) .- _upper(fw) .* y) .* (2 / W)
        a = hs .* (2 .* y .- aa .- (y .- mu) .- th .+ xi) .- 4 .* hs .* (0.5 * q .+ (y .- q) .* (y .< q))
        ratio_se(d2, a, hs .* q .- hs .* ((q .> y) .- 0.5) ./ fq)
    end
end

# ============================================================================================ pro-poor growth
"two income vectors of the same records (one design, household size per period): weights f, population S, mean m"
struct Pair2
    x1::Vec
    x2::Vec
    h1::Vec
    h2::Vec
    d::Design
    f1::Vec
    f2::Vec
    S1::Float64
    S2::Float64
    m1::Float64
    m2::Float64
end
@loops function Pair2(x, y; weight=nothing, hsize1=nothing, hsize2=nothing, design=nothing)
    n = length(x)
    d0::Design = design === nothing ? Design(_arr(weight, n)) : design
    a, b = _arr(hsize1, n), _arr(hsize2, n)
    k = isfinite.(x) .& isfinite.(y) .& isfinite.(d0.weight) .& isfinite.(a) .& isfinite.(b)
    x1, x2, h1, h2, d = Vec(x[k]), Vec(y[k]), a[k], b[k], sub(d0, k)
    f1, f2 = d.weight .* h1, d.weight .* h2
    S1, S2 = ksum(f1), ksum(f2)
    Pair2(x1, x2, h1, h2, d, f1, f2, S1, S2, wsum(f1, x1) / S1, wsum(f2, x2) / S2)
end

@loops function _dual(q::Pair2, pp, q1, q2, bw1, bw2, crv)
    (; x1, x2, h1, h2, S1, S2) = q
    f1, f2 = dens(x1, q.f1, q1, bw1), dens(x2, q.f2, q2, bw2)
    i1 = h1 .* q1 .- h1 .* ((q1 .> x1) .- pp) ./ f1
    i2 = h2 .* q2 .- h2 .* ((q2 .> x2) .- pp) ./ f2
    V = cov(q.d, [h1 .* x1 h1 i1 h2 .* x2 h2 i2])
    e1, e2, b1, b2 = q.m1 * S1, q.m2 * S2, q1 * S1, q2 * S2
    crv == 1 && return q2 - q1, _sq(dvar([0, b1 / S1^2, -1 / S1, 0, -b2 / S2^2, 1 / S2], V))
    crv == 2 && return q2 / q1 - 1, _sq(dvar([0, b2 / (b1 * S2), -b2 * S1 / (S2 * b1^2), 0, -(b2 * S1) / (b1 * S2^2), S1 / (S2 * b1)], V))
    g = [e2 * S1 / (S2 * e1^2), b2 / (b1 * S2) - e2 / (e1 * S2), -b2 * S1 / (S2 * b1^2), -S1 / (S2 * e1),
         -(b2 * S1) / (b1 * S2^2) + (e2 * S1) / (e1 * S2^2), S1 / (S2 * b1)]
    q2 / q1 - q.m2 / q.m1, _sq(dvar(g, V))
end

function _quantile(v, p)                    # unweighted, linear interpolation
    s = sort(v)
    h = (length(s) - 1) * p + 1
    i = clamp(floor(Int, h), 1, max(length(s) - 1, 1))
    s[i] + (h - i) * (s[min(i + 1, end)] - s[i])
end

"""Pro-poor curves.  Primal: difference of the FGT curves (app :abs or :rel); dual: crv 1 = Q2 - Q1, 2 = Q2/Q1 - 1,
3 = Q2/Q1 - mean2/mean1"""
@loops function cpropoor(x1, x2; primal=true, alpha=0, app=:abs, crv=1, cons=0.0, lo=nothing, hi=nothing, n=100, level=95, kw...)
    q = Pair2(x1, x2; kw...)
    d, t, est, se = q.d, tq(level, dof(q.d)), zeros(n + 1), zeros(n + 1)
    if primal
        nor = app == :rel && alpha != 0
        x = linspace(lo === nothing ? min(minimum(q.x1), minimum(q.x2)) : lo, hi === nothing ? max(_quantile(q.x1, 0.99), _quantile(q.x2, 0.99)) : hi, n)
        for (i, z) in enumerate(x)
            z2 = app == :rel ? (q.m2 / q.m1) * z : z + cons
            m, V = means(d, [q.h1 .* gapn(q.x1, z, alpha, nor) q.h1 q.h2 .* gapn(q.x2, z2, alpha, nor) q.h2])
            est[i] = m[3] / m[4] - m[1] / m[2]
            se[i] = _sq(dvar([-1 / m[2], m[1] / m[2]^2, 1 / m[4], -m[3] / m[4]^2], V))
        end
        xl, tt = "Poverty line (z)", "$(app == :rel ? "Relative" : "Absolute") pro-poor curve (order s=$(alpha + 1))"
    else
        x = linspace(something(lo, 0.05), something(hi, 0.95), n)
        b1, b2, q1, q2 = bandwidth(q.x1, q.f1), bandwidth(q.x2, q.f2), wq(q.x1, q.f1, x), wq(q.x2, q.f2, x)
        for (i, p) in enumerate(x)
            est[i], se[i] = _dual(q, p, q1[i], q2[i], b1, b2, crv)
        end
        xl, tt = "Percentiles (p)", "Dual pro-poor curve (crv=$crv)"
    end
    Curve(x, ["Difference" => est], xl, "Difference (2 - 1)", tt, false, est .- t .* se, est .+ t .* se, Dict{Symbol,Any}(:pair => q, :se => se))
end

"Growth incidence curve"
@loops function gicur(x1, x2; pline=nothing, lo=0.05, hi=0.95, kw...)
    c = cpropoor(x1, x2; primal=false, crv=2, lo, hi, kw...)
    q::Pair2, v = c.extra[:pair], c.series[1].second
    ex = Dict{Symbol,Any}(:mean_growth => q.m2 / q.m1 - 1, :se => c.extra[:se])
    if pline !== nothing
        s = v[c.x .<= fgt0(q.x1, q.f1, pline, 0)]
        ex[:poor_growth] = isempty(s) ? NA : ksum(s) / length(s)
    end
    Curve(c.x, ["growth" => v], "Percentiles (p)", "Growth rate  Q2(p)/Q1(p) - 1", "Growth incidence curve", false, c.lb, c.ub, ex)
end

"Pro-poor growth indices: Ravallion-Chen, Kakwani-Pernia, poverty-equivalent growth rate"
@loops function ipropoor(x1, x2, pline, alpha=0; typ=:nor, level=95, kw...)
    q = Pair2(x1, x2; kw...)
    y1, y2, h1, h2, d, mu1, mu2, pl, al = q.x1, q.x2, q.h1, q.h2, q.d, q.m1, q.m2, pline, alpha
    cpl, nor, n = mu1 / mu2 * pl, typ == :nor, length(y1)
    if al == 0
        de = dens(y1, ones(n), cpl)
        p1, p2 = pl / mu2 * de, -pl * mu1 / mu2^2 * de
    elseif !nor
        s = ksum(gapn(y1, cpl, al - 1, false)) / n
        p1, p2 = al * pl / mu2 * s, -al * pl * mu1 / mu2^2 * s
    else
        s = ksum([(t = (y / pl) * (mu2 / mu1); 1 > t ? pw(1 - t, al - 1) * y / pl : 0.0) for y in y1]) / n
        p1, p2 = al * mu2 / mu1^2 * s, -al / mu1 * s
    end
    poor = pl .> y1
    w2 = [poor[i] ? -h2[i] * (y2[i] / y1[i]) : 0.0 for i in 1:n]
    hy1, hy2, hp = h1 .* y1, h2 .* y2, h1 .* poor
    n1, n2 = h1 .* gapn(y1, pl, al, nor), h2 .* gapn(y2, pl, al, nor)
    n12 = h1 .* gapn(y1, pl * mu1 / mu2, al, nor) .+ p1 .* h1 .* (y1 .- mu1) .+ p2 .* h2 .* (y2 .- mu2)
    (a1, a2, a3, a4, a5, a6, a7), V = means(d, [-hp h1 hp hy1 w2 h2 hy2])
    e0 = e00 = s0 = s00 = NA
    if a3 != 0
        e0 = (a1 / a2 - a5 / a6) / (a3 / a2)
        s0 = _sq(dvar([1 / a3, -a5 / (a3 * a6), -a1 / a3^2 + (a2 * a5) / (a3^2 * a6), 0, -a2 / (a3 * a6), (a2 * a5) / (a3 * a6^2), 0], V))
        e00 = e0 - ((a2 * a7) / (a6 * a4) - 1)
        s00 = _sq(dvar([1 / a3, -a5 / (a3 * a6) - a7 / (a4 * a6), -a1 / a3^2 + (a2 * a5) / (a3^2 * a6), (a2 * a7) / (a4^2 * a6),
                        -a2 / (a3 * a6), (a2 * a5) / (a3 * a6^2) + (a2 * a7) / (a4 * a6^2), -a2 / (a4 * a6)], V))
    end
    (s1, s2, s5, s7, s3, s4, s6), V = means(d, [n1 h1 hy1 n12 n2 h2 hy2])
    A, B, C, D = s4 * s1 - s3 * s2, (s1 - s7) * s4, s6 * s2 - s5 * s4, s5 * s4
    A3, F = s4 * s7 - s3 * s2, C / D
    E = E3 = t1 = t2 = t3 = NA
    if !(abs(s1 - s7) <= 1e-9 * abs(s1))     # otherwise: growth too small to change poverty, indices undefined
        E, E3 = A / B, A3 / B
        t1 = _sq(dvar([(s4 * B - A) / B^2, -s3 / B, 0, s4 * A / B^2, -s2 / B, (s1 * B - (s1 - s7) * A) / B^2, 0], V))
        t2 = _sq(dvar([F * ((s4 * B - A) / B^2), E * (s6 / D) - F * (s3 / B), -E * ((s4 * (D + C)) / D^2), F * (s4 * A / B^2),
                       -F * (s2 / B), -E * (s5 * (D + C) / D^2) + F * ((s1 * B - (s1 - s7) * A) / B^2), E * s2 / D], V))
        t3 = _sq(dvar([F * ((-s4 * A3) / B^2), E3 * (s6 / D) - F * (s3 / B), -E3 * ((s4 * (D + C)) / D^2), F * (s4 * (B + A3) / B^2),
                       -F * (s2 / B), -E3 * (s5 * (D + C) / D^2) + F * ((s7 * B - (s1 - s7) * A3) / B^2), E3 * s2 / D], V))
    end
    tg = _sq(dvar([0, s6 / D, -((s4 * (D + C)) / D^2), 0, 0, -(s5 * (D + C) / D^2), s2 / D], V))
    _est_table(["Growth rate (g)", "Ravallion-Chen (2003)", "Ravallion-Chen - g", "Kakwani-Pernia (2000)", "PEGR", "PEGR - g"],
               [(F, tg), (e0, s0), (e00, s00), (E, t1), (F * E, t2), (F * E3, t3)], d, level, "Pro-poor indices")
end

# ============================================================================================ targeting
"Marginal impact on poverty of a transfer to a group (:lump: constam per person; :prop: prop % of income)"
@loops function itargetg(x, group=nothing; pline, alpha=0, typ=:lump, constam=1.0, prop=1.0, kw...)
    p = prep(x; group, kw...)
    y, d, g, hst, pr = p.y, p.d, p.g, p.hs, typ == :prop
    am = pr ? prop / 100 : constam
    function mk(hs)
        if alpha == 0
            s = hs .> 0
            num, h = hs .* (pline .> y), bandwidth(y[s], (d.weight .* hs)[s])
            ni = .-hs .* kern.(y, h, pline)
            pr && (ni .*= pline)
        else
            num, ni = hs .* gapn(y, pline, alpha), -alpha / pline .* hs .* gapn(y, pline, alpha - 1)
            pr && (ni .= alpha .* num .+ pline .* ni)
        end
        a, b = ratio_se(d, ni, hs), ratio_se(d, ni, hst)
        (ratio_se(d, hs, hst)..., ratio_se(d, num, hs)..., a[1] * am, a[2] * am, b[1] * am, b[2] * am)
    end
    R = g === nothing ? [mk(hst)] : [[mk(hst .* mask(g, k)) for k in eachindex(g)]; mk(hst)]
    _tab(g === nothing ? ["Population"] : [g.labs; "Population"], ["Pop.share", "Pop.share.SE", "FGT", "FGT.SE", "Impact.group",
         "Impact.group.SE", "Impact.pop", "Impact.pop.SE"], R, "Targeting (poverty reduction)")
end

"group and transfer with the largest poverty reduction per unit of transfer"
@loops function _best(yt, fw, idx, al, pl, budget, part)
    S = ksum(fw)
    best, bg, bt = -Inf, 1, 0.0
    for (g, s) in enumerate(idx)
        yy, ww = yt[s], fw[s]
        sw = ksum(ww)
        phi, poor = sw / S, pl .> yy
        any(poor) || continue
        yp, wp = yy[poor], ww[poor]         # only the poor change the index
        mx = min(budget / phi, maximum(pl .- yp))
        mx <= 0 && continue
        for r in linspace(0, mx, part)[2:end]
            f = phi * _gain(yp, wp, r / phi, al, pl) / sw / r
            f > best && ((best, bg, bt) = (f, g, r))
        end
    end
    bt, bg
end
"Optimal allocation of a budget (trans per person of the population) over groups"
@loops function ogtpr(x, group, pline, alpha=0; trans=1.0, part=200, kw...)
    (; y, hs, d, g) = prep(x; group, kw...)
    fw = d.weight .* hs
    idx = [findall(member(g, k)) for k in eachindex(g)]
    phi, cost = [ksum(fw[i]) / ksum(fw) for i in idx], zeros(length(idx))
    t, b = _best(y, fw, idx, alpha, pline, trans, part)
    cost[b] = min(t, trans)
    left, guard = trans - foldl(+, cost), 0
    while left > trans / 1e4 && guard < 1000
        guard += 1
        yt = y .+ (cost ./ phi)[g.code]
        t, b = _best(yt, fw, idx, alpha, pline, left, alpha != 0 ? max(2, trunc(Int, (left / trans) * part)) : part)
        t == 0 && break
        cost[b] += min(t, left)
        left = trans - foldl(+, cost)
        if left <= trans / 1e4
            cost[b] += left
            left = 0.0
        end
    end
    T = Table(g.labs, ["FGT" => [fgt0(y[i], fw[i], pline, alpha) for i in idx], "Pop.share" => 100 .* phi, "Opt.transfer.pc" => cost ./ phi,
                       "Opt.transfer" => cost], "Optimal group targeting")
    T.extra[:used] = trans - left
    T
end

# ============================================================================================ poverty elasticities
@loops function efgt_growth(x, pline, alpha=0; group=nothing, level=95, kw...)
    p = prep(x; group, kw...)
    y, d, hst = p.y, p.d, p.hs
    t = _grouped(p, "FGT growth elasticity", level) do hs
        if alpha == 0
            s = hs .> 0
            num = .-hs .* pline .* kern.(y, bandwidth(y[s], (d.weight .* hs)[s]), pline)
        else
            num = alpha .* (hs .* gapn(y, pline, alpha) .- hs .* gapn(y, pline, alpha - 1))
        end
        (a, b, c, e), V = means(d, [num hs hst .* gapn(y, pline, alpha) hst])
        c == 0 && return NA, NA
        a * e / (b * c), _sq(dvar([e / (b * c), -a * e / (b^2 * c), -a * e / (c^2 * b), a / (b * c)], V))
    end
    group === nothing && (t.rows[1] = "Population")
    t
end

@loops function efgt_gini(x, pline, alpha=0; level=95, kw...)
    p = prep(x; kw...)
    y, d = p.y, p.d
    _grouped(p, "FGT inequality (Gini) elasticity", level) do hs
        fw, o, v = d.weight .* hs, order(y), similar(y)
        v[o] = _gini_parts(y[o], hs[o], fw[o])[1]
        if alpha == 0
            k = hs .* kern.(y, bandwidth(y, fw), pline)
            (a, b, c, e, f, i), V = means(d, [v v k hs .* (pline .> y) hs .* (y .- pline) hs])
            e == 0 && return NA, NA
            g = [(1 / b) * (c / e) * (f / i), -(a / b^2) * (c / e) * (f / i), (a / b) * (1 / e) * (f / i),
                 -(a / b) * (c / e^2) * (f / i), (a / b) * (c / e) * (1 / i), -(a / b) * (c / e) * (f / i^2)]
            return (a / b) * (c / e) * (f / i), _sq(dvar(g, V))
        end
        n1, n2 = hs .* gapn(y, pline, alpha), hs .* gapn(y, pline, alpha - 1)
        (a, b, c, e, f, i, j), V = means(d, [v v n1 n2 n1 hs .* (y .- pline) hs .* pline])
        f == 0 && return NA, NA
        u = c / f + (e / f) * (i / j)
        g = [(1 / b) * u, -(a / b^2) * u, (a / b) * (1 / f), (a / b) * ((1 / f) * (i / j)),
             -(a / b) * (c / f^2 + (e / f^2) * (i / j)), (a / b) * ((e / f) * (1 / j)), -(a / b) * ((e / f) * (i / j^2))]
        alpha * (a / b) * u, alpha * _sq(dvar(g, V))
    end
end

@loops function efgt_ineq(x, pline, alpha=0; perc=1.0, kw...)
    (; y, hs, d) = prep(x; kw...)
    fw = d.weight .* hs
    mu, P = wsum(fw, y) / ksum(fw), fgt0(y, fw, pline, alpha)
    T(e) = Table(["Analytic", "Simulated"], ["Estimate" => e], "FGT inequality elasticity (approximations)")
    P == 0 && return T([NA, NA])
    num = alpha == 0 ? (mu - pline) * dens(y, fw, pline) : alpha * (P + (mu / pline - 1) * fgt0(y, fw, pline, alpha - 1))
    T([num / P, (fgt0(y .+ (perc / 100) .* (y .- mu), fw, pline, alpha) - P) / P / (perc / 100)])
end

"concentration coefficient from squared cumulated population shares"
@loops function _agini(y::Vec, fw::Vec, rank::Vec=y)
    o = order(.-rank)
    v = csum(view(fw, o)) .^ 2
    s = ksum(i -> @inbounds((v[i] - (i == 1 ? 0.0 : v[i-1])) / v[end] * y[o[i]]), length(y))
    1 - s / (wsum(fw, y) / ksum(fw))
end

"Poverty impact and elasticity of the inequality of the components (sources: pairs name => vector)"
@loops function efgt_comp(sources, pline, alpha=0; prc=1.0, kw...)
    names, S = _split(sources)
    tot = _total(S)
    (; hs, d) = prep(tot; kw...)
    fw = d.weight .* hs
    W, K, pr, bw = ksum(fw), length(S), prc / 100, bandwidth(tot, fw)
    mu, P, I = wsum(fw, tot) / W, fgt0(tot, fw, pline, alpha), _agini(tot, fw)
    P1 = alpha == 0 ? NA : fgt0(tot, fw, pline, alpha - 1)
    fz = dens(tot, fw, pline, bw)
    g1 = alpha == 0 ? tot : gapn(tot, pline, alpha - 1)
    sh, ip, ii, el, cons, csc = Vec(), Vec(), Vec(), Vec(), 0.0, 0.0
    for x in S
        mk = wsum(fw, x) / W
        if alpha == 0
            e = _kreg(tot, x, fw, pline, bw)
            cons -= fz * e * (1 - mu / (mk * K))
            t = fz * (mk - e) * pr
        else
            cons += wsum(fw, g1, x ./ mk) / W
            t = wsum(fw, g1, (mk .- x) ./ pline) / W * pr
        end
        gk = _agini(x, fw, tot)
        csc += gk / K
        push!(sh, mk / mu)
        push!(ii, mk / mu * gk * pr)
        push!(ip, t)
        push!(el, P != 0 && ii[end] != 0 ? (t / P) / (ii[end] / I) : NA)
    end
    tt, bs = alpha == 0 ? (fz * (mu - pline) * pr, cons * pr) :
             (alpha * (P + P1 * (mu - pline) / pline) * pr, alpha * (P - P1 + mu / pline * cons / K) * pr)
    th = (I - csc) * pr
    Table([names; "Within"; "Between"], ["Income.share" => [sh; NA; NA], "Impact.ineq" => [ii; I * pr; th], "Impact.pov" => [ip; tt; bs],
          "Elasticity" => [el; P != 0 ? (tt / P) / pr : NA; P != 0 && th != 0 ? (bs / P) / (th / I) : NA]], "FGT elasticity components (sources)")
end

# ============================================================================================ progressivity and incidence
"Progressivity of a tax or transfer x, ranked by the gross income ginc"
@loops function iprog(x, ginc; index=:kakwani, typ=:tax, level=95, kw...)
    p = prep(x .+ 0 .* ginc; kw...)
    t, gi = x[p.k], ginc[p.k]
    o = order(gi)
    d2 = sub(p.d, o)
    a, b = index == :kakwani ? (typ == :tax ? (t, gi) : (gi, t)) : (gi, typ == :tax ? gi .- t : gi .+ t)
    c1, c2 = a[o], b[o]
    _grouped(p, index == :kakwani ? "Kakwani" : "Reynolds-Smolensky", level) do h
        h2 = h[o]
        fw = h2 .* d2.weight
        v1, v2 = _gini_parts(c1, h2, fw)[1], _gini_parts(c2, h2, fw)[1]
        fun_se(d2, [v1 2 .* h2 .* c1 v2 2 .* h2 .* c2], m -> m[1] / m[2] - m[3] / m[4])
    end
end

@loops function cprog(x, rank; weight=nothing, hsize=nothing, typ=:tax, appr=:tr, n=100)
    fw, p, tax = _arr(weight, length(x)) .* _arr(hsize, length(x)), linspace(0, 1, n), typ == :tax
    a, b = appr == :tr ? (tax ? (rank, x) : (x, rank)) : (tax ? rank .- x : rank .+ x, rank)
    yl = appr == :tr ? (tax ? "L_x(p) - C_t(p)" : "C_b(p) - L_x(p)") : tax ? "C_{x-t}(p) - L_x(p)" : "C_{x+b}(p) - L_x(p)"
    Curve(p, ["curve" => lorenz_ord(a, fw, rank, :rel, p) .- lorenz_ord(b, fw, rank, :rel, p)], "Percentiles (p)", yl, "Progressivity curve")
end

"quantile group 1..K of each record"
function quant_groups(rank, fw, K)
    o, W = order(rank), ksum(fw)
    out = Vector{Int}(undef, length(rank))
    out[o] = [Int(clamp(ceil(c / W * K), 1, K)) for c in csum(view(fw, o))]
    out
end

qlabels(K) = [(K == 4 ? "Quartile" : K == 5 ? "Quintile" : K == 10 ? "Decile" : "Quant.group") * "_$i" for i in 1:K]

"Benefit incidence: shares of the quantile groups of welfare in the benefit"
@loops function bian(benefit, welfare; partition=5, level=95, kw...)
    (; hs, d, k) = prep(benefit .+ 0 .* welfare; kw...)
    b, fw = benefit[k], hs .* d.weight
    g, hb = quant_groups(welfare[k], fw, partition), hs .* b
    M = [[1.0 .* (g .== i) for i in 1:partition]; [ones(length(b))]]
    _est_table([qlabels(partition); "Population"], [ratio_se(d, hb .* m, hb) for m in M], d, level, "Benefit share",
               ["Pop.share" => [wsum(fw, m) / ksum(fw) for m in M], "Mean.benefit" => [wsum(fw, b, m) / wsum(fw, m) for m in M]])
end

"Marginal benefit incidence (Lanjouw-Ravallion): regression of quantile means on regional means, weighted by population"
@loops function imbi(benefit, welfare, region; weight=nothing, hsize=nothing, partition=5, level=95)
    n, reg = length(benefit), Grp(region)
    fw, nr = _arr(weight, n) .* _arr(hsize, n), length(reg.labs)
    Y, X, W = fill(NA, nr, partition), zeros(nr), zeros(nr)
    for i in 1:nr
        k = member(reg, i)
        f, b = fw[k], benefit[k]
        W[i] = ksum(f)
        X[i] = wsum(f, b) / W[i]
        g = quant_groups(welfare[k], f, partition)
        for q in 1:partition
            m = g .== q
            any(m) && (Y[i, q] = wsum(f[m], b[m]) / ksum(f[m]))
        end
    end
    R = map(1:partition) do q
        k = isfinite.(Y[:, q])
        x, y, w = X[k], Y[k, q], W[k]
        mx, my = wsum(w, x) / ksum(w), wsum(w, y) / ksum(w)
        sxx = wsum(w, abs2.(x .- mx))
        (sxx <= 0 || length(x) < 3) && return NA, NA
        bb = wsum(w, x .- mx, y .- my) / sxx
        bb, sqrt(wsum(w, abs2.(y .- my .- bb .* (x .- mx))) / (length(x) - 2) / sxx)
    end
    t, e, s = tq(level, max(nr - 2, 1)), [r[1] for r in R], [r[2] for r in R]
    Table(qlabels(partition), ["Estimate" => e, "STE" => s, "LB" => e .- t .* s, "UB" => e .+ t .* s], "Marginal benefit incidence")
end

@loops function imean(x; level=95, kw...)
    p = prep(x; kw...)
    _grouped(h -> ratio_se(p.d, h .* p.y, h), p, "Mean", level)
end

"Population shares of the classes x"
@loops function iprop(x; level=95, values=nothing, kw...)
    s = String[string(v) for v in x]
    (; hs, d) = prep(zeros(length(s)); kw...)
    vs = values === nothing ? sort!(unique(s)) : values
    _est_table(vs, [ratio_se(d, hs .* [x == v for x in s], hs) for v in vs], d, level, "Proportion")
end

"Income shares of the quantile groups (typ :cum: cumulated)"
@loops function quinsh(x; partition=5, typ=:share, level=95, kw...)
    (; y, hs, d) = prep(x; kw...)
    g, hy = quant_groups(y, hs .* d.weight, partition), hs .* y
    R = [ratio_se(d, hy .* (typ == :cum ? g .<= i : g .== i), hy) for i in 1:partition]
    _est_table(qlabels(partition), R, d, level, typ == :cum ? "Cumulative income share" : "Income share")
end

# ============================================================================================ multidimensional
"Alkire-Foster.  dims: pairs name => vector.  The contributions of the dimensions to M0 are in extra[:contrib] (Table)."
@loops function imdpov(dims, cutoffs; k=0.5, dweight=nothing, level=95, kw...)
    names, S = _split(dims)
    dw = dweight === nothing ? ones(length(S)) : Vec(dweight)
    p = prep(_total(S); kw...)
    d, g, hs0, X, wn = p.d, p.g, p.hs, [x[p.k] for x in S], dw ./ ksum(dw)
    dep = [1.0 .* (x .< z) for (x, z) in zip(X, cutoffs)]
    gp = [max.((z .- x) ./ z, 0.0) for (x, z) in zip(X, cutoffs)]
    c0, c1, c2 = (_total([w .* v .^ e for (w, v) in zip(wn, u)]) for (u, e) in ((dep, 1), (gp, 1), (gp, 2)))
    poor = 1.0 .* (c0 .* ksum(dw) .>= k - 1e-12)
    af(hs) = [ratio_se(d, hs .* poor, hs); ratio_se(d, hs .* c0 .* poor, hs .* poor); [ratio_se(d, hs .* c .* poor, hs) for c in (c0, c1, c2)]]
    L = ["H (headcount)", "A (avg. deprivation share)", "M0 (adj. headcount)", "M1 (adj. gap)", "M2 (adj. severity)"]
    labs, R = String[], Tuple{Float64,Float64}[]
    if g !== nothing
        for s in eachindex(g)
            append!(labs, [g.labs[s] * ": " * x for x in L])
            append!(R, af(hs0 .* mask(g, s)))
        end
    end
    append!(labs, [(g === nothing ? "" : "Population: ") * x for x in L])
    t = _est_table(labs, append!(R, af(hs0)), d, level, "Alkire-Foster MDP")
    C = [pct(ratio_se(d, hs0 .* wn[j] .* dep[j] .* poor, hs0 .* c0 .* poor)) for j in eachindex(X)]
    t.extra[:contrib] = Table(names, ["Estimate" => [c[1] for c in C], "STE" => [c[2] for c in C]], "Contribution to M0 (%)")
    t
end

"Multiple overlapping deprivations (MODA)"
@loops function imoda(dims, cutoffs; level=95, kw...)
    names, S = _split(dims)
    (; hs, d, k) = prep(_total(S); kw...)
    dep, D = [x[k] .< z for (x, z) in zip(S, cutoffs)], length(S)
    n = _total(dep)
    labs = [["Deprived: " * s for s in names]; ["Exactly $j dim(s)" for j in 0:D]; ["At least $j dim(s)" for j in 1:D]; "Union (>= 1 dim)"; "Intersection (all dims)"]
    M = [dep; [n .== j for j in 0:D]; [n .>= j for j in 1:D]; [n .>= 1, n .>= D]]
    _est_table(labs, [ratio_se(d, hs .* i, hs) for i in M], d, level, "MODA overlapping deprivation")
end

"Multidimensional inequality index of Araar (2009)"
@loops function imdi(dims; lam=0.5, ishare=false, typ=:rel, kw...)
    names, X = _split(dims)
    tot, K = _total(X), length(X)
    (; hs, d, g) = prep(tot; kw...)
    fw0 = hs .* d.weight
    conc(x, fw, rank) = _agini(x, fw, rank) * (typ == :abs ? wsum(fw, x) / ksum(fw) : 1.0)
    core(fw) = [(ishare ? wsum(fw, x) / wsum(fw, tot) : 1 / K) * (lam * conc(x, fw, x) + (1 - lam) * conc(x, fw, tot)) for x in X]
    C = core(fw0)
    t = g === nothing ? Table(["Population"], ["Estimate" => [sum(C)]], "MDI") :
        Table([g.labs; "Population"], ["Estimate" => [[sum(core(fw0 .* mask(g, s))) for s in eachindex(g)]; sum(C)]], "MDI")
    t.extra[:contrib] = Table(names, ["Estimate" => 100 .* C ./ sum(C)], "Contribution to the MDI (%)")
    t
end

"Individual incomes (mean 1) from cumulated population (p) and income (L) shares: lognormal + Shorrocks-Wan adjustment"
@loops function ungroup(p, L; nobs=1000, adjust=true)
    k = isfinite.(p) .& isfinite.(L) .& (p .!= 0) .& (L .> 0)
    o = order(p[k])
    p, L = p[k][o], L[k][o]
    maximum(p) > 1.5 && (p = p ./ 100)
    maximum(L) > 1.5 && (L = L ./ 100)
    L = L ./ L[end]
    nc, w = length(p), fill(1 / nobs, nobs)
    per = [i * (1 / nobs) for i in 1:nobs]
    tm = diff([0.0; L]) ./ diff([0.0; p])
    grp, g = Vector{Int}(undef, nobs), 1
    for i in 1:nobs
        per[i] > p[g] && g < nc && (g += 1)
        grp[i] = g
    end
    s = ksum(qnorm.(p[1:end-1]) .- qnorm.(L[1:end-1])) / (nc - 1)
    y = exp.(qnorm.(per .- 0.5 / nobs) .* s)
    y ./= wsum(w, y) / ksum(w)
    if adjust
        gmean(v) = [(i = grp .== c; wsum(w[i], v[i]) / ksum(w[i])) for c in 1:nc]
        gm = gmean(y)
        a = map(y) do v
            i = searchsortedlast(gm, v)
            i == 0 ? tm[1] / gm[1] * v : i == nc ? tm[end] / gm[end] * v : tm[i] + (tm[i+1] - tm[i]) / (gm[i+1] - gm[i]) * (v - gm[i])
        end
        am = gmean(a)
        ck = [0.0; [0.5 * (maximum(a[grp .== i-1]) + minimum(a[grp .== i])) for i in 2:nc]]
        y = map(a, grp) do v, i
            tm[i] > am[i] && i < nc ? ck[i+1] - (ck[i+1] - tm[i]) / (ck[i+1] - am[i]) * (ck[i+1] - v) :
            ck[i] + (tm[i] - ck[i]) / (am[i] - ck[i]) * (v - ck[i])
        end
        y ./= wsum(w, y) / ksum(w)
    end
    y, w ./ ksum(w)
end

end # module
