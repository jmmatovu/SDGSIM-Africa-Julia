# The SDGSIM model for one year (mod.gms equation definitions and MODEL SDGSIM statement).
# Year-by-year solution ("multi-pass" in GAMS terms): lagged variables are constants from the previous year.
# Matched equation-variable pairs follow the MODEL statement; a pair is dropped when its variable is fixed; unmatched
# equations are paired with the remaining free variables (as GAMS does for MCP models).

"Store of variable levels: name => (index..., t) => value."
const LevStore = Dict{Symbol,Dict{K,Float64}}
lev(L::LevStore, n::Symbol, k::K) = get(get(L, n, Dict{K,Float64}()), k, 0.0)
function setlev!(L::LevStore, n::Symbol, k::K, v::Float64)
    d = get!(() -> Dict{K,Float64}(), L, n)
    d[k] = v
end

"Equation record."
struct EqRec
    name::Symbol
    idx::K
    f::Any                  # residual LHS - RHS (JuMP expression or number)
    mvar::Union{Nothing,Tuple{Symbol,K}}
    typ::Symbol             # :E, :G, :L
end

"Model of one year."
mutable struct YearModel
    R::Any                  # Run
    t::String
    tp::String              # previous year ("" in the first year)
    m::Model
    vars::Dict{Tuple{Symbol,K},VariableRef}
    fixcache::Dict{Tuple{Symbol,K},Union{Nothing,Float64}}
    eqs::Vector{EqRec}
end

"Current-year variable (JuMP variable or fixed value)."
function V(Y::YearModel, n::Symbol, idx::String...)
    k = idx
    key = (n, k)
    fx = get!(() -> fixval(Y.R, n, k, Y.t), Y.fixcache, key)
    fx === nothing || return fx
    get!(Y.vars, key) do
        x = @variable(Y.m, base_name = string(n, "(", join(k, ","), ")"))
        st = startval(Y.R, n, k, Y.t)
        set_start_value(x, st)
        lo, up = bounds(Y.R, n, k, Y.t)
        isfinite(lo) && set_lower_bound(x, lo)
        isfinite(up) && set_upper_bound(x, up)
        x
    end
end
"Lagged variable (level of year tp)."
VL(Y::YearModel, n::Symbol, idx::String...) = laglev(Y.R, n, idx, Y.tp)
"Level of any year (for years before the previous one)."
VT(Y::YearModel, n::Symbol, tt::String, idx::String...) = tt == Y.t ? V(Y, n, idx...) : laglev(Y.R, n, idx, tt)

isconst(x::Real) = true
isconst(x) = false

"Flat sum of terms (numbers, affine, quadratic and nonlinear JuMP expressions)."
function xsum(terms)
    aff = AffExpr(0.0)
    quad = nothing
    nl = Any[]
    for x in terms
        if x isa Real
            add_to_expression!(aff, x)
        elseif x isa VariableRef || x isa AffExpr
            add_to_expression!(aff, x)
        elseif x isa QuadExpr
            quad === nothing && (quad = QuadExpr())
            add_to_expression!(quad, x)
        else
            push!(nl, x)
        end
    end
    base = quad === nothing ? aff : (add_to_expression!(quad, aff); quad)
    if isempty(nl)
        if base isa AffExpr && isempty(base.terms)
            return base.constant
        end
        return base
    end
    isempty(base.terms) && base isa AffExpr && base.constant == 0 && return length(nl) == 1 ? nl[1] : NonlinearExpr(:+, nl...)
    NonlinearExpr(:+, base, nl...)
end
xsum(f, it) = xsum(f(x) for x in it)

"Power that keeps constants constant."
pw(x::Real, e::Real) = x^e
pw(x, e::Real) = e == 1 ? x : e == 0 ? 1.0 : x^e

function addeq!(Y::YearModel, name::Symbol, idx::K, lhs, rhs, mvar = nothing; typ = :E)
    push!(Y.eqs, EqRec(name, idx, lhs - rhs, mvar, typ))
end

"""
Build all equation instances of year t (mod.gms equation definitions, restricted to the features of the datasets).
"""
function build_equations!(Y::YearModel)
    R = Y.R; C = R.C; P = R.P
    t = Y.t; tp = Y.tp
    T0 = tp == ""
    S = C.S
    a, c, f, ins, h, hh = C.a, C.c, C.f, C.ins, C.h, C.hh
    insgov, insrow, insdng, flab, fcap = C.insgov, C.insrow, C.insdng, C.flab, C.fcap
    taximp, taxexp, taxcom, taxact, taxdir = C.taximp, C.taxexp, C.taxcom, C.taxact, C.taxdir
    cd, ce, cm, ct, inv, dstk = C.cd, C.ce, C.cm, C.ct, C.inv, C.dstk
    v(n, i...) = V(Y, n, i...)
    vl(n, i...) = VL(Y, n, i...)
    GRS(tx) = v(:GOVRECSCAL, tx)
    TDS = v(:TDOMSCAL)
    EXR = v(:EXR); CPI = v(:CPI)
    td01(x, y) = P.td01[x, y, t]
    # pre-computed price terms
    pqd(cc) = v(:PQ, cc)            # tvac = sigmac = 0 in the datasets
    ngs(x) = v(:NGOVPAYSCAL, x)
    gss(x) = v(:GOVSPNDSCAL, x)

    # ---------------- price block
    for cc in cm
        tmscal = P.tmscal[cc, t]
        addeq!(Y, :PMDEF, (cc,), v(:PM, cc),
            xsum([v(:PWM, cc) * (P.tm[cc, t] * tmscal == 0 ? 1.0 : 1 + xsum(GRS(tx) for tx in taximp) * P.tm[cc, t] * tmscal) * EXR;
                  [pqd(x) * P.icm[x, cc, t] for x in ct if P.icm[x, cc, t] != 0]]))
    end
    for cc in ce
        addeq!(Y, :PEDEF, (cc,), v(:PE, cc),
            xsum([v(:PWE, cc) * (P.te[cc, t] == 0 ? 1.0 : 1 - xsum(GRS(tx) for tx in taxexp) * P.te[cc, t]) * EXR;
                  [-pqd(x) * P.ice[x, cc, t] for x in ct if P.ice[x, cc, t] != 0]]), (:PE, (cc,)))
    end
    for cc in cd
        addeq!(Y, :PDDDEF, (cc,), v(:PDD, cc),
            xsum([v(:PDS, cc); [pqd(x) * P.icd[x, cc, t] for x in ct if P.icd[x, cc, t] != 0]]), (:PDD, (cc,)))
    end
    for cc in c
        (cc in cd || cc in cm) || continue
        tdc = xsum(td01(tx, cc) for tx in taxcom)
        tqv = v(:TQ, cc)
        addeq!(Y, :PQDEF, (cc,),
            v(:PQ, cc) * ((tqv isa Real && tqv == 0) ? 1.0 : (1 - (1 + tdc * TDS) * xsum(GRS(tx) for tx in taxcom) * tqv)) * v(:QQ, cc),
            v(:PDD, cc) * v(:QD, cc) + v(:PM, cc) * v(:QM, cc))
    end
    for cc in c
        (cc in cd || cc in ce) || continue
        addeq!(Y, :PXDEF, (cc,), v(:PX, cc) * v(:QX, cc), v(:PDS, cc) * v(:QD, cc) + v(:PE, cc) * v(:QE, cc), (:PX, (cc,)))
    end
    for aa in a
        addeq!(Y, :PADEF, (aa,), v(:PA, aa), xsum(v(:PXAC, aa, cc) * P.theta[aa, cc] for cc in c if P.theta[aa, cc] != 0))
        icas = [cc for cc in c if P.ica[cc, aa, t] != 0]
        isempty(icas) || addeq!(Y, :PINTADEF, (aa,), v(:PINTA, aa), xsum(pqd(cc) * P.ica[cc, aa, t] for cc in icas), (:PINTA, (aa,)))
        tdc = xsum(td01(tx, aa) for tx in taxact)
        addeq!(Y, :PVADEF, (aa,),
            v(:PA, aa) * (P.ta[aa, t] == 0 ? 1.0 : (1 - xsum((1 + td01(tx, aa) * TDS) * GRS(tx) for tx in taxact) * P.ta[aa, t])) * v(:QA, aa),
            v(:PVA, aa) * v(:QVA, aa) + v(:PINTA, aa) * v(:QINTA, aa), (:PVA, (aa,)))
    end
    addeq!(Y, :CPIDEF, (), CPI, xsum(C.cwts[cc, x] * pqd(cc) for cc in c for x in h if C.cwts[cc, x] != 0) / C.cpiind)
    addeq!(Y, :DPIDEF, (), v(:DPI), xsum(C.dwts[cc] * v(:PDS, cc) for cc in cd))

    # ---------------- production and trade
    for aa in a
        addeq!(Y, :LEOAGGVA, (aa,), v(:QVA, aa), P.iva[aa, t] * v(:QA, aa), (:QA, (aa,)))
        C.inta0[aa, C.tmin] != 0 && addeq!(Y, :LEOAGGINT, (aa,), v(:QINTA, aa), P.inta[aa, t] * v(:QA, aa), (:QINTA, (aa,)))
        fs = [ff for ff in f if C.delta_va[ff, aa] != 0]
        ρ = C.rho_va[aa]
        if !isempty(fs)
            inner = xsum(C.delta_va[ff, aa] * pw(v(:FPRD, ff, aa) * v(:QF, ff, aa), -ρ) for ff in fs)
            addeq!(Y, :CESVAPRD1, (aa,), v(:QVA1, aa), v(:ALPHAVA, aa) * pw(inner, -1 / ρ), (:QVA1, (aa,)))
            # FOC
            for ff in fs
                addeq!(Y, :CESVAFOC, (ff, aa), v(:WF, ff) * v(:WFDIST, ff, aa),
                    (1 - xsum(v(:SHROPSURP, fp, aa) for fp in f if fp in C.fvanotvafn)) * v(:PVA, aa) * v(:QVA, aa) *
                    pw(inner, -1) * C.delta_va[ff, aa] * pw(v(:FPRD, ff, aa), -ρ) * pw(v(:QF, ff, aa), -ρ - 1), (:QF, (ff, aa)))
            end
        else
            addeq!(Y, :CESVAPRD1, (aa,), v(:QVA1, aa), 0.0, (:QVA1, (aa,)))
        end
        adj = Any[]
        for ff in fcap
            (P.mpcapgov[ff] != 0 && P.mtfp[aa, ff] != 0) || continue
            push!(adj, (xsum(v(:QFINS, i, ff) for i in ins) - ssum(i -> P.qfins0base[i, ff, t], ins)) * P.mpk[aa, ff, t] *
                       (v(:QVA1, aa) / P.qva10[aa, t]))
        end
        addeq!(Y, :QVADEF, (aa,), v(:QVA, aa), xsum([v(:QVA1, aa); adj]), (:QVA, (aa,)))
        for ff in f
            ((ff, aa) in C.mfa && ff in C.faggtop) && addeq!(Y, :QFAGGTOPDEF, (ff, aa), v(:QFAGGTOP, ff, aa), v(:QF, ff, aa), (:QFAGGTOP, (ff, aa)))
        end
    end
    # lower level of the nest
    for aa in a, ff in f
        fps = [fp for fp in f if (fp, ff, aa) in C.mfa2]
        isempty(fps) && continue
        ρ2 = C.rho_va2[ff, aa]
        inner = xsum(C.delta_va2[fp, ff, aa] * pw(v(:FPRD, fp, aa) * v(:QF, fp, aa), -ρ2) for fp in fps)
        addeq!(Y, :CESVAPRD2, (ff, aa), v(:QF, ff, aa), C.alpha_va200[ff, aa] * pw(inner, -1 / ρ2))
        for fp in fps
            addeq!(Y, :CESVAFOC2, (fp, ff, aa), v(:WF, fp) * v(:WFDIST, fp, aa),
                v(:WF, ff) * v(:WFDIST, ff, aa) * v(:QF, ff, aa) * pw(inner, -1) * C.delta_va2[fp, ff, aa] *
                pw(v(:FPRD, fp, aa), -ρ2) * pw(v(:QF, fp, aa), -ρ2 - 1))
        end
    end
    for cc in c, aa in a
        P.ica[cc, aa, t] != 0 && addeq!(Y, :INTDEM, (cc, aa), v(:QINT, cc, aa), P.ica[cc, aa, t] * v(:QINTA, aa), (:QINT, (cc, aa)))
    end
    for aa in a, cc in c
        P.theta[aa, cc] != 0 && addeq!(Y, :COMPRDFN, (aa, cc), v(:QXAC, aa, cc), P.theta[aa, cc] * v(:QA, aa))
    end
    for cc in c
        (cc in cd || cc in ce) || continue
        as_ = [aa for aa in a if C.delta_ac[aa, cc] != 0]
        ρ = C.rho_ac[cc]
        inner = xsum(C.delta_ac[aa, cc] * pw(v(:QXAC, aa, cc), -ρ) for aa in as_)
        addeq!(Y, :OUTAGGFN, (cc,), v(:QX, cc), C.alpha_ac[cc] * pw(inner, -1 / ρ), (:QX, (cc,)))
        for aa in as_
            addeq!(Y, :OUTAGGFOC, (aa, cc), v(:PXAC, aa, cc),
                v(:PX, cc) * v(:QX, cc) * pw(inner, -1) * C.delta_ac[aa, cc] * pw(v(:QXAC, aa, cc), -ρ - 1), (:QXAC, (aa, cc)))
        end
    end
    for cc in c
        if cc in C.cecet && cc in cd
            ρt = P.rho_t[cc, t]; δt = P.delta_t[cc, t]
            addeq!(Y, :CET, (cc,), v(:QX, cc),
                P.alpha_t[cc, t] * pw(δt * pw(v(:QE, cc), ρt) + (1 - δt) * pw(v(:QD, cc), ρt), 1 / ρt))
            addeq!(Y, :ESUPPLY, (cc,), v(:QE, cc),
                v(:QD, cc) * pw((v(:PE, cc) / v(:PDS, cc)) * ((1 - δt) / δt), 1 / (ρt - 1)), (:QE, (cc,)))
        end
        if (cc in cd && !(cc in ce)) || (cc in ce && !(cc in cd)) || (cc in cd && cc in ce && !(cc in C.cecet))
            addeq!(Y, :CET2, (cc,), v(:QX, cc), v(:QD, cc) + v(:QE, cc))
        end
        if cc in cm && cc in cd
            ρq = C.rho_q[cc]; δq = P.delta_q[cc, t]
            addeq!(Y, :ARMINGTON, (cc,), v(:QQ, cc),
                P.alpha_q[cc, t] * pw(δq * pw(v(:QM, cc), -ρq) + (1 - δq) * pw(v(:QD, cc), -ρq), -1 / ρq))
            addeq!(Y, :COSTMIN, (cc,), v(:QM, cc),
                v(:QD, cc) * pw((v(:PDD, cc) / v(:PM, cc)) * (δq / (1 - δq)), 1 / (1 + ρq)), (:QM, (cc,)))
        end
        if (cc in cd && !(cc in cm)) || (cc in cm && !(cc in cd))
            addeq!(Y, :ARMINGTON2, (cc,), v(:QQ, cc), v(:QD, cc) + v(:QM, cc))
        end
    end
    for x in ct
        addeq!(Y, :QTDEM, (x,), v(:QT, x),
            xsum(P.icm[x, cp, t] * v(:QM, cp) + P.ice[x, cp, t] * v(:QE, cp) + P.icd[x, cp, t] * v(:QD, cp) for cp in c
                 if P.icm[x, cp, t] != 0 || P.ice[x, cp, t] != 0 || P.icd[x, cp, t] != 0), (:QT, (x,)))
    end

    # ---------------- institutions
    for ff in f
        srow(S, ff) == 0 && continue
        terms = Any[]
        if ff in C.fvafn || ff in C.fvanotvafn
            for aa in a
                S(ff, aa) != 0 || (ff, aa) in C.mfa || continue
                push!(terms, v(:WF, ff) * v(:WFDIST, ff, aa) * v(:QF, ff, aa))
            end
        end
        for r in insrow
            x = v(:TRNSFR, ff, r)
            x isa Real && x == 0 && continue
            push!(terms, ngs("trfacrow") * x * EXR)
        end
        addeq!(Y, :YFDEF, (ff,), v(:YF, ff), xsum(terms), (:YF, (ff,)))
    end
    shif0 = P.shif0
    for ff in f, i in ins
        shif0[i, ff, t] == 0 && continue
        if ff in C.fvafn
            addeq!(Y, :SHIFDEF, (i, ff), v(:SHIF, i, ff) * (1 + v(:SHIFADJ, i, ff)),
                v(:QFINS, i, ff) / xsum(v(:QFINS, ip, ff) for ip in ins if shif0[ip, ff, t] != 0), (:SHIF, (i, ff)))
        end
        addeq!(Y, :YIFDEF, (i, ff),
            v(:YIF, i, ff) * xsum(v(:SHIF, ip, ff) * (1 + v(:SHIFADJ, i, ff)) for ip in ins if shif0[ip, ff, t] != 0),
            v(:SHIF, i, ff) * (1 + v(:SHIFADJ, i, ff)) * (1 - P.tf[ff, t]) * v(:YF, ff))
    end
    disp(x) = (1 - v(:TINS, x)) * v(:YI, x) - v(:INSSAV, x)
    shiiterm(i, x) = i in insgov ? P.shii[i, x, t] * GRS("trgovngov") : i in insrow ? P.shii[i, x, t] * ngs("trrowngov") : P.shii[i, x, t]
    for i in ins, x in insdng
        P.shii[i, x, t] == 0 && continue
        addeq!(Y, :TRIIDEF, (i, x), v(:TRII, i, x), shiiterm(i, x) * disp(x), (:TRII, (i, x)))
    end
    govtr(x) = xsum((1 + P.govtrnsfr01[x, t] * v(:GOVTRNSFRADJ)) * (v(:TRNSFRPC, x, g) + P.govtrnsfr01[x, t] * v(:GOVTRNSFRADJ2)) for g in insgov)
    for x in insdng
        terms = Any[]
        for ff in f
            shif0[x, ff, t] != 0 && push!(terms, v(:YIF, x, ff))
        end
        for xp in insdng
            P.shii[x, xp, t] != 0 && push!(terms, v(:TRII, x, xp))
        end
        for g in insgov
            tr = v(:TRNSFR, x, g)
            (tr isa Real && tr == 0) || push!(terms, gss("trngovgov") * tr * CPI)
        end
        if x in hh
            gt = govtr(x)
            (gt isa Real && gt == 0) || push!(terms, gss("trngovgov") * gt * v(:POP, x) * CPI)
        end
        for r in insrow
            tr = v(:TRNSFR, x, r)
            (tr isa Real && tr == 0) || push!(terms, ngs("trngovrow") * tr * EXR)
            tpc = v(:TRNSFRPC, x, r)
            (x in hh && !(tpc isa Real && tpc == 0)) && push!(terms, ngs("trngovrow") * tpc * v(:POP, x) * EXR)
        end
        addeq!(Y, :YIDEF, (x,), v(:YI, x), xsum(terms), (:YI, (x,)))
        if P.tinsbar[x, t] != 0
            addeq!(Y, :TINSDEF, (x,), v(:TINS, x),
                (1 + xsum(td01(tx, x) for tx in taxdir) * TDS) * (P.tinsbar[x, t] * (1 + v(:TINSADJ) * P.tins01[x]) + v(:DTINS) * P.tins01[x]),
                (:TINS, (x,)))
        end
        if P.mps0lev[x, t] != 0
            addeq!(Y, :MPSDEF, (x,), v(:MPS, x),
                P.mpsbar[x, t] * pw((1 - v(:TINS, x)) * v(:YI, x) / v(:POP, x), P.rho_sav[x]) * (1 + v(:MPSADJ) * P.mps01[x]) + v(:DMPS) * P.mps01[x],
                (:MPS, (x,)))
            addeq!(Y, :INSSAVDEF, (x,), v(:INSSAV, x),
                P.alpha_sav[x, t] * v(:POP, x) * CPI + v(:MPS, x) * (1 - v(:TINS, x)) * v(:YI, x), (:INSSAV, (x,)))
        end
    end
    for x in h
        sh = xsum(shiiterm(i, x) for i in ins if P.shii[i, x, t] != 0)
        addeq!(Y, :EHDEF, (x,), v(:EH, x), (1 - sh) * disp(x), (:EH, (x,)))
    end
    for x in h
        cs = [cc for cc in c if C.beta_m00[cc, x] != 0]
        supern = v(:EH, x) / v(:POP, x) - xsum(pqd(cp) * C.gamma_m[cp, x] for cp in c if C.gamma_m[cp, x] != 0)
        for cc in cs
            addeq!(Y, :HMDEM, (cc, x), pqd(cc) * v(:QH, cc, x),
                v(:POP, x) * (pqd(cc) * C.gamma_m[cc, x] + P.beta_m[cc, x, t] * supern), (:QH, (cc, x)))
        end
    end
    # government
    yg = Any[]
    for x in insdng
        push!(yg, v(:TINS, x) * v(:YI, x))
    end
    for ff in f
        P.tf[ff, t] != 0 && push!(yg, P.tf[ff, t] * v(:YF, ff))
    end
    for aa in a
        P.ta[aa, t] != 0 && push!(yg, xsum((1 + td01(tx, aa) * TDS) * GRS(tx) for tx in taxact) * P.ta[aa, t] * v(:PA, aa) * v(:QA, aa))
    end
    for cc in c
        (P.tm[cc, t] != 0 && P.tmscal[cc, t] != 0) && push!(yg, xsum(GRS(tx) for tx in taximp) * P.tm[cc, t] * P.tmscal[cc, t] * v(:PWM, cc) * v(:QM, cc) * EXR)
        P.te[cc, t] != 0 && push!(yg, xsum(GRS(tx) for tx in taxexp) * P.te[cc, t] * v(:PWE, cc) * v(:QE, cc) * EXR)
        tq = v(:TQ, cc)
        (tq isa Real && tq == 0) || push!(yg, xsum((1 + td01(tx, cc) * TDS) * GRS(tx) for tx in taxcom) * tq * v(:PQ, cc) * v(:QQ, cc))
    end
    for g in insgov
        for x in insdng
            P.shii[g, x, t] != 0 && push!(yg, v(:TRII, g, x))
        end
        for ff in f
            shif0[g, ff, t] != 0 && push!(yg, v(:YIF, g, ff))
        end
        for r in insrow
            lev(R.L0, :TRNSFR, (g, r, t)) != 0 && push!(yg, v(:TRNSFR, g, r) * EXR)
        end
    end
    addeq!(Y, :YGDEF, (), v(:YG), xsum(yg), (:YG, ()))
    eg = Any[]
    for cc in c, g in insgov
        S(cc, g) != 0 && push!(eg, pqd(cc) * v(:QG, cc))
    end
    for x in C.insdnh, g in insgov
        tr = v(:TRNSFR, x, g)
        (tr isa Real && tr == 0) || push!(eg, gss("trngovgov") * tr * CPI)
    end
    let gts = [(x, govtr(x)) for x in hh]
        gts = [(x, gt) for (x, gt) in gts if !(gt isa Real && gt == 0)]
        isempty(gts) || push!(eg, gss("trngovgov") * xsum(gt * v(:POP, x) for (x, gt) in gts) * CPI)
    end
    for r in insrow, g in insgov
        tr = v(:TRNSFR, r, g)
        (tr isa Real && tr == 0) || push!(eg, gss("trrowgov") * tr * EXR)
    end
    addeq!(Y, :EGDEF, (), v(:EG), xsum(eg), (:EG, ()))
    if !T0
        for cc in c
            C.qg00[cc] != 0 || continue
            addeq!(Y, :QGDEF, (cc,), v(:QG, cc),
                (1 + P.qggrwbar[cc, t] + xsum(P.qg01[cc, cp, t] * v(:QGGRW, cp) for cp in c if P.qg01[cc, cp, t] != 0)) * vl(:QG, cc))
        end
    end
    addeq!(Y, :GSAVDEF, (), v(:GSAV), v(:YG) - v(:EG))

    # ---------------- investment
    if !T0
        for ff in C.fcapgovinf2
            addeq!(Y, :DKGOVDEF3, (ff,), xsum(v(:DKINS, g, ff) for g in insgov),
                ssum(g -> vl(:DKINS, g, ff), insgov) * (1 + P.qfggrwbar[ff, t] + v(:QFGGRW, ff)))
        end
    end
    for ff in fcap
        ivs = [iv for iv in inv if (ff, iv) in C.mfcapinv]
        isempty(ivs) && continue
        addeq!(Y, :PKDEF, (ff,), v(:PK, ff), xsum(P.capcomp[cc, ff, t] * pqd(cc) for cc in c for iv in ivs if P.capcomp[cc, ff, t] != 0), (:PK, (ff,)))
    end
    addeq!(Y, :GOVINVFUND, (), xsum(v(:PK, ff) * v(:DKINS, g, ff) for g in insgov for ff in fcap),
        v(:GSAV) - xsum(pqd(cc) * P.qdstg[cc, t] for cc in c if P.qdstg[cc, t] != 0) + v(:NDFG) + v(:NFFG) * EXR)
    addeq!(Y, :NGOVINVFUND, (), v(:INVVALDNG),
        xsum([[v(:INSSAV, x) for x in insdng]; ngs("nffngov") * v(:NFFDNG) * EXR; -v(:DRF) * EXR; -v(:NDFG);
              [-ngs("dstkngov") * pqd(cc) * P.qdstdng[cc, t] for cc in c if P.qdstdng[cc, t] != 0]]), (:INVVALDNG, ()))
    totsav = xsum(v(:INSSAV, x) for x in insdng)
    for x in insdng
        C.invval00[x] != 0 && addeq!(Y, :NGOVINVFUND2, (x,), v(:INVVAL, x), v(:INVVALDNG) * v(:INSSAV, x) / totsav, (:INVVAL, (x,)))
    end
    for i in C.insng, ff in fcap
        P.gfcfshr[ff, i, t] == 0 && continue
        addeq!(Y, :DKNGOVDEF, (i, ff), v(:PK, ff) * v(:DKINS, i, ff),
            P.gfcfshr[ff, i, t] * (v(:INVVAL, i) + ngs("fdiz") * P.fdi[i, t] * EXR))
    end
    for cc in c, iv in inv
        fs = [ff for ff in fcap if (ff, iv) in C.mfcapinv && P.capcomp[cc, ff, t] != 0]
        isempty(fs) && continue
        addeq!(Y, :INVDEMTOT, (cc, iv), v(:QINV, cc, iv), xsum(P.capcomp[cc, ff, t] * xsum(v(:DKINS, i, ff) for i in ins) for ff in fs), (:QINV, (cc, iv)))
    end

    # ---------------- system constraints and macro
    lhs = Any[]
    for cc in cm
        push!(lhs, v(:PWM, cc) * v(:QM, cc))
    end
    for r in insrow
        for ff in f
            shif0[r, ff, t] != 0 && push!(lhs, v(:YIF, r, ff) / EXR)
        end
        for x in insdng
            P.shii[r, x, t] != 0 && push!(lhs, v(:TRII, r, x) / EXR)
        end
        for g in insgov
            tr = v(:TRNSFR, r, g)
            (tr isa Real && tr == 0) || push!(lhs, gss("trrowgov") * tr)
        end
    end
    rhs = Any[]
    for cc in ce
        push!(rhs, v(:PWE, cc) * v(:QE, cc))
    end
    for r in insrow
        for g in insgov
            lev(R.L0, :TRNSFR, (g, r, t)) != 0 && push!(rhs, v(:TRNSFR, g, r))
        end
        for x in hh
            tpc = v(:TRNSFRPC, x, r)
            (tpc isa Real && tpc == 0) || push!(rhs, ngs("trngovrow") * tpc * v(:POP, x))
        end
        for ff in f
            tr = v(:TRNSFR, ff, r)
            (tr isa Real && tr == 0) || push!(rhs, ngs("trfacrow") * tr)
        end
    end
    push!(rhs, v(:FSAV)); push!(rhs, v(:WALRAS))
    addeq!(Y, :CURACCBAL, (), xsum(lhs), xsum(rhs))
    addeq!(Y, :CAPACCBAL, (), v(:FSAV),
        ngs("nffngov") * v(:NFFDNG) + v(:NFFG) + ngs("fdiz") * ssum(r -> P.fdi[r, t], insrow) - v(:DRF), (:FSAV, ()))
    for cc in c
        terms = Any[]
        for aa in a
            P.ica[cc, aa, t] != 0 && push!(terms, v(:QINT, cc, aa))
        end
        for x in h
            C.beta_m00[cc, x] != 0 && push!(terms, v(:QH, cc, x))
        end
        push!(terms, v(:QG, cc))
        for iv in inv
            any(ff -> (ff, iv) in C.mfcapinv && P.capcomp[cc, ff, t] != 0, fcap) && push!(terms, v(:QINV, cc, iv))
        end
        cc in ct && push!(terms, v(:QT, cc))
        push!(terms, P.qdstg[cc, t])
        P.qdstdng[cc, t] != 0 && push!(terms, ngs("dstkngov") * P.qdstdng[cc, t])
        addeq!(Y, :COMEQUIL, (cc,), v(:QQ, cc), xsum(terms))
    end
    for ff in C.fvafn
        addeq!(Y, :FACEQUIL, (ff,), xsum(v(:QF, ff, aa) for aa in a if (ff, aa) in C.mfa || any(fp -> (ff, fp, aa) in C.mfa2, f)),
            (1 - v(:UERAT, ff)) * xsum(v(:QFINS, i, ff) for i in ins))
        if R.fuendog[ff]
            phi(x) = P.phi_wf[ff, x]
            addeq!(Y, :WFRESDEF, (ff,), v(:WFRES, ff),
                C.wf00[ff] * pw(v(:QHPC) / C.qhpc00, phi("qhpc")) * pw(v(:PVAAVG) / C.pvaavg00, phi("pva")) *
                pw((1 - v(:UERAT, ff)) / (1 - C.uerat00[ff]), phi("erat")) * pw(v(:UERAT, ff) / C.uerat00[ff], phi("uerat")) *
                pw(CPI, phi("cpi")), (:WFRES, (ff,)))
            addeq!(Y, :WFCONST, (ff,), v(:WF, ff), v(:WFRES, ff), (:UERAT, (ff,)); typ = :G)
        end
    end
    addeq!(Y, :PVAAVGDEF, (), v(:PVAAVG), xsum(v(:PVA, aa) * v(:QVA, aa) for aa in a) / xsum(v(:QVA, aa) for aa in a), (:PVAAVG, ()))
    for (ff, aa) in C.fcapprvlowlim
        if !T0
            addeq!(Y, :QFCAPLOWLIM, (ff, aa), (1 - P.depr[ff, tp]) * vl(:QF, ff, aa), v(:QF, ff, aa), (:WFDISTCAP, (ff, aa)); typ = :L)
        end
        addeq!(Y, :WFDISTCAPDEF, (ff, aa), v(:WFDIST, ff, aa), v(:WFDISTCAP, ff, aa))
    end
    # nominal aggregates
    hcons = xsum(pqd(cc) * v(:QH, cc, x) for cc in c for x in h if C.beta_m00[cc, x] != 0)
    gcons = xsum(pqd(cc) * v(:QG, cc) for cc in c for g in insgov if S(cc, g) != 0)
    invv = xsum(pqd(cc) * v(:QINV, cc, iv) for cc in c for iv in inv if any(ff -> (ff, iv) in C.mfcapinv && P.capcomp[cc, ff, t] != 0, fcap))
    dstg = xsum(pqd(cc) * P.qdstg[cc, t] for cc in c if P.qdstg[cc, t] != 0)
    dstn = xsum(ngs("dstkngov") * pqd(cc) * P.qdstdng[cc, t] for cc in c if P.qdstdng[cc, t] != 0)
    absn = xsum([hcons, gcons, invv, dstg, dstn])
    addeq!(Y, :GDPNOMDEF, (), v(:GDPNOM),
        xsum([absn; [EXR * v(:PWE, cc) * v(:QE, cc) for cc in ce]; [-EXR * v(:PWM, cc) * v(:QM, cc) for cc in cm]]), (:GDPNOM, ()))
    addeq!(Y, :ABSNOMDEF, (), v(:ABSNOM), absn, (:ABSNOM, ()))
    # non-government payments
    dkngov_val(i) = xsum(pqd(cc) * P.capcomp[cc, ff, t] * v(:DKINS, i, ff) for ff in fcap for cc in c
                         if P.capcomp[cc, ff, t] != 0 && any(iv -> (ff, iv) in C.mfcapinv, inv))
    for x in C.acngovpay
        C.ngovpay00[x] == 0 && continue
        e = if x == "trngovrow"
            ngs("trngovrow") * EXR * xsum(v(:TRNSFRPC, y, r) * v(:POP, y) for y in hh for r in insrow)
        elseif x == "trrowngov"
            xsum(v(:TRII, r, y) for r in insrow for y in insdng if P.shii[r, y, t] != 0)
        elseif x == "trfacrow"
            ngs("trfacrow") * EXR * xsum(v(:TRNSFR, ff, r) for ff in f for r in insrow)
        elseif x == "nffngov"
            ngs("nffngov") * EXR * v(:NFFDNG)
        elseif x == "fdiz"
            ngs("fdiz") * EXR * ssum(r -> P.fdi[r, t], insrow)
        elseif x == "dkngov"
            xsum(dkngov_val(i) for i in insdng)
        elseif x == "dstkngov"
            dstn
        else
            error("NGOVPAY item $x")
        end
        addeq!(Y, :NGOVPAYDEF, (x,), v(:NGOVPAY, x), e)
        addeq!(Y, :NGOVPAYGDPDEF, (x,), v(:NGOVPAYGDP, x) * v(:GDPNOM), v(:NGOVPAY, x))
        addeq!(Y, :NGOVPAYABSDEF, (x,), v(:NGOVPAYABS, x) * v(:ABSNOM), v(:NGOVPAY, x))
    end
    if !T0
        for ff in fcap
            C.dknggdp00[ff] != 0 || continue
            val = xsum(pqd(cc) * P.capcomp[cc, ff, t] * xsum(v(:DKINS, i, ff) for i in C.insng) for cc in c if P.capcomp[cc, ff, t] != 0)
            addeq!(Y, :DKNGGDPDEF, (ff,), v(:DKNGGDP, ff) * v(:GDPNOM), val)
            addeq!(Y, :DKNGABSDEF, (ff,), v(:DKNGABS, ff) * v(:ABSNOM), val)
        end
    end
    # government spending items
    govinvval(ff) = xsum(pqd(cc) * P.capcomp[cc, ff, t] * v(:DKINS, g, ff) for g in insgov for cc in c
                         if P.capcomp[cc, ff, t] != 0 && any(iv -> (ff, iv) in C.mfcapinv, inv))
    for x in C.acgovspnd
        C.govspnd00[x] == 0 && continue
        terms = Any[]
        if (x, x) in C.macgovdem && x in c
            push!(terms, pqd(x) * v(:QG, x))
        end
        if (x, x) in C.macgovdem && x in fcap
            push!(terms, govinvval(x))
        end
        if x == "trngovgov"
            push!(terms, gss("trngovgov") * (xsum(v(:TRNSFR, y, g) for y in C.insdnh for g in insgov) * CPI +
                                             xsum(v(:TRNSFRPC, y, g) * v(:POP, y) for y in hh for g in insgov) * CPI))
        elseif x == "trrowgov"
            push!(terms, gss("trrowgov") * xsum(v(:TRNSFR, r, g) for r in insrow for g in insgov) * EXR)
        elseif x == "qgz"
            push!(terms, gcons)
        elseif x == "dkgovz"
            push!(terms, xsum(govinvval(ff) for ff in fcap))
        end
        addeq!(Y, :GOVSPNDDEF, (x,), v(:GOVSPND, x), xsum(terms))
        if !T0
            addeq!(Y, :GOVSPNDGDPDEF, (x,), v(:GOVSPNDGDP, x) * v(:GDPNOM), v(:GOVSPND, x))
            addeq!(Y, :GOVSPNDABSDEF, (x,), v(:GOVSPNDABS, x) * v(:ABSNOM), v(:GOVSPND, x))
        end
    end
    # government receipts
    taxdirinc = xsum(v(:TINS, x) * v(:YI, x) for x in insdng)
    for x in C.acgovrec
        C.govrec00[x] == 0 && continue
        terms = Any[]
        if x == "trgovrow"
            push!(terms, xsum(v(:TRNSFR, g, r) * EXR for g in insgov for r in insrow))
        elseif x == "trgovngov"
            push!(terms, xsum(v(:TRII, g, y) for g in insgov for y in insdng if P.shii[g, y, t] != 0))
        elseif x == "ndfgov"
            push!(terms, v(:NDFG) * CPI)
        elseif x == "nffgov"
            push!(terms, v(:NFFG) * EXR)
        end
        isdir = x in taxdir; isdom = x == "tax-dom"
        (isdir || isdom) && push!(terms, taxdirinc)
        isdir && push!(terms, xsum(P.tf[ff, t] * v(:YF, ff) for ff in f if P.tf[ff, t] != 0))
        if x in taximp
            push!(terms, xsum(GRS(tx) * P.tm[cc, t] * P.tmscal[cc, t] * v(:PWM, cc) * v(:QM, cc) * EXR for tx in taximp for cc in c
                              if P.tm[cc, t] != 0 && P.tmscal[cc, t] != 0))
        end
        if x in taxexp
            push!(terms, xsum(GRS(tx) * P.te[cc, t] * v(:PWE, cc) * v(:QE, cc) * EXR for tx in taxexp for cc in c if P.te[cc, t] != 0))
        end
        if x in taxact || isdom
            push!(terms, xsum((1 + td01(tx, aa) * TDS) * GRS(tx) * P.ta[aa, t] * v(:PA, aa) * v(:QA, aa) for tx in taxact for aa in a if P.ta[aa, t] != 0))
        end
        if x in taxcom || isdom
            push!(terms, xsum((1 + td01(tx, cc) * TDS) * GRS(tx) * v(:TQ, cc) * v(:PQ, cc) * v(:QQ, cc) for tx in taxcom for cc in c
                              if !(v(:TQ, cc) isa Real && v(:TQ, cc) == 0)))
        end
        addeq!(Y, :GOVRECDEF, (x,), v(:GOVREC, x), xsum(terms))
        P.govrecgdp0lev[x, t] != 0 && addeq!(Y, :GOVRECGDPDEF, (x,), v(:GOVRECGDP, x) * v(:GDPNOM), v(:GOVREC, x))
        P.govrecabs0lev[x, t] != 0 && addeq!(Y, :GOVRECABSDEF, (x,), v(:GOVRECABS, x) * v(:ABSNOM), v(:GOVREC, x))
    end
    if !T0
        den = xsum(v(:PVA, ap) * v(:QVA, ap) for ap in a)
        for aa in a
            addeq!(Y, :GDPNOMASHRDEF, (aa,), v(:GDPNOMASHR, aa), v(:PVA, aa) * v(:QVA, aa) / den)
        end
    end

    # ---------------- between-period: stocks
    if !T0
        for x in hh
            addeq!(Y, :POPDEF, (x,), v(:POP, x),
                v(:POPSCAL) * vl(:POP, x) * xsum(v(:QFINS, x, ff) for ff in flab) / ssum(ff -> vl(:QFINS, x, ff), flab))
        end
        addeq!(Y, :POPCONST, (), v(:POP, "total"), xsum(v(:POP, x) for x in hh))
        for x in hh, ff in C.fexog
            (ff in flab || P.qfpc[x, ff, t] == 0) && continue
            addeq!(Y, :QFEXOGDEF, (x, ff), v(:QFINS, x, ff), v(:QFSCAL, ff) * v(:POP, x) * P.qfpc[x, ff, t])
        end
    end
    for ff in C.fexog
        ff in flab && continue
        addeq!(Y, :QFEXOGCONST, (ff,), P.qfhhtot[ff, t], xsum(v(:QFINS, x, ff) for x in hh))
    end
    if !T0
        for i in ins, ff in fcap
            P.qfins0lev[i, ff, t] == 0 && continue
            addeq!(Y, :QFCAPDEF, (i, ff), v(:QFINS, i, ff), vl(:QFCAPRED, i, ff) + vl(:DKINS, i, ff) + P.qfinsadj[i, ff, tp])
            if i in C.insnh
                addeq!(Y, :QFCAPREDDEF, (i, ff), v(:QFCAPRED, i, ff), (1 - P.depr[ff, t]) * v(:QFINS, i, ff))
            else
                addeq!(Y, :QFCAPREDDEF, (i, ff), v(:QFCAPRED, i, ff),
                    v(:QFSCAL, ff) * (1 - P.depr[ff, t]) * v(:QFINS, i, ff) * v(:POP, i) / vl(:POP, i))
            end
        end
        for ff in fcap
            any(x -> P.qfins0lev[x, ff, t] != 0, hh) || continue
            addeq!(Y, :QFCAPCONST, (ff,), xsum(v(:QFCAPRED, x, ff) for x in hh), (1 - P.depr[ff, t]) * xsum(v(:QFINS, x, ff) for x in hh))
        end
    end
    # ---------------- TFP
    gdpreal = xsum([[C.pq00[cc] * v(:QH, cc, x) for cc in c for x in h if C.beta_m00[cc, x] != 0];
                    [C.pq00[cc] * v(:QG, cc) for cc in c for g in insgov if S(cc, g) != 0];
                    [C.pq00[cc] * v(:QINV, cc, iv) for cc in c for iv in inv if any(ff -> (ff, iv) in C.mfcapinv && P.capcomp[cc, ff, t] != 0, fcap)];
                    [C.pq00[cc] * P.qdstg[cc, t] for cc in c if P.qdstg[cc, t] != 0];
                    [ngs("dstkngov") * C.pq00[cc] * P.qdstdng[cc, t] for cc in c if P.qdstdng[cc, t] != 0];
                    [C.exr00 * C.pwe00[cc] * v(:QE, cc) for cc in ce];
                    [-C.exr00 * C.pwm00[cc] * v(:QM, cc) for cc in cm]])
    addeq!(Y, :GDPREALDEF, (), v(:GDPREAL), gdpreal, (:GDPREAL, ()))
    addeq!(Y, :TRDGDPDEF, (), v(:TRDGDP) * v(:GDPREAL),
        xsum([[C.exr00 * C.pwe00[cc] * v(:QE, cc) for cc in ce]; [C.exr00 * C.pwm00[cc] * v(:QM, cc) for cc in cm]]), (:TRDGDP, ()))
    for aa in a
        C.trdgdpa00[aa] == 0 && continue
        addeq!(Y, :TRDGDPADEF, (aa,), v(:TRDGDPA, aa) * C.pva00[aa] * v(:QVA, aa),
            xsum([[C.exr00 * C.pwe00[cc] * v(:QE, cc) for cc in ce if P.theta[aa, cc] != 0];
                  [C.exr00 * C.pwm00[cc] * v(:QM, cc) for cc in cm if P.theta[aa, cc] != 0]]), (:TRDGDPA, (aa,)))
    end
    if !T0
        wnow = xsum(P.tfptrdwt[t, t2] * VT(Y, :TRDGDP, t2) for t2 in C.t if P.tfptrdwt[t, t2] != 0)
        wlag = ssum(t2 -> P.tfptrdwt[tp, t2] * laglev(R, :TRDGDP, (), t2), [x for x in C.t if P.tfptrdwt[tp, x] != 0])
        for aa in a
            el = P.tfpelas[aa, "trdgdp", t]
            el2 = P.tfpelas[aa, "trdgdpa", t]
            ex = vl(:ALPHAVA, aa) * (v(:ALPHAVA2, aa) / vl(:ALPHAVA2, aa)) * pw(wnow / wlag, el)
            if el2 != 0
                wa = xsum(P.tfptrdwt[t, t2] * VT(Y, :TRDGDPA, t2, aa) for t2 in C.t if P.tfptrdwt[t, t2] != 0)
                wal = ssum(t2 -> P.tfptrdwt[tp, t2] * laglev(R, :TRDGDPA, (aa,), t2), [x for x in C.t if P.tfptrdwt[tp, x] != 0])
                ex = ex * pw(wa / wal, el2)
            end
            addeq!(Y, :ALPHAVADEF, (aa,), v(:ALPHAVA, aa), ex, (:ALPHAVA, (aa,)))
            addeq!(Y, :ALPHAVA2DEF, (aa,), v(:ALPHAVA2, aa),
                vl(:ALPHAVA2, aa) * (1 + v(:CALTFPGT) * v(:TFP01, aa) + P.alphavag[aa, t]), (:ALPHAVA2, (aa,)))
        end
    end
    # factor productivity (only with fpelas data)
    for ff in f, aa in a
        (C.delta_va[ff, aa] != 0 || any(fp -> C.delta_va2[ff, fp, aa] != 0, f)) || continue
        haskey(R.fpelasfa, (ff, aa)) || continue
        ex = Any[P.fprdbar[ff, aa, t]]
        for (s, e) in R.fpelasfa[(ff, aa)]
            (s in C.sdg && C.sdgval00[s] != 0 && P.fpelas[ff, aa, s, t] != 0) || continue
            push!(ex, pw(v(:SDGVAL, s) / C.sdgval00[s], P.fpelas[ff, aa, s, t]))
        end
        addeq!(Y, :FPRDDEF, (ff, aa), v(:FPRD, ff, aa), prod(ex), (:FPRD, (ff, aa)))
    end
    addeq!(Y, :GDPREALFCDEF, (), v(:GDPREALFC), xsum(C.pva00[aa] * v(:QVA, aa) for aa in a))

    # ---------------- human development: education, SDGs
    C.sdgmodel && build_sdg_equations!(Y)
    Y
end

function build_sdg_equations!(Y::YearModel)
    R = Y.R; C = R.C; P = R.P
    t = Y.t; tp = Y.tp; T0 = tp == ""
    v(n, i...) = V(Y, n, i...)
    vl(n, i...) = VL(Y, n, i...)
    c, cedu, grd = C.c, C.cedu, C.grd
    for (x, g) in C.mchdins
        cs = [cc for cc in c if (x, cc) in C.mchdc]
        if g == "govagg"
            addeq!(Y, :QHDDEF, (x, g), v(:QHD, x, g), xsum(v(:QG, cc) for cc in cs), (:QHD, (x, g)))
        else
            addeq!(Y, :QHDDEF, (x, g), v(:QHD, x, g), xsum(v(:QQ, cc) - v(:QG, cc) for cc in cs), (:QHD, (x, g)))
        end
    end
    for x in C.chd
        addeq!(Y, :QHDAGGDEF, (x,), v(:QHDAGG, x), xsum(v(:QHD, x, g) for g in ("govagg", "ngovagg") if (x, g) in C.mchdins), (:QHDAGG, (x,)))
    end
    popt = v(:POP, "total")
    if !T0 && !isempty(C.mflabc)
        for cc in cedu
            addeq!(Y, :EDUQUALDEF, (cc,), v(:EDUQUAL, cc),
                (v(:QHDAGG, cc) / C.qhdagg00[cc]) / (xsum(v(:QENR, cc, g) for g in grd if (cc, g) in C.mcedugrd) / C.qenr00[cc]))
        end
    end
    hcons00 = xsum(C.pq00[cc] * v(:QH, cc, x) for cc in c for x in C.hh if C.beta_m00[cc, x] != 0)
    addeq!(Y, :QHPCDEF, (), v(:QHPC), hcons00 / popt, (:QHPC, ()))
    gne = xsum([[C.pq00[cc] * v(:QH, cc, x) for cc in c for x in C.h if C.beta_m00[cc, x] != 0];
                [C.pq00[cc] * v(:QG, cc) for cc in c for g in C.insgov if C.S(cc, g) != 0];
                [C.pq00[cc] * v(:QINV, cc, iv) for cc in c for iv in C.inv if any(ff -> (ff, iv) in C.mfcapinv && P.capcomp[cc, ff, t] != 0, C.fcap)];
                [C.pq00[cc] * P.qdstg[cc, t] for cc in c if P.qdstg[cc, t] != 0];
                [V(Y, :NGOVPAYSCAL, "dstkngov") * C.pq00[cc] * P.qdstdng[cc, t] for cc in c if P.qdstdng[cc, t] != 0]])
    addeq!(Y, :GNEPCDEF, (), v(:GNEPC), gne / popt, (:GNEPC, ()))
    ageg1 = v(:POP, "ageg1")
    if !T0
        for (cc, g) in C.mcedugrd
            terms = Any[]
            ismin = (cc, g) in C.mcedugrdmin
            if ismin && cc in C.cedup1
                push!(terms, v(:SHREDU, "neting1", cc) * ageg1)
            end
            if ismin
                for cp in cedu
                    P.grdcont01[cc, cp] == 0 && continue
                    gmax = [gp for gp in grd if (cp, gp) in C.mcedugrdmax]
                    push!(terms, vl(:SHREDU, "grdcont", cc) * P.grdcont01[cc, cp] * vl(:SHREDU, "prom", cp) * ssum(gp -> vl(:QENR, cp, gp), gmax))
                end
            end
            if ismin && cc in C.cedup1 && P.shrneting1lag[tp] != 0
                push!(terms, P.shrneting1lag[tp] * (v(:SHREDU, "neting1", cc) / laglev(R, :SHREDU, ("neting1", cc), C.tmin)) *
                             (1 - vl(:SHREDU, "neting1", cc)) * vl(:POP, "ageg1"))
            end
            push!(terms, P.qenrnewoth[cc, g, t])
            if ismin && cc in C.cedup1 && P.shrgrsing1[cc, g, t] != 0
                push!(terms, (P.shrgrsing1[cc, g, t] - v(:SHREDU, "neting1", cc)) * ageg1)
            end
            push!(terms, vl(:SHREDU, "rep", cc) * vl(:QENR, cc, g))
            for gp in grd
                (g, gp) in C.mgrdgrd2 || continue
                push!(terms, vl(:SHREDU, "prom", cc) * vl(:QENR, cc, gp))
            end
            addeq!(Y, :QENRDEF, (cc, g), v(:QENR, cc, g), xsum(terms))
        end
    end
    for b in C.behavlog, cc in cedu
        P.shredu0lev[b, cc, t] == 0 && continue
        addeq!(Y, :EDUCLOGIST, (b, cc), v(:SHREDU, b, cc),
            C.ext_edu[b, cc] + C.alpha_edu[b, cc] / (1 + exp(C.gamma_edu[b, cc] + C.beta_edu[b, cc] * v(:ZEDU, b, cc))))
        fac = Any[C.alpha_educe[b, cc]]
        ph(x) = P.phi_edu[b, cc, x]
        ph("edu-qual") != 0 && push!(fac, pw(v(:EDUQUAL, cc), ph("edu-qual")))
        if ph("wage-prem") != 0
            for k in C.mwageprem
                k[1] == cc || continue
                push!(fac, pw((v(:WF, k[2]) / C.wf00[k[2]]) / (v(:WF, k[3]) / C.wf00[k[3]]), ph("wage-prem")))
            end
        end
        for s in C.sdg
            ph(s) != 0 && push!(fac, pw(v(:SDGVAL, s) / C.sdgval00[s], ph(s)))
        end
        for ff in C.fcapgovinf2
            ph(ff) != 0 && push!(fac, pw(xsum(v(:QFINS, i, ff) for i in C.ins) / ssum(i -> C.qfins00[i, ff], C.ins), ph(ff)))
        end
        ph("qhpc") != 0 && push!(fac, pw(v(:QHPC) / C.qhpc00, ph("qhpc")))
        ph("gnepc") != 0 && push!(fac, pw(v(:GNEPC) / C.gnepc00, ph("gnepc")))
        addeq!(Y, :EDUCCE, (b, cc), v(:ZEDU, b, cc), prod(fac), (:ZEDU, (b, cc)))
    end
    for (b, cc) in C.mbehavresc
        logs = [l for l in C.behavlog if (b, l) in C.mbehavres]
        den = ssum(bp -> (b, bp) in C.mbehavres2 ? P.shredu0lev[bp, cc, t] : 0.0, C.behav)
        addeq!(Y, :EDUCRESID, (b, cc), v(:SHREDU, b, cc),
            (1 - xsum(v(:SHREDU, l, cc) for l in logs)) * P.shredu0lev[b, cc, t] / den)
    end
    flab = C.flab
    if !T0
        agelab = v(:POP, "agelab")
        addeq!(Y, :LABPARTRATDEF, (), v(:LABPARTRAT) * (agelab - xsum(v(:QENR, k[1], k[2]) for k in C.mcedugrdlab)),
            xsum(v(:QFINS, i, ff) for i in C.ins for ff in flab if P.shif0[i, ff, t] != 0))
        agelabent = v(:POP, "agelabent")
        for ff in flab, i in C.ins
            (P.shif0[i, ff, t] != 0 && !(ff in C.fexog) && !isempty(C.mflabc)) || continue
            tot = ssum(ip -> P.shif0[ip, ff, t], C.ins)
            stk = (1 - P.depr[ff, tp] * v(:QFLABADJ)) * ssum(ip -> P.shif0[ip, ff, tp] != 0 ? vl(:QFINS, ip, ff) : 0.0, C.ins)
            terms = Any[stk]
            for cc in c
                (ff, cc) in C.mflabc || continue
                gmax = [g for g in grd if (cc, g) in C.mcedugrdmax]
                if !(cc in C.cedut)
                    for cp in cedu
                        P.demot01[cc, cp] == 0 && continue
                        push!(terms, P.demot01[cc, cp] * P.shrlabent[cc, t] * vl(:SHREDU, "grdexit", cp) *
                                     ssum(g -> vl(:SHREDU, "prom", cc) * vl(:QENR, cc, g), gmax))
                    end
                else
                    push!(terms, P.shrlabent[cc, t] * ssum(g -> vl(:SHREDU, "prom", cc) * vl(:QENR, cc, g), gmax))
                end
                for cp in cedu
                    P.demot01[cc, cp] == 0 && continue
                    glab = [g for g in grd if (cp, g) in C.mcedugrdlab]
                    push!(terms, P.demot01[cc, cp] * P.shrlabent[cp, t] * ssum(g -> vl(:SHREDU, "dropout", cp) * vl(:QENR, cp, g), glab))
                end
            end
            if P.shrlabent2[ff, t] != 0
                push!(terms, P.shrlabent2[ff, t] * (agelabent - xsum(v(:QENR, k[1], k[2]) for k in C.mcedugrdlabent)))
            end
            addeq!(Y, :QFLABDEF, (i, ff), v(:QFINS, i, ff) * tot, P.shif0[i, ff, t] * xsum(terms))
        end
    end
    for s in C.sdgstd
        addeq!(Y, :SDGSTDLOGIST, (s,), v(:SDGVAL, s),
            C.ext_sdg[s] + C.alpha_sdg[s] / (1 + exp(C.gamma_sdg[s] + C.beta_sdg[s] * v(:ZSDG, s))))
        fac = Any[C.alpha_sdgce[s]]
        ph(x) = P.phi_sdg[s, x]
        cond = any(cs -> ph(cs) != 0 && any(cc -> (cs, cc) in C.mchdc, c), C.csdg)
        for cs in C.csdg
            ph(cs) == 0 && continue
            cs2 = [cc for cc in c if (cs, cc) in C.mchdc]
            if cond
                num = xsum(v(:QHDAGG, cc) for cc in cs2 if cc in C.chd) / v(:POP, "total")
                den = ssum(cc -> C.qhdagg00[cc] / (C.pop00["total"] * (1 + P.popadj[cc, t])), cs2)
                push!(fac, pw(num / den, ph(cs)))
            end
        end
        for ff in C.fcapgovinf2
            ph(ff) != 0 && push!(fac, pw(xsum(v(:QFINS, i, ff) for i in C.ins) / ssum(i -> C.qfins00[i, ff], C.ins), ph(ff)))
        end
        for sp in C.sdg
            ph(sp) != 0 && push!(fac, pw(v(:SDGVAL, sp) / C.sdgval00[sp], ph(sp)))
        end
        ph("qhpc") != 0 && push!(fac, pw(v(:QHPC) / C.qhpc00, ph("qhpc")))
        ph("gnepc") != 0 && push!(fac, pw(v(:GNEPC) / C.gnepc00, ph("gnepc")))
        addeq!(Y, :SDGSTDCE, (s,), v(:ZSDG, s), prod(fac), (:ZSDG, (s,)))
    end
end
