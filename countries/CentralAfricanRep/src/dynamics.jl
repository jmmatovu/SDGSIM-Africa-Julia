# Year-by-year solution with PATH, the dynamic sequence of mod.gms (TFP calibration to gdpgrw with fixed GDP,
# then the reference path ref0 with fixed TFP) and the redefinitions after ref0 that give the base of the
# simulations (par-redefn-0.inc and the end of mod.gms).
#
# GAMS solves 1-multi-fixgdp and 3-multi-fixtfp year by year ("multi-pass") and 2-single-fixgdp / ref0 for all
# years at once ("single-pass"); the model is recursive (no forward-looking terms), so both give the same solution.
# This port solves year by year.

const PATH_OPTIONS = Dict{String,Any}(
    "crash_method" => "none",                        # path.opt
    "lemke_rank_deficiency_iterations" => 10000,     # path.opt
    "convergence_tolerance" => 1e-8,
    "major_iteration_limit" => 1000,
    "cumulative_iteration_limit" => 1_000_000,
    "time_limit" => 600.0,
)

"Result of the solve of one year."
struct SolveInfo
    year::String
    status::String
    iterations::Int
    residual::Float64       # max |F| over equations at the solution
    residual0::Float64      # max |F| at the starting point
    seconds::Float64
    nvars::Int
end

_tonl(F) = F isa NonlinearExpr ? F : NonlinearExpr(:+, Any[F])

"""
Build the model of year t, pair equations and variables (GAMS MCP rules), solve with PATH and store the levels.
"""
function solve_year!(R::Run, t::String; silent = true, check_only = false)
    C = R.C
    tp = get(C.prev, t, "")
    t0 = time()
    m = Model(PATHSolver.Optimizer)
    silent && set_silent(m)
    for (k, v) in PATH_OPTIONS
        set_attribute(m, k, v)
    end
    Y = YearModel(R, t, tp, m, Dict{Tuple{Symbol,K},VariableRef}(), Dict{Tuple{Symbol,K},Union{Nothing,Float64}}(), EqRec[])
    build_equations!(Y)
    # ---- pairing
    pairs = Tuple{Any,VariableRef,EqRec}[]
    unmatched = EqRec[]
    matchedvars = Set{Tuple{Symbol,K}}()
    for e in Y.eqs
        if e.mvar !== nothing
            fx = get!(() -> fixval(R, e.mvar[1], e.mvar[2], t), Y.fixcache, e.mvar)
            fx === nothing || continue                     # matched variable fixed: equation dropped
            x = V(Y, e.mvar[1], e.mvar[2]...)
            (e.mvar in matchedvars) && error("variable $(e.mvar) matched twice")
            push!(matchedvars, e.mvar)
            push!(pairs, (e.f, x, e))
        else
            if e.f isa Real
                abs(e.f) > 1e-6 * max(1.0, 1.0) && @debug "constant equation $(e.name)$(e.idx) with residual $(e.f) dropped"
                continue
            end
            push!(unmatched, e)
        end
    end
    R.yearmodels[t] = Y
    freevars = [(k, x) for (k, x) in Y.vars if !(k in matchedvars)]
    sort!(freevars, by = z -> (string(z[1][1]), z[1][2]))
    if length(freevars) != length(unmatched)
        eqb = Dict{Symbol,Int}(); vb = Dict{Symbol,Int}()
        for e in unmatched; eqb[e.name] = get(eqb, e.name, 0) + 1; end
        for (k, _) in freevars; vb[k[1]] = get(vb, k[1], 0) + 1; end
        error("model of $t is not square: $(length(unmatched)) unmatched equations $(eqb), " *
              "$(length(freevars)) unmatched free variables $(vb)")
    end
    # pair unmatched equations with free variables, preferring a variable that appears in the equation
    Y.R.yearmodels[t] = Y
    for (e, (k, x)) in zip(unmatched, freevars)
        push!(pairs, (e.f, x, e))
    end
    # residual at the starting point
    startmap(x) = start_value(x)
    res0 = 0.0
    for (F, x, e) in pairs
        r = F isa Real ? F : value(startmap, F)
        e.typ === :E && (res0 = max(res0, abs(r)))
    end
    if check_only
        return Y, res0
    end
    for (F, x, e) in pairs
        @constraint(m, _tonl(F) ⟂ x)
    end
    optimize!(m)
    st = termination_status(m)
    ok = st == MOI.LOCALLY_SOLVED || st == MOI.OPTIMAL
    iters = try
        Int(MOI.get(m, MOI.BarrierIterations()))
    catch
        -1
    end
    res = 0.0
    if primal_status(m) == MOI.FEASIBLE_POINT || ok
        for (F, x, e) in pairs
            r = F isa Real ? F : value(F)
            if e.typ === :E
                res = max(res, abs(r))
            end
        end
        # store levels
        for (k, x) in Y.vars
            setlev!(R.L, k[1], (k[2]..., t), value(x))
        end
    else
        res = NaN
    end
    for (k, fx) in Y.fixcache
        fx === nothing || setlev!(R.L, k[1], (k[2]..., t), fx)
    end
    SolveInfo(t, ok ? "Optimal" : string(st), iters, res, res0, time() - t0, length(Y.vars))
end

"Solve years first..last of a run."
function solve_run!(R::Run, years; progress = (msg, frac) -> nothing, label = "", silent = true, stop_on_fail = true)
    infos = SolveInfo[]
    for (i, t) in enumerate(years)
        info = solve_year!(R, t; silent = silent)
        push!(infos, info)
        progress("$label $t: $(info.status) (residual $(@sprintf("%.1e", info.residual)), $(round(info.seconds, digits=1)) s)", i / length(years))
        if info.status != "Optimal" && stop_on_fail
            error("$label: solve of year $t failed: $(info.status)")
        end
    end
    infos
end

function new_run(C::NS, P::NS, L0::LevStore, rules::NS; gdpfix = false, sim = Dict{Symbol,Any}())
    fu = Dict{String,Bool}()
    for ff in C.f
        fu[ff] = ff in C.fvafn && rules.facclos[ff, C.tmin] == 2
    end
    fp = Dict{Tuple{String,String},Vector{Tuple{String,Float64}}}()
    for (k, v) in P.fpelas.d
        push!(get!(() -> Tuple{String,Float64}[], fp, (k[1], k[2])), (k[3], v))
    end
    Run(C, P, L0, LevStore(), gdpfix, rules, fu, fp, sim, Dict{String,Any}())
end

copylev(L::LevStore) = LevStore(n => copy(d) for (n, d) in L)
function copyns(P::NS)
    Q = NS()
    for n in propertynames(P)
        v = getproperty(P, n)
        setproperty!(Q, n, v isa Par ? copy(v) : v)
    end
    Q
end

"par-redefn-0.inc: level parameters X0 = levels of the run; growth parameters of government demand updated."
function par_redefn!(R::Run)
    C = R.C; P = R.P
    L0 = copylev(R.L0)
    for (n, d) in R.L
        dd = get!(() -> Dict{K,Float64}(), L0, n)
        for (k, v) in d
            dd[k] = v
        end
    end
    # govspndgrw0(c,t) = qggrwbar + sum(cp, qg01*QGGRW.L); QGGRW0 = 0; qfggrwbar0 = qfggrwbar + QFGGRW.L
    for cc in C.c, tt in C.tnotmin
        any(g -> C.S(cc, g) != 0, C.insgov) || continue
        P.qggrwbar[cc, tt] = P.qggrwbar[cc, tt] + ssum(cp -> P.qg01[cc, cp, tt] * lev(R.L, :QGGRW, (cp, tt)), C.c)
        setlev!(L0, :QGGRW, (cc, tt), 0.0)
    end
    for ff in C.fcapgovinf2, tt in C.tnotmin
        P.qfggrwbar[ff, tt] = P.qfggrwbar[ff, tt] + lev(R.L, :QFGGRW, (ff, tt))
        setlev!(L0, :QFGGRW, (ff, tt), 0.0)
    end
    for tt in C.t
        setlev!(L0, :QFLABADJ2, (tt,), 1.0)
    end
    # level-dependent parameters used in equation domains / values
    for (k, v) in collect(P.shif0.d)
        P.shif0[k...] = lev(L0, :SHIF, k)
    end
    for (k, v) in collect(P.mps0lev.d)
        P.mps0lev[k...] = lev(L0, :MPS, k)
    end
    for (k, v) in collect(P.shredu0lev.d)
        P.shredu0lev[k...] = lev(L0, :SHREDU, k)
    end
    for (k, v) in collect(P.govrecgdp0lev.d)
        P.govrecgdp0lev[k...] = lev(L0, :GOVRECGDP, k)
    end
    for (k, v) in collect(P.govrecabs0lev.d)
        P.govrecabs0lev[k...] = lev(L0, :GOVRECABS, k)
    end
    for (k, v) in collect(P.qfins0lev.d)
        P.qfins0lev[k...] = lev(L0, :QFINS, k)
    end
    for (k, v) in collect(P.qfins0base.d)
        P.qfins0base[k...] = lev(L0, :QFINS, k)
    end
    for aa in C.a, tt in C.t
        P.qva10[aa, tt] = lev(L0, :QVA1, (aa, tt))
    end
    L0
end

"""
Calibration sequence of mod.gms: (1) TFP calibrated to the GDP growth targets gdpgrw (GDPREALFC fixed, CALTFPGT
free), (2) exogenous TFP growth alphavag from (1), labour depreciation adjusted by QFLABADJ, (3) reference path
ref0 with fixed TFP. Returns (ref0 run, calibration run).
"""
function calibrate_model(C::NS; years = C.t.els, progress = (msg, frac) -> nothing, silent = true)
    rules = base_rules(C)
    P = base_params(C)
    for ff in C.fcap   # mpcapgovsim = 1e-13 in the set-up simulations
        P.mpcapgov[ff] != 0 && (P.mpcapgov[ff] = 1e-13)
    end
    for k in collect(keys(P.mtfp.d))
        P.mtfp.d[k] = 1e-13
    end
    L0 = init_levels(C)
    R1 = new_run(C, P, L0, rules; gdpfix = true)
    i1 = solve_run!(R1, years; progress = (m, f) -> progress("TFP calibration: " * m, 0.5f), label = "fixgdp", silent = silent)
    # ---- after the fixed-GDP simulations
    L02 = par_redefn!(R1)
    P2 = copyns(R1.P)
    C.ref_L0_fixgdp = L02
    for aa in C.a, tt in years
        tt == C.tmin && continue
        tp = C.prev[tt]
        P2.alphavag[aa, tt] = laglev(R1, :ALPHAVA2, (aa,), tt) / laglev(R1, :ALPHAVA2, (aa,), tp) - 1
    end
    if C.sdgmodel
        for ff in C.flab, tt in C.t
            nx = [x for x in C.t if get(C.prev, x, "") == tt]
            q = isempty(nx) || !(nx[1] in years) ? (isempty(nx) ? 0.0 : 1.0) : lev(R1.L, :QFLABADJ, (nx[1],))
            P2.depr[ff, tt] = P2.depr[ff, tt] * q
        end
        for tt in C.t
            setlev!(L02, :QFLABADJ, (tt,), 1.0)
        end
    end
    R2 = new_run(C, P2, L02, rules; gdpfix = false, sim = Dict{Symbol,Any}(:start_L0 => true))
    i2 = solve_run!(R2, years; progress = (m, f) -> progress("Reference path ref0: " * m, 0.5 + 0.5f), label = "ref0", silent = silent)
    R2, R1, vcat(i1, i2)
end

"""
Redefinitions at the end of mod.gms after ref0 (tax rates absorb the scaling variables, transfers absorb the
scaling factors) and par-redefn-0.inc: the base of the simulations of sim.gms.
"""
function base_from_ref0(Rref::Run)
    C = Rref.C
    P = copyns(Rref.P)
    L = Rref.L
    l(n, k...) = lev(L, n, k)
    t = C.t
    for x in C.insdng, tt in t
        P.tinsbar[x, tt] != 0 && (P.tinsbar[x, tt] = l(:TINS, x, tt))
    end
    for cc in C.c, tt in t
        P.te[cc, tt] = ssum(tx -> l(:GOVRECSCAL, tx, tt), C.taxexp) * P.te[cc, tt]
        P.tm[cc, tt] = ssum(tx -> l(:GOVRECSCAL, tx, tt), C.taximp) * P.tm[cc, tt] * P.tmscal[cc, tt]
        P.tq[cc, tt] = ssum(tx -> (1 + C.td010[tx, cc, tt] * l(:TDOMSCAL, tt)) * l(:GOVRECSCAL, tx, tt), C.taxcom) * P.tq[cc, tt]
    end
    for aa in C.a, tt in t
        P.ta[aa, tt] = ssum(tx -> (1 + C.td010[tx, aa, tt] * l(:TDOMSCAL, tt)) * l(:GOVRECSCAL, tx, tt), C.taxact) * P.ta[aa, tt]
    end
    L2 = copylev(L)
    for tt in t
        for (k, _) in collect(get(L2, :TRNSFR, Dict{K,Float64}()))
            k[end] == tt || continue
            i, j = k[1], k[2]
            if i in C.insdng && !(i in C.hh) && j in C.insrow
                L2[:TRNSFR][k] *= l(:NGOVPAYSCAL, "trngovrow", tt)
            elseif i in C.insdnh && j in C.insgov
                L2[:TRNSFR][k] *= l(:GOVSPNDSCAL, "trngovgov", tt)
            elseif i in C.insrow && j in C.insgov
                L2[:TRNSFR][k] *= l(:GOVSPNDSCAL, "trrowgov", tt)
            elseif i in C.f && j in C.insrow
                L2[:TRNSFR][k] *= l(:NGOVPAYSCAL, "trfacrow", tt)
            end
        end
        for (k, _) in collect(get(L2, :TRNSFRPC, Dict{K,Float64}()))
            k[end] == tt || continue
            if k[2] in C.insrow
                L2[:TRNSFRPC][k] *= l(:NGOVPAYSCAL, "trngovrow", tt)
            elseif k[2] in C.insgov
                L2[:TRNSFRPC][k] *= l(:GOVSPNDSCAL, "trngovgov", tt)
            end
        end
        for (k, v) in collect(P.shii.d)
            k[1] in C.insgov && k[3] == tt && (P.shii[k...] = v * l(:GOVRECSCAL, "trgovngov", tt))
        end
        for cc in C.c
            P.qdstdng[cc, tt] = l(:NGOVPAYSCAL, "dstkngov", tt) * P.qdstdng[cc, tt]
        end
        for r in C.insrow
            P.fdi[r, tt] = l(:NGOVPAYSCAL, "fdiz", tt) * P.fdi[r, tt]
        end
        setlev!(L2, :NFFDNG, (tt,), l(:NGOVPAYSCAL, "nffngov", tt) * l(:NFFDNG, tt))
        setlev!(L2, :TINSADJ, (tt,), 0.0); setlev!(L2, :DTINS, (tt,), 0.0); setlev!(L2, :TDOMSCAL, (tt,), 0.0)
        for tx in C.acgovrecscal; setlev!(L2, :GOVRECSCAL, (tx, tt), 1.0); end
        for x in C.acgovspndscal; setlev!(L2, :GOVSPNDSCAL, (x, tt), 1.0); end
        for x in C.acngovpayscal; haskey(get(L2, :NGOVPAYSCAL, Dict()), (x, tt)) && setlev!(L2, :NGOVPAYSCAL, (x, tt), 1.0); end
    end
    Rtmp = Run(C, P, Rref.L0, L2, false, Rref.rules, Rref.fuendog, Rref.fpelasfa, Dict{Symbol,Any}(), Dict{String,Any}())
    L0 = par_redefn!(Rtmp)
    (P, L0)
end
