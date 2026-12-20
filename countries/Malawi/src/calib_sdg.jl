# SDG and education module calibration (mod.gms lines ~9300-10640): enrolment base data, labour-force entry,
# logistic functions calibrated to the goals (LOGCALIBSDG, LOGCALIBEDU with logcalibclos = 2, i.e. the
# constant elasticities phi are fixed and the logistic parameters alpha, beta, gamma solve the target conditions).

function calibrate_sdg!(C::NS)
    t, tmin, t1 = C.t, C.tmin, C.t1
    c, cedu, grd = C.c, C.cedu, C.grd
    ordgrd = C.ordgrd
    pop00 = C.pop00
    # enrolment
    QENR0 = Par()
    for cc in cedu, g in grd, tt in t
        QENR0[cc, g, tt] = C.qenr00[cc] * C.shrenr00[cc, g]
    end
    C.qenr0 = QENR0
    SHREDU0 = Par()
    for (k, v) in C.shredu0.d
        k[3] == tmin || continue
        for tt in t
            SHREDU0[k[1], k[2], tt] = v
        end
    end
    C.shredu0t = SHREDU0
    SHREDU00 = Par(Dict((k[1], k[2]) => v for (k, v) in SHREDU0.d if k[3] == tmin))
    C.shredu00 = SHREDU00
    # mcedugrdlab
    ceduord = Dict(x => i for (i, x) in enumerate(cedu))
    ent = collect(C.mcedugrdlabent)
    mcedugrdlab = Set{K}()
    if !isempty(ent)
        oc = ceduord[ent[1][1]]; og = ordgrd[ent[1][2]]
        for cc in cedu, g in grd
            if ceduord[cc] == oc && ordgrd[g] >= og && ordgrd[g] <= C.yrcyc[cc]
                push!(mcedugrdlab, (cc, g))
            elseif ceduord[cc] > oc && ordgrd[g] <= C.yrcyc[cc]
                push!(mcedugrdlab, (cc, g))
            end
        end
    end
    C.mcedugrdlab = mcedugrdlab
    flab = C.flab
    qfl = ssum(i -> ssum(ff -> C.shif00[i, ff] != 0 ? C.qfins00[i, ff] : 0.0, flab), C.ins)
    if C.sdgmodel
        C.labpartrat00 = qfl / (pop00["agelab"] - ssum(k -> QENR0[k[1], k[2], tmin], mcedugrdlab))
    else
        C.labpartrat00 = qfl / pop00["agelab"]
    end
    LABPARTRAT0 = Par()
    for tt in t
        v = C.labpartrat0[tt]
        LABPARTRAT0[tt] = v == 0 ? C.labpartrat00 : C.labpartrat00 * v / C.labpartrat0[tmin]
    end
    C.labpartrat0t = LABPARTRAT0
    for (P, idx) in ((C.shrlabent0, c), (C.shrlabent20, C.f))
        for x in idx, tt in t
            P[x, tt] == 0 && (P[x, tt] = P[x, tmin])
        end
    end
    EDUQUAL0 = Par()
    for cc in cedu
        v = 1.0; EDUQUAL0[cc, tmin] = v
        for tt in C.tnotmin
            v *= (1 + C.eduqualgrw[cc, tt]); EDUQUAL0[cc, tt] = v
        end
    end
    C.eduqual0 = EDUQUAL0

    # ---------------- logistic functions
    behavlog = C.behavlog
    sdgscen = C.sdgscen
    sdgelas = C.sdgelas
    ordt1 = C.ordt1
    alpha_educe = Par(); phi_edu0 = Par()
    for b in behavlog, cc in c
        SHREDU00[b, cc] != 0 && (alpha_educe[b, cc] = 1.0)       # EDUQUAL00 = 1
    end
    for (k, v) in sdgelas.d
        k[1] in C.behav && (phi_edu0[k...] = v)
    end
    C.alpha_educe = alpha_educe
    sdgkeyindic = C.sdgkeyindic
    SDGVAL00 = Par()
    for s in C.sdg
        sdgkeyindic[s, "baseyr"] != 0 && (SDGVAL00[s] = sdgkeyindic[s, "baseyr"])
    end
    for s in C.sdg
        (C.sdgmodel && !(s in C.p0) && SDGVAL00[s] == 0) && throw(DataError("missing base-year value (sdgkeyindic) for SDG $s"))
    end
    C.sdgval00 = SDGVAL00
    alpha_sdgce = Par(); phi_sdg0 = Par()
    for s in C.sdgstd
        alpha_sdgce[s] = 1.0
    end
    ext_sdg = copy(C.ext_sdg0)
    for s in C.watar; ext_sdg[s] = 100; end
    for s in C.sanar; ext_sdg[s] = 100; end
    for (k, v) in sdgelas.d
        (k[1] in C.sdgstd && k[2] == "dummy") && (phi_sdg0[k[1], k[3]] = v)
    end
    ext_edu = Par()
    for cc in cedu
        ext_edu["prom", cc] = 1; ext_edu["grdcont", cc] = 1
    end
    for cc in C.cedup1
        ext_edu["neting1", cc] = 1; ext_edu["grdcont", cc] = 0
    end
    # target-year growth paths of determinants (sdgscent at the target year = sdgscen)
    trgyr = Dict{Tuple{String,String},String}()
    for k in C.trgyrsdg
        trgyr[(k[1], k[2])] = k[3]
    end
    for (k, v) in sdgscen.d
        haskey(trgyr, (k[1], k[2])) || throw(DataError("missing target year (trgyrsdg) for $(k[1]), $(k[2])"))
    end
    # inflection points (data1 defaults + template <iso>-sdg-data2.inc)
    inflpt_edu = Par(); inflpt_sdg = Par()
    for b in behavlog, cc in c
        SHREDU00[b, cc] != 0 && (inflpt_edu[b, cc] = 0.9)
    end
    for s in C.sdg
        any(k -> k[1] == s, keys(sdgscen.d)) && (inflpt_sdg[s] = 1)
    end
    for s in C.u5mr; inflpt_sdg[s] = 1.1; end
    for s in C.matmr; inflpt_sdg[s] = 1.1; end
    for s in C.watar; inflpt_sdg[s] = 0.95; end
    for s in C.sanar; inflpt_sdg[s] = 0.95; end

    alpha_sdg = Par(); beta_sdg = Par(); gamma_sdg = Par()
    for s in C.sdgstd
        trg = sdgscen[s, "dummy", "goal"]
        trg == 0 && throw(DataError("missing goal (sdgscen) for SDG $s"))
        ty = get(trgyr, (s, "dummy"), "")
        ty in C.t || throw(DataError("target year $ty for $s outside the simulation years"))
        ztrg = alpha_sdgce[s] * sprod(ac -> phi_sdg0[s, ac] != 0 ? sdgscen[s, "dummy", ac]^phi_sdg0[s, ac] : 1.0,
                                       unique(k[2] for k in keys(phi_sdg0.d) if k[1] == s))
        a_, b_, g_ = _logist_calib(SDGVAL00[s], ext_sdg[s], trg, inflpt_sdg[s], 1.0, ztrg)
        alpha_sdg[s] = a_; beta_sdg[s] = b_; gamma_sdg[s] = g_
    end
    alpha_edu = Par(); beta_edu = Par(); gamma_edu = Par()
    for b in behavlog, cc in cedu
        SHREDU00[b, cc] == 0 && continue
        trg = sdgscen[b, cc, "goal"]
        trg == 0 && throw(DataError("missing goal (sdgscen) for education $b, $cc"))
        acs = unique(k[3] for k in keys(phi_edu0.d) if k[1] == b && k[2] == cc)
        ztrg = alpha_educe[b, cc] * sprod(ac -> phi_edu0[b, cc, ac] != 0 ? sdgscen[b, cc, ac]^phi_edu0[b, cc, ac] : 1.0, acs)
        a_, b2, g_ = _logist_calib(SHREDU00[b, cc], ext_edu[b, cc], trg, inflpt_edu[b, cc], 1.0, ztrg)
        alpha_edu[b, cc] = a_; beta_edu[b, cc] = b2; gamma_edu[b, cc] = g_
    end
    C.alpha_sdg = alpha_sdg; C.beta_sdg = beta_sdg; C.gamma_sdg = gamma_sdg
    C.alpha_edu = alpha_edu; C.beta_edu = beta_edu; C.gamma_edu = gamma_edu
    C.phi_sdg0 = phi_sdg0; C.phi_edu0 = phi_edu0; C.alpha_sdgce = alpha_sdgce
    C.ext_sdg = ext_sdg; C.ext_edu = ext_edu
    C.inflpt_edu = inflpt_edu; C.inflpt_sdg = inflpt_sdg
    signadj = Par()
    for s in C.u5mr; signadj[s] = -1; end
    for s in C.matmr; signadj[s] = -1; end
    for s in C.watar; signadj[s] = 1; end
    for s in C.sanar; signadj[s] = 1; end
    C.signadj = signadj
    C
end

"""
Calibrate a logistic function v = ext + alpha/(1+exp(gamma + beta*z)) to the base value v00 at z00 and the target
value trg at ztrg, with the inflection point gamma = -beta*p*z00 (LOGCALIBSDG / LOGCALIBEDU with fixed phi).
Solves for beta from the starting value 1 (as PATH does from BETA.L = 1).
"""
function _logist_calib(v00, ext, trg, p, z00, ztrg)
    A(β) = (v00 - ext) * (1 + exp(β * z00 * (1 - p)))
    g(β) = ext + A(β) / (1 + exp(β * (ztrg - p * z00))) - trg
    β = 1.0
    for it in 1:200
        h = 1e-7 * max(1.0, abs(β))
        gv = g(β)
        abs(gv) < 1e-12 * max(1.0, abs(trg)) && break
        d = (g(β + h) - g(β - h)) / (2h)
        step = -gv / d
        # damped Newton
        λ = 1.0
        while λ > 1e-8
            βn = β + λ * step
            if isfinite(g(βn)) && abs(g(βn)) < abs(gv)
                β = βn
                break
            end
            λ /= 2
        end
        λ <= 1e-8 && error("logistic calibration did not converge (v00=$v00, trg=$trg)")
    end
    abs(g(β)) > 1e-8 * max(1.0, abs(trg)) && error("logistic calibration did not converge (v00=$v00, trg=$trg)")
    γ = -β * p * z00
    α = A(β)
    (α, β, γ)
end
