# Run state, simulation parameters (par-defn-sim.inc), level parameters X0 (fixed values / initial values,
# var-init-0.inc and the X0 parameters of mod.gms), and the closure: which variables are fixed in year t and at
# which value (net effect of the .FX/.LO/.UP statements of mod.gms, macclos.inc, facclos.inc, par-defn-sim.inc).

"A model run (one simulation: calibration with fixed GDP, base with fixed TFP, or a scenario)."
mutable struct Run
    C::NS
    P::NS                     # simulation parameters
    L0::LevStore              # level parameters X0 (base path)
    L::LevStore               # solution levels of this run
    gdpfix::Bool              # GDPREALFC fixed at the gdpgrw path (TFP calibration)
    rules::NS                 # closure rules by year
    fuendog::Dict{String,Bool}
    fpelasfa::Dict{Tuple{String,String},Vector{Tuple{String,Float64}}}
    sim::Dict{Symbol,Any}     # simulation-specific settings (fixed paths from shocks: :pwm, :pwe, ...)
    yearmodels::Dict{String,Any}
end

# ------------------------------------------------------------------ closure rules
"Closure rules of the base (data) extended over all years (diagnostics-clos.inc, template defaults)."
function base_rules(C::NS)
    t = C.t; tmin = C.tmin
    R = NS()
    ext(P::Par, items) = begin
        Q = Par()
        for (k, v) in P.d
            Q[k...] = v
        end
        for x in items, tt in t
            Q[x..., tt] == 0 && (Q[x..., tt] = Q[x..., tmin])
        end
        Q
    end
    gc = Par(); sc = Par(); rc = Par()
    for tt in t
        gc[tt] = C.govclos0[tt] != 0 ? C.govclos0[tt] : C.govclos0[tmin]
        sc[tt] = C.siclos0[tt] != 0 ? C.siclos0[tt] : C.siclos0[tmin]
        rc[tt] = C.rowclos0[tt] != 0 ? C.rowclos0[tt] : C.rowclos0[tmin]
    end
    gc[tmin] in (7, 8, 9) && (gc[tmin] = 1)
    items(P) = unique(Tuple(k[1:end-1]) for k in keys(P.d))
    gsr = ext(C.govspndrule0, items(C.govspndrule0))
    for x in ("dkgovz", "qgz"), tt in t
        any(k -> k[1] == x, keys(C.govspndrule0.d)) || (gsr[x, tt] = 1)
    end
    grr = ext(C.govrecrule0, items(C.govrecrule0))
    grr["tax-dom", tmin] = 1
    for tt in t
        gc[tt] == 1 || continue
        for tx in vcat(collect(C.taxdir), collect(C.taxcom), collect(C.taxact))
            grr[tx, tt] = 1
        end
    end
    ngr = ext(C.ngovpayrule0, items(C.ngovpayrule0))
    if !any(k -> k[1] == "dstkngov", keys(C.ngovpayrule0.d))
        for tt in t; ngr["dstkngov", tt] = 1; end
    end
    fc = ext(C.facclos0, items(C.facclos0))
    R.govclos = gc; R.siclos = sc; R.rowclos = rc
    R.govspndrule = gsr; R.govrecrule = grr; R.ngovpayrule = ngr; R.facclos = fc
    R
end

# ------------------------------------------------------------------ level parameters (X0)
function setpath!(L::LevStore, n::Symbol, P::Par)
    d = get!(() -> Dict{K,Float64}(), L, n)
    for (k, v) in P.d
        d[k] = v
    end
end
function setconst!(L::LevStore, n::Symbol, k::K, v::Real, t)
    d = get!(() -> Dict{K,Float64}(), L, n)
    for tt in t
        d[(k..., tt)] = v
    end
end

"Level parameters X0 after calibration (var-init-0.inc and the X0 definitions of mod.gms)."
function init_levels(C::NS)
    L = LevStore()
    t = C.t; tmin = C.tmin
    sc(n, k, v) = setconst!(L, n, k, v, t)
    for aa in C.a
        sc(:PA, (aa,), 1.0); sc(:QA, (aa,), C.qa00[aa]); sc(:QVA, (aa,), C.qva00[aa]); sc(:QVA1, (aa,), C.qva00[aa])
        sc(:PVA, (aa,), C.pva00[aa]); sc(:PINTA, (aa,), C.pinta00[aa]); sc(:QINTA, (aa,), C.qinta00[aa])
        sc(:ALPHAVA, (aa,), C.alphava00[aa]); sc(:TRDGDPA, (aa,), C.trdgdpa00[aa]); sc(:GDPNOMASHR, (aa,), C.gdpnomashr00[aa])
        for cc in C.c
            C.qxac00[aa, cc] != 0 && (sc(:QXAC, (aa, cc), C.qxac00[aa, cc]); sc(:PXAC, (aa, cc), 1.0))
            C.qint00[cc, aa] != 0 && sc(:QINT, (cc, aa), C.qint00[cc, aa])
        end
        for ff in C.f
            C.qf00[ff, aa] != 0 && (sc(:QF, (ff, aa), C.qf00[ff, aa]); sc(:QFAGGTOP, (ff, aa), C.qf00[ff, aa]))
            C.wfdist00[ff, aa] != 0 && sc(:WFDIST, (ff, aa), C.wfdist00[ff, aa])
            C.shropsurp00[ff, aa] != 0 && sc(:SHROPSURP, (ff, aa), C.shropsurp00[ff, aa])
            (ff, aa) in C.fcapprvlowlim && sc(:WFDISTCAP, (ff, aa), C.wfdist00[ff, aa])
        end
    end
    setpath!(L, :ALPHAVA2, C.alphava20)
    setpath!(L, :FPRD, C.fprdbar0)
    setpath!(L, :TFP01, C.tfp010)
    for cc in C.c
        for (n, P) in ((:PDS, C.pds00), (:PE, C.pe00), (:PX, C.px00), (:PDD, C.pdd00), (:PM, C.pm00), (:PQ, C.pq00),
                       (:QX, C.qx00), (:QD, C.qd00), (:QE, C.qe00), (:QM, C.qm00), (:QQ, C.qq00), (:QT, C.qt00))
            P[cc] != 0 && sc(n, (cc,), P[cc])
        end
        for x in C.h
            C.qh00[cc, x] != 0 && sc(:QH, (cc, x), C.qh00[cc, x])
        end
        for iv in C.inv
            C.qinv00[cc, iv] != 0 && sc(:QINV, (cc, iv), C.qinv00[cc, iv])
        end
        sc(:QGGRW, (cc,), 1e-6)
    end
    setpath!(L, :TQ, C.tq0)
    setpath!(L, :PWM, C.pwm0)
    setpath!(L, :PWE, C.pwe0)
    setpath!(L, :QG, C.qg0)
    for ff in C.f
        sc(:WF, (ff,), C.wf00[ff]); sc(:WFRES, (ff,), C.wf00[ff]); sc(:YF, (ff,), C.yf00[ff])
        sc(:QFSCAL, (ff,), ff in C.flab ? 0.0 : 1.0)
        sc(:QFGGRW, (ff,), 0.0)
        for i in C.ins
            C.yif00[i, ff] != 0 && sc(:YIF, (i, ff), C.yif00[i, ff])
        end
    end
    setpath!(L, :UERAT, C.uerat0)
    setpath!(L, :SHIF, C.shif0)
    setpath!(L, :QFINS, C.qfins0)
    setpath!(L, :QFCAPRED, C.qfcapred0)
    setpath!(L, :DKINS, C.dkins0)
    setpath!(L, :TRNSFR, C.trnsfr0)
    setpath!(L, :TRNSFRPC, C.trnsfrpc0)
    setpath!(L, :TRII, C.trii0)
    for (k, v) in C.pop0.d
        k[2] in t && setlev!(L, :POP, (k[1], k[2]), v)
    end
    for i in C.insdng
        sc(:YI, (i,), C.yi00[i]); sc(:TINS, (i,), C.tins00[i]); sc(:INSSAV, (i,), C.inssav00[i])
        sc(:INVVAL, (i,), C.invval00[i])
    end
    setpath!(L, :MPS, C.mps0)
    for x in C.h
        sc(:EH, (x,), C.eh00[x])
    end
    for ff in C.fcap
        sc(:PK, (ff,), C.pk00[ff]); sc(:DKNGGDP, (ff,), C.dknggdp00[ff]); sc(:DKNGABS, (ff,), C.dkngabs00[ff])
        for g in C.insgov
            sc(:DKGOV, (ff,), ssum(x -> C.dkins00[x, ff], C.insgov))
        end
    end
    for (n, v) in ((:CPI, 1.0), (:DPI, C.dpi00), (:EXR, 1.0), (:DMPS, 0.0), (:DTINS, 0.0), (:MPSADJ, 0.0), (:TINSADJ, 0.0),
                   (:TDOMSCAL, 0.0), (:POPSCAL, 1.0), (:YG, C.yg00), (:EG, C.eg00), (:GSAV, C.gsav00), (:FSAV, C.fsav00),
                   (:INVVALDNG, C.invvaldng00), (:GDPNOM, C.gdpnom00), (:ABSNOM, C.absnom00), (:GDPREAL, C.gdpreal00),
                   (:TRDGDP, C.trdgdp00), (:PVAAVG, C.pvaavg00), (:QHPC, C.qhpc00), (:GNEPC, C.gnepc00), (:WALRAS, 0.0),
                   (:QFLABADJ, 1.0), (:QFLABADJ2, 1.0), (:CALTFPGT, 0.001), (:GOVTRNSFRADJ, 0.0), (:GOVTRNSFRADJ2, 0.0))
        sc(n, (), v)
    end
    setpath!(L, :DRF, C.drf0)
    setpath!(L, :NDFG, C.ndfg0); setpath!(L, :NFFG, C.nffg0); setpath!(L, :NFFDNG, C.nffdng0)
    setpath!(L, :GDPREALFC, C.gdprealfc0)
    setpath!(L, :LABPARTRAT, C.labpartrat0t)
    for x in C.acgovrecscal; sc(:GOVRECSCAL, (x,), 1.0); end
    for x in C.acgovspndscal; sc(:GOVSPNDSCAL, (x,), 1.0); end
    for x in C.acngovpay; C.ngovpay00[x] != 0 && sc(:NGOVPAYSCAL, (x,), 1.0); end
    setpath!(L, :GOVRECGDP, C.govrecgdp0); setpath!(L, :GOVRECABS, C.govrecabs0); setpath!(L, :GOVREC, C.govrec0)
    setpath!(L, :GOVSPNDGDP, C.govspndgdp0); setpath!(L, :GOVSPNDABS, C.govspndabs0); setpath!(L, :GOVSPND, C.govspnd0)
    setpath!(L, :NGOVPAYGDP, C.ngovpaygdp0); setpath!(L, :NGOVPAYABS, C.ngovpayabs0); setpath!(L, :NGOVPAY, C.ngovpay0)
    for (x, g) in C.mchdins, tt in t
        setlev!(L, :QHD, (x, g, tt), C.qhd0[x, g, tt])
    end
    setpath!(L, :QHDAGG, C.qhdagg0)
    if C.sdgmodel
        setpath!(L, :QENR, C.qenr0)
        setpath!(L, :EDUQUAL, C.eduqual0)
        setpath!(L, :SHREDU, C.shredu0t)
        for (k, v) in C.shredu00.d
            k[1] in C.behavlog && sc(:ZEDU, k, 1.0)
        end
        for s in C.sdgstd
            sc(:ZSDG, (s,), 1.0)
        end
        for s in C.sdg
            C.sdgval00[s] != 0 && sc(:SDGVAL, (s,), C.sdgval00[s])
        end
    end
    L
end

# ------------------------------------------------------------------ simulation parameters (par-defn-sim.inc)
"""
Simulation parameters of the base path (copies of the calibrated X0 parameters). Scenario shocks modify them
(scenarios.jl).
"""
function base_params(C::NS)
    P = NS()
    t = C.t
    P.tm = copy(C.tm0); P.te = copy(C.te0); P.tf = copy(C.tf0); P.ta = copy(C.ta0)
    P.tinsbar = copy(C.tinsbar0); P.tins01 = copy(C.tins010); P.mps01 = copy(C.mps010); P.mpsbar = copy(C.mpsbar0)
    P.rho_sav = copy(C.rho_sav0)
    P.alpha_sav = Par(); for x in C.insdng, tt in t; P.alpha_sav[x, tt] = C.alpha_sav00[x]; end
    P.icm = copy(C.icm0); P.ice = copy(C.ice0); P.icd = copy(C.icd0); P.ica = copy(C.ica0)
    P.iva = copy(C.iva0); P.inta = copy(C.inta0); P.theta = copy(C.theta0); P.capcomp = copy(C.capcomp0)
    P.alpha_q = copy(C.alpha_q0); P.delta_q = copy(C.delta_q0)
    P.rho_t = copy(C.rho_t0); P.delta_t = copy(C.delta_t0); P.alpha_t = copy(C.alpha_t0)
    P.qdstg = copy(C.qdstg0); P.qdstdng = copy(C.qdstdng0); P.fdi = copy(C.fdi0); P.gfcfshr = copy(C.gfcfshr0)
    P.shii = copy(C.shii0); P.shif0 = copy(C.shif0)
    P.depr = copy(C.depr0); P.qfinsadj = copy(C.qfinsadj0); P.qfpc = copy(C.qfpc0); P.qfhhtot = copy(C.qfhhtot0)
    P.qg01 = copy(C.qg010); P.qggrwbar = Par(); P.qfggrwbar = Par()
    for (k, v) in C.govspndgrw0.d
        k[1] in C.c && (P.qggrwbar[k...] = v)
        k[1] in C.f && (P.qfggrwbar[k...] = v)
    end
    P.alphavag = copy(C.alphavag0)
    P.tfpelas = copy(C.tfpelas0); P.tfptrdwt = copy(C.tfptrdwt0); P.fprdbar = copy(C.fprdbar0); P.fpelas = copy(C.fpelas0)
    P.phi_wf = copy(C.phi_wf0)
    P.phi_edu = C.sdgmodel ? copy(C.phi_edu0) : Par(); P.phi_sdg = C.sdgmodel ? copy(C.phi_sdg0) : Par()
    P.popadj = Par()
    P.shrlabent = copy(C.shrlabent0); P.shrlabent2 = copy(C.shrlabent20)
    P.qenrnewoth = copy(C.qenrnewoth0); P.shrgrsing1 = Par(); P.shrneting1lag = Par()
    P.grdcont01 = copy(C.grdcont010); P.demot01 = copy(C.demot010)
    P.td01 = copy(C.td010)
    P.govtrnsfr01 = Par(); for x in C.hh, tt in t; P.govtrnsfr01[x, tt] = 1; end
    P.mpk = Par(); for (k, v) in C.mpk00.d, tt in t; P.mpk[k..., tt] = v; end
    P.mtfp = copy(C.mtfp0); P.mpcapgov = copy(C.mpcapgov0)
    P.qfins0base = copy(C.qfins0)
    P.qva10 = Par(); for aa in C.a, tt in t; P.qva10[aa, tt] = C.qva00[aa] * C.gdpindex[tt]; end
    P.tmscal = Par()
    for cc in C.c
        C.S("tax-imp", cc) != 0 || continue
        for tt in t; P.tmscal[cc, tt] = 1; end
    end
    P.beta_m = copy(C.beta_m0)
    P.shredu0lev = C.sdgmodel ? copy(C.shredu0t) : Par()
    P.mps0lev = copy(C.mps0)
    P.govrecgdp0lev = copy(C.govrecgdp0); P.govrecabs0lev = copy(C.govrecabs0)
    P.qfins0lev = copy(C.qfins0)
    P.tq = copy(C.tq0)
    P
end

# ------------------------------------------------------------------ the closure
_r(R::Run, n::Symbol, k...) = getproperty(R.rules, n)[k...]
L0v(R::Run, n::Symbol, k::K, t::String) = lev(R.L0, n, (k..., t))

"""
    fixval(R, n, k, t) -> Union{Nothing,Float64}

Value at which variable n(k) is fixed in year t, or nothing if it is endogenous.
"""
function fixval(R::Run, n::Symbol, k::K, t::String)
    C = R.C; P = R.P
    T0 = t == C.tmin
    x0() = L0v(R, n, k, t)
    S = C.S
    gc = _r(R, :govclos, t); scl = _r(R, :siclos, t); rc = _r(R, :rowclos, t)
    sim = R.sim
    if haskey(sim, :fix) && haskey(sim[:fix], (n, k, t))      # scenario-fixed values
        return sim[:fix][(n, k, t)]
    end
    # ---------------- prices / quantities with structural zeros
    if n === :PA || n === :QA || n === :PVA || n === :EH || n === :EG || n === :YG || n === :GSAV || n === :FSAV ||
       n === :GDPNOM || n === :ABSNOM || n === :GDPREAL || n === :TRDGDP || n === :PVAAVG || n === :QHPC || n === :GNEPC ||
       n === :INVVALDNG || n === :WALRAS || n === :WFRES || n === :QFAGGTOP || n === :GOVREC || n === :NGOVPAY ||
       n === :DKNGGDP || n === :DKNGABS || n === :GDPNOMASHR || n === :ZEDU || n === :QQ_ || n === :QHPC
        return nothing
    elseif n === :PDD || n === :PDS || n === :QD
        return k[1] in C.cd ? nothing : 0.0
    elseif n === :PE
        return k[1] in C.ce ? nothing : 0.0
    elseif n === :QE
        return k[1] in C.ce ? nothing : 0.0
    elseif n === :PM || n === :QM
        return k[1] in C.cm ? nothing : 0.0
    elseif n === :QQ || n === :PQ
        n === :QQ && return (k[1] in C.cd || k[1] in C.cm) ? nothing : 0.0
        return nothing
    elseif n === :PX || n === :QX
        return (k[1] in C.cd || k[1] in C.ce) ? nothing : 0.0
    elseif n === :PXAC || n === :QXAC
        return S(k[1], k[2]) != 0 ? nothing : 0.0
    elseif n === :QT
        return k[1] in C.ct ? nothing : 0.0
    elseif n === :PWM
        haskey(sim, :pwm) && haskey(sim[:pwm], (k[1], t)) && return sim[:pwm][(k[1], t)]
        return x0()
    elseif n === :PWE
        haskey(sim, :pwe) && haskey(sim[:pwe], (k[1], t)) && return sim[:pwe][(k[1], t)]
        return x0()
    elseif n === :TQ
        return P.tq[k[1], t]
    elseif n === :PINTA
        return any(cc -> P.ica[cc, k[1], t] != 0, C.c) ? nothing : 0.0
    elseif n === :QINTA
        return any(cc -> S(cc, k[1]) != 0, C.c) ? nothing : 0.0
    elseif n === :QINT
        return (S(k[1], k[2]) != 0 && k[2] in C.a) ? nothing : 0.0
    elseif n === :PK
        k[1] in C.fcap || return 0.0
        (k[1] in C.fcapgov && !any(g -> C.qfins0[g, k[1], t] != 0, C.insgov)) && return 0.0
        return nothing
    elseif n === :QINV
        return any(ff -> (ff, k[2]) in C.mfcapinv && C.capcomp0[k[1], ff, t] != 0, C.fcap) ? nothing : 0.0
    elseif n === :QH
        return S(k[1], k[2]) != 0 ? nothing : 0.0
    elseif n === :QVA || n === :QVA1
        return C.alphava00[k[1]] != 0 ? nothing : 0.0
    elseif n === :ALPHAVA
        any(ff -> C.delta_va[ff, k[1]] != 0, C.f) || return 0.0
        T0 && return x0()
        return nothing
    elseif n === :ALPHAVA2
        return T0 ? x0() : nothing
    elseif n === :CALTFPGT
        T0 && return 0.0
        R.gdpfix && return nothing
        return get(get(sim, :caltfpgt, Dict{String,Float64}()), t, 0.0)
    elseif n === :TFP01
        return x0()
    elseif n === :GDPREALFC
        (!T0 && R.gdpfix) && return x0()
        return nothing
    elseif n === :FPRD
        ff, aa = k
        (C.delta_va[ff, aa] != 0 || any(fp -> C.delta_va2[ff, fp, aa] != 0, C.f)) || return 0.0
        (ff in C.fagg && ff in C.flab) && return 1.0
        haskey(R.fpelasfa, (ff, aa)) && return nothing
        return P.fprdbar[ff, aa, t]
    elseif n === :QF
        ff, aa = k
        ((ff, aa) in C.mfa || any(fp -> (ff, fp, aa) in C.mfa2, C.f) || (ff in C.fcapgov && S(ff, aa) != 0)) || return 0.0
        return nothing
    elseif n === :WF
        ff = k[1]
        any(kk -> kk[2] == ff, C.mfa2) && return x0()
        if ff in C.fvanotvafn
            return x0()
        end
        srow(S, ff) == 0 && return 0.0
        return nothing
    elseif n === :WFDIST
        ff, aa = k
        (ff, aa) in C.fcapprvlowlim && return nothing
        any(fp -> (fp, ff, aa) in C.mfa2, C.f) && return nothing
        ((ff in C.fvafn && S(ff, aa) != 0) || ff in C.fvanotvafn) && return x0()
        return nothing
    elseif n === :WFDISTCAP
        return T0 ? L0v(R, :WFDISTCAP, k, t) : nothing
    elseif n === :SHROPSURP
        return x0()
    elseif n === :UERAT
        ff = k[1]
        fcl = _r(R, :facclos, ff, t)
        fcl == 2 && return nothing
        if fcl == 1
            haskey(sim, :uerat) && haskey(sim[:uerat], (ff, t)) && return sim[:uerat][(ff, t)]
            return x0()
        end
        return nothing
    elseif n === :YF
        return srow(S, k[1]) == 0 ? 0.0 : nothing
    elseif n === :SHIF
        i, ff = k
        P.shif0[i, ff, t] == 0 && return 0.0
        ff in C.fvanotvafn && return x0()
        return nothing
    elseif n === :SHIFADJ
        return 0.0
    elseif n === :YIF
        return P.shif0[k[1], k[2], t] == 0 ? 0.0 : nothing
    elseif n === :YI
        return k[1] in C.insd ? nothing : 0.0
    elseif n === :TRII
        i, x = k
        (S(i, x) == 0 || L0v(R, :TRNSFR, (i, x), t) != 0) && return 0.0
        return nothing
    elseif n === :TINS
        return P.tinsbar[k[1], t] == 0 ? 0.0 : nothing
    elseif n === :MPS
        return P.mps0lev[k[1], t] == 0 ? 0.0 : nothing
    elseif n === :INSSAV
        k[1] in C.insdng || return 0.0
        return C.inssav00[k[1]] == 0 ? 0.0 : nothing
    elseif n === :INVVAL
        (k[1] in C.insdng && C.invval00[k[1]] != 0) || return 0.0
        return nothing
    elseif n === :QHA
        return 0.0
    elseif n === :QG
        any(g -> S(k[1], g) != 0, C.insgov) || return 0.0
        T0 && return x0()
        return nothing
    elseif n === :QGGRW
        T0 && return 0.0
        cc = k[1]
        if _r(R, :govspndrule, cc, t) == 1
            haskey(sim, :qggrw) && haskey(sim[:qggrw], (cc, t)) && return sim[:qggrw][(cc, t)]
            return x0()
        end
        return nothing
    elseif n === :QFGGRW
        T0 && return 0.0
        _r(R, :govspndrule, k[1], t) == 1 && return x0()
        return nothing
    elseif n === :DKINS
        i, ff = k
        if i in C.insgov
            if ff in C.fcapgov
                T0 && return x0()
                _r(R, :govspndrule, ff, t) == 6 && return x0()
                return C.dkins0[i, ff, t] != 0 ? nothing : 0.0
            end
            return x0()
        elseif i in C.insrow
            P.gfcfshr[ff, i, t] != 0 && return nothing
            return x0()
        else
            return C.dkins0[i, ff, t] != 0 ? nothing : 0.0
        end
    elseif n === :DKGOV
        return x0()
    elseif n === :QFINS
        i, ff = k
        T0 && return x0()
        if C.qfins0[i, ff, t] == 0 && !(i in C.insgov && ff in C.fcap)
            return 0.0
        end
        (i in C.insgov && ff in C.fcap && C.qfins00[i, ff] == 0) && return 0.0
        (ff in C.fexog && !(ff in C.flab) && i in C.insnh) && return x0()
        return nothing
    elseif n === :QFCAPRED
        i, ff = k
        T0 && return x0()
        (C.qfcapred0[i, ff, t] == 0 && !(i in C.insgov && ff in C.fcap)) && return 0.0
        return nothing
    elseif n === :QFSCAL
        ff = k[1]
        (ff in C.fagg && ff in C.flab) && return x0()
        T0 && return 1.0
        return nothing
    elseif n === :POP
        x = k[1]
        haskey(sim, :pop) && haskey(sim[:pop], (x, t)) && return sim[:pop][(x, t)]
        (x in C.hh && !T0) && return nothing
        return x0()
    elseif n === :POPSCAL
        return T0 ? 1.0 : nothing
    elseif n === :QFLABADJ || n === :QFLABADJ2
        return any(ff -> !(ff in C.fexog), C.flab) ? nothing : 1.0
    elseif n === :LABPARTRAT
        any(ff -> !(ff in C.fexog), C.flab) || return nothing
        haskey(sim, :labpartrat) && haskey(sim[:labpartrat], t) && return sim[:labpartrat][t]
        return x0()
    elseif n === :QENR
        (k[1], k[2]) in C.mcedugrd || return 0.0
        return T0 ? x0() : nothing
    elseif n === :SHREDU
        return nothing
    elseif n === :EDUQUAL
        k[1] in C.cedu || return 0.0
        T0 && return x0()
        _r(R, :govspndrule, k[1], t) == 4 && return x0()
        return nothing
    elseif n === :SDGVAL
        return (k[1] in C.sdgstd || k[1] in C.prmngr) ? nothing : 0.0
    elseif n === :ZSDG
        return k[1] in C.sdgstd ? nothing : 0.0
    elseif n === :QHD
        return (k[1], k[2]) in C.mchdins ? nothing : 0.0
    elseif n === :QHDAGG
        return C.qhdagg0[k[1], t] != 0 ? nothing : 0.0
    elseif n === :TRDGDPA
        return C.trdgdpa00[k[1]] != 0 ? nothing : 0.0
    elseif n === :TRNSFRPC
        haskey(sim, :trnsfrpc) && haskey(sim[:trnsfrpc], (k..., t)) && return sim[:trnsfrpc][(k..., t)]
        return x0()
    elseif n === :GOVTRNSFRADJ
        return gc == 8 ? nothing : 0.0
    elseif n === :GOVTRNSFRADJ2
        return gc == 9 ? nothing : 0.0
    elseif n === :SIGMAF
        return 0.0
    # ---------------- macro closures (macclos.inc)
    elseif n === :MPSADJ
        return scl in (3, 5) ? nothing : x0()
    elseif n === :DMPS
        return scl in (2, 4) ? nothing : x0()
    elseif n === :CPI
        return rc == 1 ? x0() : nothing
    elseif n === :DPI
        return rc in (2, 4) ? x0() : nothing
    elseif n === :EXR
        return rc in (1, 2) ? nothing : x0()
    elseif n === :DRF
        return rc == 4 ? nothing : x0()
    else
        return govfix(R, n, k, t)
    end
end

"Government and non-government payment closures (macclos.inc)."
function govfix(R::Run, n::Symbol, k::K, t::String)
    C = R.C
    T0 = t == C.tmin
    gc = _r(R, :govclos, t); scl = _r(R, :siclos, t)
    grule(x) = _r(R, :govrecrule, x, t)
    srule(x) = _r(R, :govspndrule, x, t)
    nrule(x) = _r(R, :ngovpayrule, x, t)
    x0() = L0v(R, n, k, t)
    sim = R.sim
    simv(key) = (haskey(sim, :gov) && haskey(sim[:gov], (n, k, t))) ? sim[:gov][(n, k, t)] : nothing
    if n === :TDOMSCAL
        return gc == 1 ? nothing : x0()
    elseif n === :TINSADJ
        gc == 3 && return nothing
        (gc != 2 && any(tx -> grule(tx) == 3, C.taxdir)) && return nothing
        return x0()
    elseif n === :DTINS
        gc == 2 && return nothing
        (gc != 3 && any(tx -> grule(tx) == 2, C.taxdir)) && return nothing
        return x0()
    elseif n === :NDFG
        gc == 6 && return nothing
        any(x -> grule(x) in (2, 3), ("ndfgov",)) && return nothing
        s = simv(:x); s === nothing || return s
        return x0()
    elseif n === :NFFG
        gc == 5 && return nothing
        gc != 5 && grule("nffgov") in (2, 3) && return nothing
        return x0()
    elseif n === :NFFDNG
        return x0()
    elseif n === :TRNSFR
        a1, a2 = k
        if a1 in C.insgov && a2 in C.insrow
            gc == 4 && return nothing
            grule("trgovrow") in (2, 3) && return nothing
            s = simv(:x); s === nothing || return s
            return x0()
        elseif a1 in C.insrow && a2 in C.insgov
            grule("trrowgov") in (2, 3) && return nothing
            return x0()
        end
        s = simv(:x); s === nothing || return s
        return x0()
    elseif n === :GOVRECSCAL
        x = k[1]
        x in C.acgovrecscal || return nothing
        if x in C.tax
            s = simv(:x); s === nothing || return s
            if (x in C.taxact || x in C.taxcom) && gc != 1 && grule(x) in (2, 3)
                return nothing
            end
            if (x in C.taxexp || x in C.taximp) && grule(x) in (2, 3)
                return nothing
            end
            (gc == 10 && x in C.taximp) && return nothing
            return x0()
        end
        if x == "trgovngov"
            grule(x) in (2, 3) && return nothing
            return x0()
        end
        return x0()
    elseif n === :GOVRECGDP || n === :GOVRECABS
        x = k[1]
        isgdp = n === :GOVRECGDP
        free = false
        if x in C.tax || x == "tax-dom"
            if x in C.taxdir && gc in (2, 3)
                free = true
            elseif x in C.taxdir
                r = grule(x)
                free = r == 1 || (r in (2, 3) && !isgdp)
            end
            if x == "tax-dom"
                free = true          # 'tax-dom' is not in the set tax: never fixed by macclos.inc
            end
            if x in C.taxact || x in C.taxcom
                r = grule(x)
                if r == 1 || gc == 1
                    free = true
                elseif r == 2
                    free = !isgdp
                elseif r == 3
                    free = isgdp
                end
            end
            if x in C.taxexp || x in C.taximp
                r = grule(x)
                free = r == 1 || (r == 2 && !isgdp) || (r == 3 && isgdp)
            end
        elseif x == "ndfgov"
            r = grule(x)
            free = gc == 6 || r == 1 || (r == 2 && !isgdp) || (r == 3 && isgdp)
        elseif x == "nffgov"
            r = grule(x)
            free = gc == 5 || (gc != 5 && (r == 1 || (r == 2 && !isgdp) || (r == 3 && isgdp)))
        elseif x == "trgovrow"
            r = grule(x)
            free = gc == 4 || (r == 1 || (r == 2 && !isgdp) || (r == 3 && isgdp))
        elseif x == "trgovngov"
            r = grule(x)
            free = r == 1 || (r == 2 && !isgdp) || (r == 3 && isgdp)
        end
        free && return nothing
        s = simv(:x); s === nothing || return s
        return x0()
    elseif n === :GOVSPNDSCAL
        x = k[1]
        x in C.acgovspndscal || return nothing
        r = srule(x)
        (r in (2, 3, 7) && !T0) && return nothing
        return x0()
    elseif n === :GOVSPNDGDP || n === :GOVSPNDABS || n === :GOVSPND
        # macclos.inc: all items free, then fixed by the spending rule (2: GDP share, 3: absorption share,
        # 7: value) for commodities, government capital stocks (fcapgovinf2) and the GOVSPNDSCAL items
        x = k[1]
        r = srule(x)
        ty = n === :GOVSPNDGDP ? 2 : n === :GOVSPNDABS ? 3 : 7
        eligible = x in C.c || x in C.fcapgovinf2 || x in C.acgovspndscal
        if eligible && r == ty
            (n === :GOVSPND && T0) && return nothing
            s = simv(:x); s === nothing || return s
            return x0()
        end
        return nothing
    elseif n === :NGOVPAYSCAL
        x = k[1]
        x in C.acngovpay || return nothing
        C.ngovpay00[x] == 0 && return x0()
        x in C.acngovpayscal || return x0()
        r = nrule(x)
        r in (2, 3, 4) && return nothing
        return x0()
    elseif n === :NGOVPAYGDP || n === :NGOVPAYABS
        x = k[1]
        isgdp = n === :NGOVPAYGDP
        fixed = false
        if x in ("dkngov", "dstkngov")
            fixed = true
            if x == "dkngov"
                scl == 1 && (fixed = false)
                scl in (2, 3) && isgdp && (fixed = false)
                scl in (4, 5) && !isgdp && (fixed = false)
            end
        end
        if x in C.acngovpayscal
            r = nrule(x)
            r == 1 && (fixed = false)
            r == 2 && (fixed = isgdp)
            r == 3 && (fixed = !isgdp)
            r == 4 && (fixed = false)
        end
        fixed || return nothing
        s = simv(:x); s === nothing || return s
        return x0()
    end
    error("closure: variable $n not handled")
end

"Bounds of an endogenous variable (only bounds that can bind: UERAT >= ueratmin, WFDISTCAP <= WFDIST00)."
function bounds(R::Run, n::Symbol, k::K, t::String)
    if n === :UERAT
        return (R.C.ueratmin[k[1], t], Inf)
    elseif n === :WFDISTCAP
        return (-Inf, L0v(R, :WFDISTCAP, k, t))
    end
    (-Inf, Inf)
end

"Initial value of an endogenous variable: previous-year solution (var-init-t2.inc) or base level."
function startval(R::Run, n::Symbol, k::K, t::String)
    C = R.C
    tp = get(C.prev, t, "")
    if get(R.sim, :start_L0, false)
        # var-init-0.inc: start from the level parameters X0 (the previous solution path: fixed-GDP run for ref0,
        # base path for the scenarios). The year models can have more than one solution; this start selects
        # the same solution as GAMS.
        d0 = get(R.L0, n, nothing)
        if d0 !== nothing
            v = get(d0, (k..., t), nothing)
            v === nothing || return v
        end
    end
    if tp != ""
        d = get(R.L, n, nothing)
        if d !== nothing
            v = get(d, (k..., tp), nothing)
            v === nothing || return v
        end
    end
    v = L0v(R, n, k, t)
    if v == 0 && tp == ""
        v = L0v(R, n, k, C.tmin)
    end
    v
end

"Level of variable n(k) in year tt (solution of this run, otherwise the fixed value / level parameter)."
function laglev(R::Run, n::Symbol, k::K, tt::String)
    d = get(R.L, n, nothing)
    if d !== nothing
        v = get(d, (k..., tt), nothing)
        v === nothing || return v
    end
    fx = fixval(R, n, k, tt)
    fx === nothing || return fx
    L0v(R, n, k, tt)
end
