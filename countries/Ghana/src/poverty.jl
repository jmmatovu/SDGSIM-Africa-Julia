# Poverty and inequality: lognormal approach of reppov.gms (povmodule approach 2: povcalib.inc + lognorm.inc).
# For each household group the base-year per-capita welfare (household consumption, welfareindex 1) is lognormal
# with sigma from the Gini coefficient; the poverty line reproduces the base poverty rate; a synthetic survey of
# numobs observations (quantile means) is scaled by the simulated growth of per-capita welfare of the group.

"Standard normal CDF (GAMS ERRORF)."
Phi(x) = 0.5 * erfc_(-x / sqrt(2))
"Inverse standard normal CDF (bisection on Phi; accurate to 1e-12)."
function Phiinv(p)
    lo, hi = -40.0, 40.0
    for _ in 1:200
        m = 0.5 * (lo + hi)
        Phi(m) < p ? (lo = m) : (hi = m)
        hi - lo < 1e-13 && break
    end
    0.5 * (lo + hi)
end
# complementary error function (W. J. Cody rational approximations via SpecialFunctions-free implementation)
function erfc_(x::Float64)
    # use the relation with the incomplete gamma: high-accuracy continued fraction / series
    ax = abs(x)
    if ax < 0.5
        # series for erf
        s = 0.0; term = ax; n = 0
        while true
            t = term / (2n + 1)
            s += t
            abs(t) < 1e-17 * abs(s) && break
            n += 1
            term *= -ax^2 / n
            n > 200 && break
        end
        e = 2 / sqrt(pi) * s
        r = 1 - e
    else
        # continued fraction (Lentz) for erfc
        tiny = 1e-300
        f = tiny; C = f; D = 0.0
        # erfc(x) = exp(-x^2)/sqrt(pi) * 1/(x + 1/2/(x + 1/(x + 3/2/(x + ...))))
        b0 = ax
        f = b0; C = b0; D = 0.0
        for n in 1:500
            an = n / 2
            D = ax + an * D; D = D == 0 ? tiny : D; D = 1 / D
            C = ax + an / C; C = C == 0 ? tiny : C
            delta = C * D
            f *= delta
            abs(delta - 1) < 1e-16 && break
        end
        r = exp(-ax^2) / sqrt(pi) / f
    end
    x >= 0 ? r : 2 - r
end

"Poverty module calibration (base year) for a run: returns a NamedTuple or nothing if no poverty data."
function poverty_calib(C::NS, L::LevStore)
    pd = C.povdata
    isempty(pd) && return nothing
    approach = C.povmodule["approach"]
    approach == 0 && (approach = 2)
    hpov = [x for x in C.hh if pd[x, "p0"] != 0]
    isempty(hpov) && return nothing
    tb = C.tmin
    if !isempty(C.tpovdata)
        tb = first(C.tpovdata)
    end
    tb in C.t || (tb = C.tmin)
    slab = C.scaling0["qlab"]
    wx(h, t) = lev(L, :EH, (h, t))
    pop(h, t) = lev(L, :POP, (h, t))
    out = Dict{String,Any}()
    for h in hpov
        gini = pd[h, "gini"]
        σ = pd[h, "stddev"]
        gini != 0 && (σ = sqrt(2) * Phiinv((gini + 1) / 2))
        σ == 0 && (σ = 0.9)
        wpc = wx(h, tb) / pop(h, tb)
        μ = log(wpc) - 0.5σ^2
        z = exp(μ + σ * Phiinv(pd[h, "p0"]))
        N = Int(pd[h, "numobs"] == 0 ? 1000 : pd[h, "numobs"])
        lims = [Phiinv(k / N) for k in 1:N-1]           # YSNLIM
        wobs = zeros(N)
        for k in 1:N
            num = (k == N ? 1.0 : Phi(lims[k] - σ)) - (k == 1 ? 0.0 : Phi(lims[k-1] - σ))
            den = 1 / N
            wobs[k] = wpc * num / den
        end
        wobs .*= wpc / (sum(wobs) / N)
        out[h] = (σ = σ, μ = μ, z = z, w = wobs, wpc0 = wpc, pop0 = pop(h, tb) / slab)
    end
    hpc = first(isempty(C.hpovcpi) ? [first(C.hh)] : collect(C.hpovcpi))
    (groups = out, tb = tb, hpovcpi = hpc, Lbase = L)
end

"Household CPI (reploop.inc cpihx) of household h in year t."
cpih(C::NS, L::LevStore, h, t) = ssum(cc -> (C.S(cc, h) / ssum(cp -> C.S(cp, h), C.c)) * lev(L, :PQ, (cc, t)), C.c)

"Poverty indicators of a run: Vector of (household, year, indicator, value)."
function poverty_indicators(C::NS, L::LevStore, PC, years)
    rows = Tuple{String,Int,String,Float64}[]
    PC === nothing && return rows
    slab = C.scaling0["qlab"]
    for t in years
        cpiratio = cpih(C, L, PC.hpovcpi, t) / cpih(C, PC.Lbase, PC.hpovcpi, PC.tb)
        allw = Float64[]; allp = Float64[]
        p0tot = 0.0; p1tot = 0.0; poptot = 0.0
        for (h, g) in PC.groups
            wpc = lev(L, :EH, (h, t)) / lev(L, :POP, (h, t))
            w = g.w .* (wpc / g.wpc0)
            popt = lev(L, :POP, (h, t)) / slab
            pw_ = fill(popt / length(w), length(w))
            z = g.z * cpiratio
            poor = w .< z
            p0 = sum(pw_[poor]) / popt
            p1 = sum(pw_[poor] .* (1 .- w[poor] ./ z)) / popt
            gini = _gini(w, pw_)
            push!(rows, (h, parse(Int, t), "p0", 100p0))
            push!(rows, (h, parse(Int, t), "p1", 100p1))
            push!(rows, (h, parse(Int, t), "gini", gini))
            push!(rows, (h, parse(Int, t), "consumption_pc", wpc / cpiratio))
            append!(allw, w); append!(allp, pw_)
            p0tot += p0 * popt; p1tot += p1 * popt; poptot += popt
        end
        push!(rows, ("total", parse(Int, t), "p0", 100p0tot / poptot))
        push!(rows, ("total", parse(Int, t), "p1", 100p1tot / poptot))
        push!(rows, ("total", parse(Int, t), "gini", _gini(allw, allp)))
    end
    rows
end

"Gini coefficient of weighted observations (reppov.gms ginirep)."
function _gini(w, p)
    o = sortperm(w)
    w = w[o]; p = p[o]
    P = sum(p); m = sum(w .* p) / P
    # sum_i sum_j p_i p_j |w_i - w_j| / (2 P^2 m) computed in O(n log n)
    cp = cumsum(p); cwp = cumsum(w .* p)
    s = 0.0
    for i in eachindex(w)
        below = i > 1 ? (w[i] * cp[i-1] - cwp[i-1]) : 0.0
        s += p[i] * below
    end
    2s / (2 * P^2 * m)
end
