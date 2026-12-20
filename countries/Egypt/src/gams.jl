# GAMS-like helpers: sparse parameters (missing = 0, assigning 0 deletes the record, EPS kept as
# a non-zero record), ordered sets and a name space with property access.

const K = Tuple{Vararg{String}}
"GAMS EPS: zero in arithmetic, non-zero in \$-conditions."
const EPS = nextfloat(0.0)

"Sparse GAMS parameter."
struct Par
    d::Dict{K,Float64}
end
Par() = Par(Dict{K,Float64}())
Base.getindex(p::Par, k::String...) = get(p.d, k, 0.0)
function Base.setindex!(p::Par, v::Real, k::String...)
    if v == 0
        delete!(p.d, k)
    else
        p.d[k] = Float64(v)
    end
    v
end
Base.haskey(p::Par, k::String...) = haskey(p.d, k)
Base.length(p::Par) = length(p.d)
Base.isempty(p::Par) = isempty(p.d)
Base.keys(p::Par) = keys(p.d)
Base.pairs(p::Par) = pairs(p.d)
Base.copy(p::Par) = Par(copy(p.d))
Base.iterate(p::Par, s...) = iterate(p.d, s...)
nz(x::Real) = x != 0
"sum of all records"
total(p::Par) = isempty(p.d) ? 0.0 : sum(values(p.d))
"records whose key matches the pattern (nothing = wildcard)"
function recs(p::Par, pat...)
    out = Pair{K,Float64}[]
    for (k, v) in p.d
        ok = true
        for (i, x) in enumerate(pat)
            x === nothing && continue
            if k[i] != x
                ok = false
                break
            end
        end
        ok && push!(out, k => v)
    end
    out
end
"delete all records matching pattern"
function clear!(p::Par, pat...)
    for (k, _) in recs(p, pat...)
        delete!(p.d, k)
    end
    p
end

"Ordered GAMS set (one-dimensional)."
struct GSet
    els::Vector{String}
    mem::Set{String}
end
GSet(v::AbstractVector) = (u = unique(String.(v)); GSet(u, Set(u)))
GSet() = GSet(String[], Set{String}())
Base.in(x::AbstractString, s::GSet) = x in s.mem
Base.iterate(s::GSet, i...) = iterate(s.els, i...)
Base.length(s::GSet) = length(s.els)
Base.isempty(s::GSet) = isempty(s.els)
Base.getindex(s::GSet, i::Int) = s.els[i]
Base.first(s::GSet) = first(s.els)
Base.last(s::GSet) = last(s.els)
Base.collect(s::GSet) = copy(s.els)
Base.eltype(::Type{GSet}) = String
Base.show(io::IO, s::GSet) = print(io, "GSet(", join(s.els, ","), ")")
"set from a predicate over a parent set (keeps parent order)"
sub(parent, f) = GSet([x for x in parent if f(x)])
ord(s::GSet, x) = (i = findfirst(==(x), s.els); i === nothing ? 0 : i)
union_set(a::GSet, b) = GSet(vcat(a.els, [x for x in b if !(x in a)]))
minus(a::GSet, b) = GSet([x for x in a if !(x in b)])
inter(a::GSet, b) = GSet([x for x in a if x in b])

"Name space with property access: N.x (creates an empty Par on first access of an unknown name)."
struct NS
    d::Dict{Symbol,Any}
end
NS() = NS(Dict{Symbol,Any}())
function Base.getproperty(n::NS, s::Symbol)
    d = getfield(n, :d)
    haskey(d, s) && return d[s]
    p = Par()
    d[s] = p
    p
end
Base.setproperty!(n::NS, s::Symbol, v) = (getfield(n, :d)[s] = v)
Base.haskey(n::NS, s::Symbol) = haskey(getfield(n, :d), s)
Base.propertynames(n::NS) = collect(keys(getfield(n, :d)))

"sum over an iterator; 0.0 if empty"
ssum(f, it) = (s = 0.0; for x in it; s += f(x); end; s)
"product over an iterator; 1.0 if empty"
sprod(f, it) = (s = 1.0; for x in it; s *= f(x); end; s)
smax(f, it, d = -Inf) = (s = d; for x in it; s = max(s, f(x)); end; s)
