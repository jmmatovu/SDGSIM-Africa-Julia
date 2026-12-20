# mod.gms: automated set definitions and parameter calibration (sections "SAM corrections and automated set
# definitions" and "Parameter definitions"). Statement order follows mod.gms.

_has(s::Set{K}, k...) = (k in s)
_any(f, it) = any(f, it)

function calibrate_params!(C::NS)
    S = C.S
    sam(i, j) = S(i, j)
    a, c, f, ins, h = C.a, C.c, C.f, C.ins, C.h
    insgov, insrow, flab, fcap, fcapgov = C.insgov, C.insrow, C.flab, C.fcap, C.fcapgov
    capins, inv, dstk, tax = C.capins, C.inv, C.dstk, C.tax
    taximp, taxexp, taxcom, taxact = C.taximp, C.taxexp, C.taxcom, C.taxact
    tacd, tace, tacm = C.tacd, C.tace, C.tacm
    acnt = S.acc
    hh = C.h                                   # hh = h - insngo (insngo empty)
    C.hh = hh

    # ---------------- time sets (data1.gms)
    t1, t2 = C.t1, C.t2
    t = t2
    C.t = t
    tmin = first(t)
    tnotmin = GSet(t.els[2:end])
    C.tmin = tmin; C.tnotmin = tnotmin
    C.tmin2 = length(t) >= 2 ? t[2] : ""
    C.tmin3 = length(t) >= 3 ? t[3] : ""
    prev = Dict{String,String}(t[i] => t[i-1] for i in 2:length(t))
    C.prev = prev
    ordt1 = Dict(x => i for (i, x) in enumerate(t1))
    C.ordt1 = ordt1
    C.tsolnb = ordt1[last(t)] - ordt1[tmin]
    isempty(C.tminrep) && (C.tminrep = GSet([tmin]))
    isempty(C.tmaxrep) && (C.tmaxrep = GSet([last(t)]))

    # ---------------- 3784: SAM correction for exportables with negligible domestic sales
    for cc in c
        x = ssum(aa -> sam(aa, cc), a) - (ssum(r -> sam(cc, r), insrow) - ssum(tx -> sam(tx, cc), taxexp) - ssum(tx -> sam(tx, cc), tace))
        if abs(x) < 1e-6 && any(r -> sam(cc, r) != 0, insrow)
            for r in insrow
                setsam!(S, cc, r, ssum(aa -> sam(aa, cc), a) + ssum(tx -> sam(tx, cc), taxexp) + ssum(tx -> sam(tx, cc), tace))
            end
        end
    end
    for x in acnt
        setsam!(S, x, x, 0.0)
    end
    settotals!(S)
    ROW(x) = srow(S, x); COL(x) = scol(S, x)

    # ---------------- institution and account sets
    C.insd = minus(ins, insrow)
    insdng = GSet(collect(h))              # insdng(h) + insngo
    C.insdng = insdng
    insng = GSet(vcat(collect(h), collect(insrow)))
    C.insng = insng
    insnh = sub(ins, x -> x in insgov || x in insrow)
    C.insnh = insnh
    C.insdnh = sub(ins, x -> x in insgov)
    C.hurb = sub(h, x -> !isempty(C.hrur) && !(x in C.hrur))
    taxdir = sub(tax, tx -> any(ff -> sam(tx, ff) != 0, f) || any(i -> sam(tx, i) != 0, ins))
    C.taxdir = taxdir
    capinsdng = sub(capins, ci -> any(i -> sam(ci, i) != 0, insdng))
    C.capinsdng = capinsdng
    capgov = sub(capins, ci -> any(i -> sam(ci, i) != 0, insgov))
    caprow = sub(capins, ci -> any(i -> sam(ci, i) != 0, insrow))
    C.capgov = capgov; C.caprow = caprow
    mcapins = Set{K}((ci, i) for ci in capins for i in ins if sam(ci, i) != 0)
    C.mcapins = mcapins
    mfcapinv = C.mfcapinv
    invprv = sub(inv, iv -> (any(ci -> sam(iv, ci) != 0, capinsdng) || any(ci -> sam(iv, ci) != 0, caprow)) &&
                           !any(fg -> (fg, iv) in mfcapinv, fcapgov))
    C.invprv = invprv
    mactinv = C.mactinv
    for aa in a, iv in invprv
        if any(ff -> (ff, iv) in mfcapinv && sam(ff, aa) != 0, f)
            push!(mactinv, (aa, iv))
        end
    end
    C.invgov = sub(inv, iv -> any(ci -> sam(iv, ci) != 0, capgov) && !(iv in invprv))
    C.fcapngo = sub(fcap, ff -> !(ff in fcapgov) && !any(x -> sam(ff, x) != 0, acnt))
    isempty(C.fcapngo) || throw(UnsupportedFeature("NGO capital (fcapngo) is not ported"))

    # factor sets
    fexog = sub(f, ff -> !(ff in flab || ff in fcap || any(fp -> (fp, ff) in C.mfacnest, f)))
    C.sdgmodel && (fexog = minus(fexog, flab))
    C.fexog = fexog
    C.fcapprv = minus(fcap, fcapgov)
    fcapprv1 = sub(fcap, ff -> !(ff in fcapgov) &&
                              ssum(aa -> sam(ff, aa), a) >= smax(fp -> ssum(aa -> sam(fp, aa), a), minus(fcap, fcapgov)))
    C.fcapprv1 = fcapprv1
    mfcapgova = Set{K}((fg, aa) for fg in fcapgov for aa in a if any(iv -> (fg, iv) in mfcapinv && (aa, iv) in mactinv, inv))
    C.mfcapgova = mfcapgova
    fvafn = sub(f, ff -> ssum(aa -> sam(ff, aa), a) != 0 && !(ff in fcapgov))
    C.fvafn = fvafn
    C.fvafncap = inter(fcap, fvafn)
    C.fvanotvafn = sub(f, ff -> ssum(aa -> sam(ff, aa), a) != 0 && !(ff in fvafn))
    mfcapgovc = Set{K}((fg, cc) for fg in fcapgov for cc in c if any(aa -> (fg, aa) in mfcapgova && sam(aa, cc) != 0, a))
    C.mfcapgovc = mfcapgovc
    fcapgovinf2 = C.fcapgovinf2
    C.fcapgovser = sub(fcapgov, fg -> !(fg in fcapgovinf2))
    isempty(C.fcapgovser) || throw(UnsupportedFeature("government service capital outside fcapgovinf2 (DKGOVDEF1/2) is not ported"))
    C.cinf = GSet(String[])
    C.cinf2 = sub(c, cc -> any(fg -> (fg, cc) in mfcapgovc, fcapgovinf2))

    # factor nest
    mfa2 = Set{K}()
    for ff in f, fp in f, aa in a
        (sam(ff, aa) != 0 && (ff, fp) in C.mfacnest) && push!(mfa2, (ff, fp, aa))
    end
    for _ in 1:2
        new = Set{K}()
        for ff in f, fp in f, aa in a
            if any(fpp -> (fpp, ff, aa) in mfa2, f) && (ff, fp) in C.mfacnest
                push!(new, (ff, fp, aa))
            end
        end
        union!(mfa2, new)
    end
    C.mfa2 = mfa2
    fagg = sub(f, ff -> any(k -> k[2] == ff, mfa2))
    C.fagg = fagg
    mfagg = Set{K}()
    for ff in f, fp in f, aa in a
        if (ff, fp, aa) in mfa2 || any(fg -> (fg, fp, aa) in mfa2 && (ff, fg, aa) in mfa2, fagg)
            push!(mfagg, (ff, fp, aa))
        end
    end
    C.mfagg = mfagg
    C.fdis = sub(f, ff -> ssum(aa -> sam(ff, aa), a) != 0 && !(ff in fcapgov))
    mfa = Set{K}()
    for ff in f, aa in a
        if sam(ff, aa) != 0 && !any(fp -> (ff, fp, aa) in mfa2, f) && !(ff in fcapgov)
            push!(mfa, (ff, aa))
        end
    end
    for ff in f, aa in a
        if !((ff, aa) in mfa) && any(fp -> (fp, ff, aa) in mfa2, f) && !any(fp -> (ff, fp, aa) in mfa2, f)
            push!(mfa, (ff, aa))
        end
    end
    C.mfa = mfa
    C.faggtop = sub(f, ff -> any(aa -> (ff, aa) in mfa, a))

    # commodity sets
    cd = sub(c, cc -> ssum(aa -> sam(aa, cc), a) - (ssum(r -> sam(cc, r), insrow) - ssum(tx -> sam(tx, cc), taxexp) -
                                                    ssum(tx -> sam(tx, cc), tace)) > 1e-6)
    C.cd = cd
    ce = sub(c, cc -> any(r -> sam(cc, r) != 0, insrow) || cc in C.cencet)
    C.ce = ce
    C.cecet = sub(ce, cc -> !(cc in C.cencet))
    C.cecet0 = C.cecet
    cm = sub(c, cc -> any(r -> sam(r, cc) != 0, insrow))
    C.cm = cm
    C.cmarm = cm
    C.ct = sub(c, cc -> any(x -> sam(cc, x) != 0, tacd) || any(x -> sam(cc, x) != 0, tace) || any(x -> sam(cc, x) != 0, tacm))

    # SDG sets
    mchdc = C.mchdc
    for cc in c
        any(cp -> (cc, cp) in mchdc, c) && push!(mchdc, (cc, cc))
    end
    sdgscen = C.sdgscen
    sdg = C.sdg
    C.sdgstd = sub(sdg, s -> !isempty(recs(sdgscen, s, nothing, nothing)))
    msdgstd = Set{K}((s, cc) for s in sdg for cc in c if !isempty(recs(sdgscen, s, nothing, cc)))
    C.msdgstd = msdgstd
    for cc in c
        if !(any(cp -> (cc, cp) in mchdc, c) || any(cp -> (cp, cc) in mchdc, c)) && (cc in C.cedu || any(s -> (s, cc) in msdgstd, sdg))
            push!(mchdc, (cc, cc))
        end
    end
    C.csdg = sub(c, cc -> any(s -> (s, cc) in msdgstd, sdg))
    # chd(ac)$SUM(c, mchdc(ac,c)): first index in c (all mchdc first elements are commodities)
    C.chd = GSet(unique([k[1] for k in sort(collect(mchdc), by = k -> (ord(c, k[1]), ord(c, k[2])))]))
    C.sdgsing = GSet(String[])
    C.msdgdual = Set{K}()
    C.cedunp1 = minus(C.cedu, C.cedup1)
    behav = GSet(["neting1", "prom", "grdcont", "grdexit", "rep", "dropout"])
    C.behav = behav
    C.behavlog = GSet(["prom", "grdcont", "neting1"])
    mbehavres = Set{K}([("rep", "prom"), ("dropout", "prom"), ("grdexit", "grdcont")])
    C.mbehavres = mbehavres
    behavres = sub(behav, b -> any(bp -> (b, bp) in mbehavres, behav))
    C.behavres = behavres
    C.mbehavres2 = Set{K}((b, bp) for b in behavres for bp in behavres if any(l -> (b, l) in mbehavres && (bp, l) in mbehavres, C.behavlog))
    C.insngovagg = GSet(["ngovagg"]); C.insgovagg = GSet(["govagg"])
    ceduord = Dict(x => i for (i, x) in enumerate(C.cedu))
    C.cedumax = isempty(C.cedu) ? GSet() : GSet([last(C.cedu)])
    C.grdcont010 = Par(); C.demot010 = Par()
    for x in C.cedu, y in C.cedu
        ceduord[x] - ceduord[y] == 1 && (C.grdcont010[x, y] = 1)
        ceduord[y] - ceduord[x] == 1 && (C.demot010[x, y] = 1)
    end

    # education grade structure (data2.gms)
    grd = C.grd
    ordgrd = Dict(x => i for (i, x) in enumerate(grd))
    C.ordgrd = ordgrd
    mcedugrd = Set{K}((cc, g) for cc in C.cedu for g in grd if ordgrd[g] <= C.yrcyc[cc])
    C.mcedugrd = mcedugrd
    C.mcedugrdmax = Set{K}((cc, g) for (cc, g) in mcedugrd if ordgrd[g] == maximum(ordgrd[gp] for (x, gp) in mcedugrd if x == cc))
    C.mcedugrdmin = Set{K}((cc, g) for (cc, g) in mcedugrd if ordgrd[g] == minimum(ordgrd[gp] for (x, gp) in mcedugrd if x == cc))
    C.mgrdgrd2 = Set{K}((g, gp) for g in grd for gp in grd if any(cc -> (cc, g) in mcedugrd, C.cedu) && ordgrd[g] - ordgrd[gp] == 1)
    C.total = GSet(["total"])
    # SHREDU0 / mbehavresc
    shredu0 = C.shredu0
    C.mbehavresc = Set{K}((b, cc) for b in behavres for cc in c if shredu0[b, cc, tmin] != 0)

    # (tgap / mttx not needed: DKGOVDEF1 not used)

    # ---------------- rule-item sets (data1.gms)
    C.acngovpay = GSet(["trngovrow", "trfacrow", "nffngov", "fdiz", "trrowngov", "dkngov", "dstkngov"])
    C.acngovpayscal = GSet(["trngovrow", "trfacrow", "nffngov", "fdiz", "trrowngov", "dstkngov"])
    acgovspnd = GSet(["trngovgov", "trrowgov", "qgz", "dkgovz", "ktrngovgov", "subcomz"])
    C.acgovspndscal = GSet(["trngovgov", "trrowgov", "ktrngovgov", "subcomz"])
    C.acgovrec = union_set(GSet(["trgovngov", "trgovrow", "ndfgov", "nffgov", "tax-dom"]), tax)
    C.acgovrecscal = union_set(GSet(["trgovngov"]), tax)
    C.taxind = sub(tax, tx -> tx in taxexp || tx in taximp || tx in taxact || tx in taxcom)
    macgovdem = Set{K}()
    for cc in c
        any(g -> sam(cc, g) != 0, insgov) && push!(macgovdem, (cc, cc))
    end
    for ff in fcap
        any(iv -> (ff, iv) in mfcapinv && any(cg -> sam(iv, cg) != 0, capgov), inv) && push!(macgovdem, (ff, ff))
    end
    for x in acgovspnd
        push!(macgovdem, (x, x))
    end
    C.macgovdem = macgovdem
    C.acgovspnd = GSet(vcat(collect(acgovspnd), [k[1] for k in sort(collect(macgovdem), by = k -> k[1]) if !(k[1] in acgovspnd)]))

    # ---------------- GDP, gdpindex (4394)
    GDPNOM00 = ssum(x -> ssum(hx -> sam(x, hx), h), c) + ssum(x -> ssum(hx -> sam(x, hx), h), a) +
               ssum(x -> ssum(g -> sam(x, g), insgov), c) + ssum(x -> ssum(iv -> sam(x, iv), inv), c) +
               ssum(x -> ssum(d -> sam(x, d), dstk), c) + ssum(x -> ssum(r -> sam(x, r), insrow), c) -
               ssum(x -> ssum(r -> sam(r, x), insrow), c)
    C.gdpnom00 = GDPNOM00
    gdpgrw = C.gdpgrw
    gdpindex = Par()
    gdpindex[tmin] = 1.0
    d0 = 1.0
    for tt in tnotmin
        gdpindex[tt] = d0 * (1 + gdpgrw[tt])
        d0 = gdpindex[tt]
    end
    C.gdpindex = gdpindex
    ABSNOM00 = ssum(x -> ssum(hx -> sam(x, hx), h), c) + ssum(x -> ssum(hx -> sam(x, hx), h), a) +
               ssum(x -> ssum(g -> sam(x, g), insgov), c) + ssum(x -> ssum(iv -> sam(x, iv), inv), c) +
               ssum(x -> ssum(d -> sam(x, d), dstk), c)
    C.absnom00 = ABSNOM00

    # ---------------- Frisch (4474 - 4671)
    frisch = C.frisch
    pop0 = C.pop0
    if length(hh) == 1 && pop0[first(hh), tmin] == 0
        pop0[first(hh), tmin] = pop0["total", tmin]
    end
    for x in hh
        pop0[x, tmin] == 0 && throw(DataError("population data (pop0) missing for household $x in the base year"))
    end
    if !any(x -> frisch[x] != 0, hh)
        md = C.miscdata
        md["gdppcdol"] == 0 && throw(DataError("neither frisch nor miscdata('gdppcdol') provided"))
        uscpi = Dict("1970" => 38.8, "2010" => 218.056, "2011" => 224.939, "2012" => 229.594, "2013" => 232.957,
            "2014" => 236.736, "2015" => 237.017, "2016" => 240.007, "2017" => 245.12, "2018" => 251.107, "2019" => 255.657)
        gdppcusd = (GDPNOM00 / pop0["total", tmin]) / md["exr00dol"]
        for x in hh
            ypclcu = ssum(cc -> sam(cc, x), c) / pop0[x, tmin]
            ypcusd = ypclcu / md["exr00dol"] * (GDPNOM00 / ssum(cc -> ssum(y -> sam(cc, y), hh), c)) * (md["gdppcdol"] / gdppcusd)
            ypc70 = ypcusd / (get(uscpi, tmin, 245.12) / uscpi["1970"])
            frisch[x] = -36 * ypc70^(-0.36)
        end
    end

    # diagnostics-data.inc fills
    for x in insdng
        (C.savelas[x] == 0 && any(ci -> sam(ci, x) != 0, capins)) && (C.savelas[x] = EPS)
    end
    for aa in a, tt in tnotmin
        C.tfpexoggrw[aa, tt] == 0 && (C.tfpexoggrw[aa, tt] = C.miscdata["tfpexoggrw"])
    end
    for cc in c
        any(g -> sam(cc, g) != 0, insgov) || continue
        b = C.govspndgrw0[cc, tmin]
        for tt in t
            C.govspndgrw0[cc, tt] == 0 && (C.govspndgrw0[cc, tt] = b != 0 ? b : gdpgrw[tt])
        end
    end
    for ff in f
        any(iv -> (ff, iv) in mfcapinv && any(cg -> sam(iv, cg) != 0, capgov), inv) || continue
        b = C.govspndgrw0[ff, tmin]
        for tt in t
            C.govspndgrw0[ff, tt] == 0 && (C.govspndgrw0[ff, tt] = b != 0 ? b : gdpgrw[tt])
        end
    end
    netprfrat = Par()
    for ff in C.fvafncap
        ssum(aa -> sam(ff, aa), a) != 0 && (netprfrat[ff] = C.miscdata["netprfrat"])
        (netprfrat[ff] < 0.01 || netprfrat[ff] > 0.99) && throw(DataError("miscdata('netprfrat') missing or outside [0.01,0.99]"))
    end
    C.netprfrat = netprfrat
    if C.miscdata["tfplagtrd"] == 0
        throw(DataError("missing value for miscdata('tfplagtrd')"))
    end

    # (4718) ngovpaygdp0 for dstkngov
    if C.ngovpaygdp0["dstkngov", tmin] == 0
        C.ngovpaygdp0["dstkngov", tmin] = ssum(d -> ssum(ci -> sam(d, ci), capinsdng), dstk) / GDPNOM00
    end
    tradelas = C.tradelas
    for cc in c
        (!(cc in ce) || (cc in ce && !(cc in cd))) && (tradelas[cc, "sigmat"] = 0)
        (!(cc in cm) || (cc in cm && !(cc in cd))) && (tradelas[cc, "sigmaq"] = 0)
    end
    for aa in a
        if COL(aa) == 0
            C.prodelasva[aa] = 0
            clear!(C.prodelasva2, nothing, aa)
        end
    end
    prodelasac = C.prodelasac
    for cc in c
        prodelasac[cc] = 8.0                          # template: prodelasac(c) = 8
        ssum(aa -> sam(aa, cc), a) == 0 && (prodelasac[cc] = 0)
    end
    for k in collect(keys(C.leselas1.d))
        sam(k[1], k[2]) == 0 && delete!(C.leselas1.d, k)
    end
    for k in collect(keys(C.pwegrw.d))
        !(k[1] in ce) && delete!(C.pwegrw.d, k)
    end
    for k in collect(keys(C.pwmgrw.d))
        !(k[1] in cm) && delete!(C.pwmgrw.d, k)
    end

    # ---------------- prices and quantities (4796 ff.)
    EXR00 = 1.0
    C.exr00 = EXR00
    psup = 1.0
    PDS00 = Par(); PE00 = Par(); PX00 = Par(); PXAC00 = Par(); PA00 = Par()
    for cc in cd; PDS00[cc] = psup; end
    for cc in ce; PE00[cc] = psup; end
    for cc in c; (cc in cd || cc in ce) && (PX00[cc] = psup); end
    for aa in a, cc in c; sam(aa, cc) != 0 && (PXAC00[aa, cc] = psup); end
    for aa in a; PA00[aa] = 1.0; end
    QA00 = Par(); QVA00 = Par(); PVA00 = Par(); QXAC00 = Par(); QX00 = Par(); QE00 = Par()
    for aa in a
        QA00[aa] = COL(aa) / PA00[aa]
        QVA00[aa] = ssum(ff -> sam(ff, aa), f)
        PVA00[aa] = QVA00[aa] == 0 ? 0.0 : ssum(ff -> sam(ff, aa), f) / QVA00[aa]
    end
    iva0 = Par()
    for aa in a, tt in t
        iva0[aa, tt] = QVA00[aa] / QA00[aa]
    end
    for aa in a, cc in c
        sam(aa, cc) != 0 && (QXAC00[aa, cc] = sam(aa, cc) / PXAC00[aa, cc])
    end
    for cc in c
        x = ssum(aa -> sam(aa, cc), a)
        x != 0 && (QX00[cc] = x / PX00[cc])
        if any(r -> sam(cc, r) != 0, insrow)
            QE00[cc] = (ssum(r -> sam(cc, r), insrow) - ssum(tx -> sam(tx, cc), taxexp) - ssum(tx -> sam(tx, cc), tace)) / PE00[cc]
        end
    end
    qegrw = C.qegrw
    for cc in c, tt in tnotmin
        qegrw[cc, tt] == 0 && (qegrw[cc, tt] = qegrw[cc, C.tmin2])
    end
    for cc in c, tt in t
        (qegrw[cc, tt] == 0 && any(r -> sam(cc, r) != 0, insrow)) && (qegrw[cc, tt] = gdpgrw[tt])
    end
    te00 = Par(); te0 = Par()
    for cc in c
        x = ssum(r -> sam(cc, r), insrow)
        x != 0 && (te00[cc] = ssum(tx -> sam(tx, cc), taxexp) / x)
        for tt in t
            te0[cc, tt] = te00[cc]
        end
    end
    taxrate0 = C.taxrate0
    _taxrate_path!(te0, taxrate0, taxexp, c, t, tmin)
    QD00 = Par(); PDD00 = Par(); PM00 = Par(); QM00 = Par(); PWM00 = Par(); tm00 = Par(); tm0 = Par()
    for cc in cd
        QD00[cc] = QX00[cc] - QE00[cc]
    end
    for cc in c
        QD00[cc] != 0 && (PDD00[cc] = (PDS00[cc] * QD00[cc] + ssum(x -> sam(x, cc), tacd)) / QD00[cc])
    end
    for cc in c
        PM00[cc] = PDD00[cc]
        QD00[cc] == 0 && (PM00[cc] = 1.0)
    end
    for cc in cm
        QM00[cc] = (ssum(r -> sam(r, cc), insrow) + ssum(tx -> sam(tx, cc), taximp) + ssum(x -> sam(x, cc), tacm)) / PM00[cc]
    end
    for cc in c
        QM00[cc] != 0 && (PWM00[cc] = (ssum(r -> sam(r, cc), insrow) / EXR00) / QM00[cc])
        x = ssum(r -> sam(r, cc), insrow)
        x != 0 && (tm00[cc] = ssum(tx -> sam(tx, cc), taximp) / x)
        for tt in t
            tm0[cc, tt] = tm00[cc]
        end
    end
    _taxrate_path!(tm0, taxrate0, taximp, c, t, tmin)
    QQ00 = Par(); PQ00 = Par(); tq00 = Par(); tq0 = Par()
    for cc in c
        (cc in cd || cc in cm) && (QQ00[cc] = QD00[cc] + QM00[cc])
        QQ00[cc] != 0 && (PQ00[cc] = (ROW(cc) - ssum(r -> sam(cc, r), insrow)) / QQ00[cc])
        QQ00[cc] != 0 && (tq00[cc] = ssum(tx -> sam(tx, cc), taxcom) / (PQ00[cc] * QQ00[cc]))
        for tt in t
            tq0[cc, tt] = tq00[cc]
        end
    end
    _taxrate_path!(tq0, taxrate0, taxcom, c, t, tmin)
    # trade margins
    ct = C.ct
    icd0 = Par(); ice0 = Par(); icm0 = Par()
    for x in ct
        shd = ssum(z -> sam(x, z) / COL(z), tacd); she = ssum(z -> sam(x, z) / COL(z), tace); shm = ssum(z -> sam(x, z) / COL(z), tacm)
        for cc in c, tt in t
            QD00[cc] != 0 && (icd0[x, cc, tt] = (shd * ssum(z -> sam(z, cc), tacd) / PQ00[x]) / QD00[cc])
            QE00[cc] != 0 && (ice0[x, cc, tt] = (she * ssum(z -> sam(z, cc), tace) / PQ00[x]) / QE00[cc])
            QM00[cc] != 0 && (icm0[x, cc, tt] = (shm * ssum(z -> sam(z, cc), tacm) / PQ00[x]) / QM00[cc])
        end
    end
    PWE00 = Par()
    for cc in c
        if QE00[cc] != 0
            PWE00[cc] = (PE00[cc] + ssum(x -> PQ00[x] * ice0[x, cc, tmin], ct)) / ((1 - te0[cc, tmin]) * EXR00)
        end
    end
    PWM0 = Par(); PWE0 = Par()
    for cc in c
        d1 = PWM00[cc]; PWM0[cc, tmin] = d1
        d2 = PWE00[cc]; PWE0[cc, tmin] = d2
        for tt in tnotmin
            d1 *= (1 + C.pwmgrw[cc, tt]); PWM0[cc, tt] = d1
            d2 *= (1 + C.pwegrw[cc, tt]); PWE0[cc, tt] = d2
        end
    end
    QE0 = Par()
    for cc in c
        d1 = QE00[cc]; QE0[cc, tmin] = d1
        for tt in tnotmin
            d1 *= (1 + qegrw[cc, tt]); QE0[cc, tt] = d1
        end
    end
    C.qebar0 = copy(QE0)
    # activity taxes
    ta00 = Par(); ta0 = Par()
    for aa in a
        ta00[aa] = ssum(tx -> sam(tx, aa), taxact) / ROW(aa)
        for tt in t
            ta0[aa, tt] = ta00[aa]
        end
    end
    _taxrate_path!(ta0, taxrate0, taxact, a, t, tmin)
    tva00 = Par(); tva0 = Par()      # taxva empty
    theta0 = Par()
    for aa in a, cc in c
        PXAC00[aa, cc] != 0 && (theta0[aa, cc] = ((sam(aa, cc) + ssum(x -> C.shrhome[aa, cc, x] * sam(aa, x), h)) / PXAC00[aa, cc]) / QA00[aa])
    end
    # (subsidies, VAT on demanders: empty sets -> sigmac = tvac = 0)
    QINTA00 = Par(); ica0 = Par(); inta0 = Par(); PINTA00 = Par()
    for aa in a
        QINTA00[aa] = ssum(cc -> PQ00[cc] != 0 ? sam(cc, aa) / PQ00[cc] : 0.0, c)
        for cc in c, tt in t
            (QINTA00[aa] != 0 && PQ00[cc] != 0) && (ica0[cc, aa, tt] = sam(cc, aa) / PQ00[cc] / QINTA00[aa])
        end
        for tt in t
            inta0[aa, tt] = QINTA00[aa] / QA00[aa]
        end
        PINTA00[aa] = ssum(cc -> ica0[cc, aa, tmin] * PQ00[cc], c)
    end
    C.ica00 = Par(Dict((k[1], k[2]) => v for (k, v) in ica0.d if k[3] == tmin))
    # price indices
    cwts = Par(); dwts = Par()
    totc = ssum(cc -> ssum(x -> sam(cc, x), h), c)
    for cc in c, x in h
        sam(cc, x) != 0 && (cwts[cc, x] = sam(cc, x) / totc)
    end
    dden = ssum(cp -> ssum(aa -> sam(aa, cp), a) - (ssum(r -> sam(cp, r), insrow) - ssum(z -> sam(z, cp), tace)), c)
    for cc in c
        dwts[cc] = (ssum(aa -> sam(aa, cc), a) - (ssum(r -> sam(cc, r), insrow) - ssum(z -> sam(z, cc), tace))) / dden
    end
    cpiind = ssum(cc -> ssum(x -> cwts[cc, x] * PQ00[cc], h), c)
    CPI00 = 1.0
    DPI00 = ssum(cc -> dwts[cc] * PDS00[cc], cd)
    # elasticities
    md = C.miscdata
    for aa in a
        C.prodelasva[aa] == 0 && (C.prodelasva[aa] = md["prodelasva"])
    end
    for ff in f, aa in a
        (C.prodelasva2[ff, aa] == 0 && any(fp -> (fp, ff) in C.mfacnest, f)) && (C.prodelasva2[ff, aa] = md["prodelasva2"])
    end
    for aa in a
        COL(aa) == 0 && (C.prodelasva[aa] = 0)
    end
    rho_q = Par(); rho_t0 = Par(); rho_va = Par(); rho_va2 = Par(); rho_ac = Par()
    for cc in c
        (cc in cm && cc in cd) && (rho_q[cc] = 1 / tradelas[cc, "sigmaq"] - 1)
        if cc in C.cecet && cc in cd
            for tt in t
                rho_t0[cc, tt] = 1 / tradelas[cc, "sigmat"] + 1
            end
        end
        prodelasac[cc] != 0 && (rho_ac[cc] = 1 / prodelasac[cc] - 1)
    end
    for aa in a
        rho_va[aa] = 1 / C.prodelasva[aa] - 1
    end
    for ff in f, aa in a
        any(fp -> (fp, ff, aa) in mfa2, f) && (rho_va2[ff, aa] = 1 / C.prodelasva2[ff, aa] - 1)
    end
    delta_ac = Par(); alpha_ac = Par()
    for cc in c
        prodelasac[cc] == 0 && continue
        den = ssum(aa -> sam(aa, cc) != 0 ? PXAC00[aa, cc] * QXAC00[aa, cc]^(1 / prodelasac[cc]) : 0.0, a)
        for aa in a
            sam(aa, cc) != 0 && (delta_ac[aa, cc] = PXAC00[aa, cc] * QXAC00[aa, cc]^(1 / prodelasac[cc]) / den)
        end
        if any(aa -> delta_ac[aa, cc] != 0, a)
            alpha_ac[cc] = QX00[cc] / (ssum(aa -> delta_ac[aa, cc] != 0 ? delta_ac[aa, cc] * QXAC00[aa, cc]^(-rho_ac[cc]) : 0.0, a))^(-1 / rho_ac[cc])
        end
    end

    # ---------------- depreciation, capital (5625 ff.)
    depr0 = Par()
    for ff in fcap, tt in t
        depr0[ff, tt] = C.deprcap[ff, tt]
    end
    for ff in flab, tt in t
        depr0[ff, tt] = C.deprlab[ff, tt]
    end
    for ff in f, tt in t
        depr0[ff, tt] == 0 && (depr0[ff, tt] = depr0[ff, tmin])
    end
    depr00 = Par(Dict((k[1],) => v for (k, v) in depr0.d if k[2] == tmin))
    qfbase = C.qfbase
    for ff in fcap
        g = ssum(aa -> sam(ff, aa), a)
        g == 0 && continue
        qfbase[ff, "total"] = g / (netprfrat[ff] + depr00[ff])
    end
    qf2base = Par()
    for ff in f, x in acnt
        sam(ff, x) == 0 && continue
        if qfbase[ff, x] == 0
            if qfbase[ff, "total"] != 0
                qf2base[ff, x] = qfbase[ff, "total"] * sam(ff, x) / ssum(y -> sam(ff, y), acnt)
            else
                qf2base[ff, x] = sam(ff, x)
            end
        end
    end
    for (k, v) in qfbase.d
        k[2] == "total" && continue
        qf2base[k...] = v
    end
    QF00 = Par()
    for ff in f, aa in a
        qf2base[ff, aa] != 0 && (QF00[ff, aa] = qf2base[ff, aa])
    end
    qfacgrw0 = C.qfacgrw0
    for ff in f, tt in tnotmin
        qfacgrw0[ff, tt] == 0 && (qfacgrw0[ff, tt] = qfacgrw0[ff, C.tmin2])
    end
    for ff in fcap, tt in tnotmin
        qfacgrw0[ff, tt] = gdpgrw[tt]
    end
    QF0 = Par()
    for ff in f, aa in a
        d1 = QF00[ff, aa]; QF0[ff, aa, tmin] = d1
        for tt in tnotmin
            d1 *= (1 + qfacgrw0[ff, tt]); QF0[ff, aa, tt] = d1
        end
    end
    for _ in 1:3
        for ff in f, aa in a, tt in t
            QF0[ff, aa, tt] == 0 && (QF0[ff, aa, tt] = ssum(fp -> (fp, ff, aa) in mfa2 ? QF0[fp, aa, tt] : 0.0, f))
        end
    end
    for ff in f, aa in a
        QF00[ff, aa] = QF0[ff, aa, tmin]
    end
    QFS00 = Par()
    for ff in fvafn
        QFS00[ff] = ssum(aa -> QF00[ff, aa], a)
    end
    # institutional shares in factor income
    shif00 = Par(); shif0 = Par()
    for i in ins, ff in f
        d = ROW(ff) - ssum(tx -> sam(tx, ff), taxdir)
        (ROW(ff) != 0 && d != 0) && (shif00[i, ff] = sam(i, ff) / d)
    end
    for i in ins, ff in f, tt in t
        shif0[i, ff, tt] = shif00[i, ff]
    end
    for ff in f, tt in t
        s = ssum(i -> shif0[i, ff, tt], ins)
        s == 0 && continue
        for i in ins
            shif0[i, ff, tt] != 0 && (shif0[i, ff, tt] = shif0[i, ff, tt] / s)
        end
    end
    uerat00 = C.uerat00
    UERAT0 = Par()
    for ff in f, tt in t
        UERAT0[ff, tt] = uerat00[ff]
    end
    QFINS00 = Par()
    for i in ins, ff in f
        (COL(ff) != 0 && ff in fvafn) && (QFINS00[i, ff] = shif00[i, ff] * QFS00[ff] / (1 - uerat00[ff]))
    end
    # population
    for x in String[]   # insngo empty
    end
    pop00 = Par()
    for (k, v) in pop0.d
        k[2] == tmin && (pop00[k[1]] = v)
    end
    pop00["total"] = ssum(x -> pop00[x], hh)
    QFINS0 = Par()
    for i in ins, ff in f
        (COL(ff) != 0 && ff in fvafn) || continue
        v = QFINS00[i, ff]
        QFINS0[i, ff, tmin] = v
        for tt in tnotmin
            v = v * (1 + qfacgrw0[ff, tt]) + (ff in flab ? 0.0 : C.qfinsadj0[i, ff, tt])
            QFINS0[i, ff, tt] = v
        end
    end
    if !C.sdgmodel
        for tt in t
            s0 = ssum(i -> ssum(ff -> QFINS00[i, ff], flab), ins)
            st = ssum(i -> ssum(ff -> QFINS0[i, ff, tt], flab), ins)
            for i in ins, ff in flab
                QFINS0[i, ff, tt] = QFINS0[i, ff, tt] * (pop0["agelab", tt] * s0 / pop00["agelab"]) / st
            end
        end
    end
    qfinslab0 = Par()
    for i in ins, ff in flab, tt in t
        qfinslab0[i, ff, tt] = QFINS0[i, ff, tt]
    end
    qfhhtot0 = Par()
    for ff in C.fexog
        ff in flab && continue
        v = ssum(x -> QFINS0[x, ff, tmin], hh)
        qfhhtot0[ff, tmin] = v
        for tt in tnotmin
            v *= (1 + qfacgrw0[ff, tt]); qfhhtot0[ff, tt] = v
        end
    end
    # wages
    wfa = Par(); WF00 = Par()
    for ff in f, aa in a
        QF00[ff, aa] != 0 && (wfa[ff, aa] = sam(ff, aa) / QF00[ff, aa])
    end
    for ff in fagg, aa in a
        QF00[ff, aa] != 0 && (wfa[ff, aa] = ssum(fp -> (sam(fp, aa) != 0 && (fp, ff, aa) in mfagg) ? sam(fp, aa) : 0.0, f) / QF00[ff, aa])
    end
    for ff in f
        s1 = ssum(aa -> sam(ff, aa), a); s2 = ssum(aa -> QF00[ff, aa], a)
        (s1 != 0 && s2 != 0) && (WF00[ff] = s1 / s2)
    end
    for ff in fagg
        WF00[ff] = ssum(k -> k[2] == ff ? sam(k[1], k[3]) : 0.0, mfagg) / ssum(aa -> QF00[ff, aa], a)
    end
    PVAAVG00 = ssum(aa -> PVA00[aa] * QVA00[aa], a) / ssum(aa -> QVA00[aa], a)
    phi_wf0 = Par()
    for ff in f, x in ("qhpc", "pva", "erat", "uerat", "cpi")
        C.wfreselas[ff, x] != 0 && (phi_wf0[ff, x] = C.wfreselas[ff, x])
    end
    for ff in flab   # template (general-data2): wfreselas(flab,'qhpc'/'pva'/'erat') = 0
        any(x -> sam(ff, x) != 0, acnt) || continue
        for x in ("qhpc", "pva", "erat")
            phi_wf0[ff, x] = 0
        end
    end
    ueratmin = C.ueratmin
    for ff in f, tt in t
        ueratmin[ff, tt] == 0 && (ueratmin[ff, tt] = ueratmin[ff, tmin])
    end
    WFDIST00 = Par()
    for ff in f, aa in a
        sam(ff, aa) != 0 && WF00[ff] != 0 && (WFDIST00[ff, aa] = wfa[ff, aa] / WF00[ff])
    end
    for ff in fagg, aa in a
        WF00[ff] != 0 && wfa[ff, aa] != 0 && (WFDIST00[ff, aa] = wfa[ff, aa] / WF00[ff])
    end
    fcapprvlowlim = Set{K}((ff, aa) for ff in fvafn for aa in a if ff in fcapprv1 && QF00[ff, aa] != 0)
    C.fcapprvlowlim = fcapprvlowlim
    shropsurp00 = Par()
    for ff in f, aa in a
        (!(ff in fvafn) && sam(ff, aa) != 0) && (shropsurp00[ff, aa] = sam(ff, aa) / (PVA00[aa] * QVA00[aa]))
    end
    # CES value added
    delta_va = Par()
    for aa in a
        den = ssum(fp -> fp in fvafn ? WFDIST00[fp, aa] * WF00[fp] * QF00[fp, aa]^(1 + rho_va[aa]) : 0.0, f)
        for ff in f
            (ff, aa) in mfa || continue
            delta_va[ff, aa] = WFDIST00[ff, aa] * WF00[ff] * QF00[ff, aa]^(1 + rho_va[aa]) / den
        end
    end
    FPRD00 = Par()
    for (ff, aa) in mfa
        FPRD00[ff, aa] = 1.0
    end
    ALPHAVA00 = Par()
    for aa in a
        s = ssum(ff -> delta_va[ff, aa] != 0 ? delta_va[ff, aa] * (FPRD00[ff, aa] * QF00[ff, aa])^(-rho_va[aa]) : 0.0, f)
        s != 0 && (ALPHAVA00[aa] = QVA00[aa] / s^(-1 / rho_va[aa]))
    end
    delta_va2 = Par(); alpha_va200 = Par()
    for (ff, fp, aa) in mfa2
        den = ssum(fpp -> (fpp, fp, aa) in mfa2 ? WFDIST00[fpp, aa] * WF00[fpp] * QF00[fpp, aa]^(1 + rho_va2[fp, aa]) : 0.0, f)
        delta_va2[ff, fp, aa] = WFDIST00[ff, aa] * WF00[ff] * QF00[ff, aa]^(1 + rho_va2[fp, aa]) / den
    end
    for fp in f, aa in a
        any(ff -> (ff, fp, aa) in mfa2, f) || continue
        s = ssum(ff -> (ff, fp, aa) in mfa2 ? delta_va2[ff, fp, aa] * QF00[ff, aa]^(-rho_va2[fp, aa]) : 0.0, f)
        alpha_va200[fp, aa] = QF00[fp, aa] / s^(-1 / rho_va2[fp, aa])
    end
    QINT00 = Par()
    for cc in c, aa in a
        PQ00[cc] != 0 && sam(cc, aa) != 0 && (QINT00[cc, aa] = sam(cc, aa) / PQ00[cc])
    end
    QT00 = Par()
    for x in ct
        QT00[x] = (ssum(z -> sam(x, z), tacd) + ssum(z -> sam(x, z), tace) + ssum(z -> sam(x, z), tacm)) / PQ00[x]
    end
    delta_t0 = Par(); alpha_t0 = Par()
    for cc in C.cecet
        cc in cd || continue
        rt = rho_t0[cc, tmin]
        d = 1 / (1 + PDS00[cc] / PE00[cc] * (QE00[cc] / QD00[cc])^(rt - 1))
        for tt in t
            delta_t0[cc, tt] = d
            r = rho_t0[cc, tt]
            alpha_t0[cc, tt] = QX00[cc] / (d * QE00[cc]^r + (1 - d) * QD00[cc]^r)^(1 / r)
        end
    end
    delta_q0 = Par(); alpha_q0 = Par()
    for cc in c
        (cc in cm && cc in cd) || continue
        pre = (PM00[cc] / PDD00[cc]) * (QM00[cc] / QD00[cc])^(1 + rho_q[cc])
        d = pre / (1 + pre)
        for tt in t
            delta_q0[cc, tt] = d
            alpha_q0[cc, tt] = QQ00[cc] / (d * QM00[cc]^(-rho_q[cc]) + (1 - d) * QD00[cc]^(-rho_q[cc]))^(-1 / rho_q[cc])
        end
    end
    qfpc0 = Par()
    for i in ins, ff in C.fexog, tt in t
        (!(ff in flab) && pop00[i] != 0) && (qfpc0[i, ff, tt] = QFINS00[i, ff] / pop00[i])
    end

    # ---------------- incomes, transfers (6324 ff.)
    YI00 = Par(); YF00 = Par(); YIF00 = Par()
    for i in insdng
        YI00[i] = ROW(i)
    end
    for ff in f
        YF00[ff] = ssum(x -> sam(ff, x), acnt)
    end
    for i in ins, ff in f
        YIF00[i, ff] = sam(i, ff)
    end
    trnsfr00 = Par(); trnsfrpc00 = Par()
    insdnh = C.insdnh
    for x in insdnh, r in insrow
        trnsfr00[x, r] = sam(x, r) / EXR00
    end
    for x in hh, r in insrow
        trnsfrpc00[x, r] = sam(x, r) / (EXR00 * pop00[x])
    end
    for ff in f, r in insrow
        trnsfr00[ff, r] = sam(ff, r) / EXR00
    end
    for x in insdnh, g in insgov
        trnsfr00[x, g] = sam(x, g) / CPI00
    end
    for r in insrow, g in insgov
        trnsfr00[r, g] = sam(r, g) / EXR00
    end
    for x in hh, g in insgov
        trnsfrpc00[x, g] = sam(x, g) / (CPI00 * pop00[x])
    end
    trgrw = Par()
    for g in insgov, r in insrow, tt in t
        sam(g, r) != 0 && (trgrw[g, r, tt] = C.govrecgrw0["trgovrow", tt])
        sam(r, g) != 0 && (trgrw[r, g, tt] = C.govspndgrw0["trrowgov", tt])
    end
    for g in insgov, x in insdng, tt in t
        (sam(g, x) != 0 && trgrw[g, x, tt] == 0) && (trgrw[g, x, tt] = C.govrecgrw0["trgovngov", tt])
    end
    ngp = C.ngovpaygrw0
    for x in insdng, r in insrow, tt in t
        sam(x, r) != 0 && (trgrw[x, r, tt] = ngp["trngovrow", x, r, tt])
        sam(r, x) != 0 && (trgrw[r, x, tt] = ngp["trrowngov", r, x, tt])
    end
    for ff in f, r in insrow, tt in t
        sam(ff, r) != 0 && (trgrw[ff, r, tt] = ngp["trfacrow", ff, r, tt])
    end
    for x in hh, r in insrow, tt in tnotmin
        (sam(x, r) != 0 && trgrw[x, r, tt] == 0) &&
            (trgrw[x, r, tt] = gdpgrw[tt] - (pop0["total", tt] / pop0["total", prev[tt]] - 1))
    end
    for i in ins, ip in ins, tt in t
        (trgrw[i, ip, tt] == 0 && sam(i, ip) != 0) && (trgrw[i, ip, tt] = gdpgrw[tt])
    end
    for ff in f, r in insrow, tt in t
        (trgrw[ff, r, tt] == 0 && sam(ff, r) != 0) && (trgrw[ff, r, tt] = gdpgrw[tt])
    end
    TRNSFR0 = Par(); TRNSFRPC0 = Par()
    for (k, v) in trnsfr00.d
        x = v; TRNSFR0[k..., tmin] = x
        for tt in tnotmin
            x *= (1 + trgrw[k..., tt]); TRNSFR0[k..., tt] = x
        end
    end
    for (k, v) in trnsfrpc00.d
        x = v; TRNSFRPC0[k..., tmin] = x
        for tt in tnotmin
            x *= (1 + trgrw[k..., tt]); TRNSFRPC0[k..., tt] = x
        end
    end
    tf0 = Par()
    for ff in f, tt in t
        COL(ff) != 0 && (tf0[ff, tt] = ssum(tx -> sam(tx, ff), taxdir) / COL(ff))
    end
    _taxrate_path!(tf0, taxrate0, taxdir, f, t, tmin)
    for ff in f, tt in tnotmin
        x = ssum(tx -> taxrate0[tx, ff, tt], taxdir)
        x != 0 && (tf0[ff, tt] = x)
    end
    TRII00 = Par()
    for i in ins, x in insdng
        TRII00[i, x] = sam(i, x)
    end
    TRII0 = Par()
    for (k, v) in TRII00.d
        x = v; TRII0[k..., tmin] = x
        for tt in tnotmin
            x *= (1 + trgrw[k..., tt]); TRII0[k..., tt] = x
        end
    end
    shii00 = Par(); shii0 = Par()
    for i in ins, x in insdng
        sam(i, x) == 0 && continue
        shii00[i, x] = sam(i, x) / (COL(x) - ssum(tx -> sam(tx, x), taxdir) - ssum(ci -> sam(ci, x), capins))
    end
    for (k, v) in shii00.d, tt in t
        shii0[k..., tt] = v
    end
    # savings
    savcalib0 = Par()
    for i in insdng
        savcalib0[i] = 2.0                                         # template
        ssum(ci -> sam(ci, i), capins) < 0 && (savcalib0[i] = 1.0)
    end
    mps0 = Par()
    for x in h                                                   # template: mps0(h,t1)$(t2(t1) AND ORD(t1) EQ 1) = 0.24
        mps0[x, first(t1)] = 0.24
    end
    MPS0 = Par(); MPS00 = Par()
    for i in insdng
        sav = ssum(ci -> (ci, i) in mcapins ? sam(ci, i) : 0.0, capins)
        dispy = COL(i) - ssum(tx -> sam(tx, i), taxdir)
        if savcalib0[i] == 1
            for tt in t
                MPS0[i, tt] = mps0[i, tt] != 0 ? mps0[i, tt] : mps0[i, tmin]
                MPS0[i, tt] == 0 && (MPS0[i, tt] = sav / dispy)
            end
            MPS00[i] = MPS0[i, tmin]
        elseif savcalib0[i] == 2
            MPS00[i] = sav / dispy
            for tt in t
                MPS0[i, tt] = (mps0[i, tt] != 0 && mps0[i, tmin] != 0) ? MPS00[i] * mps0[i, tt] / mps0[i, tmin] : MPS00[i]
            end
        end
    end
    TINS00 = Par(); tinsbar0 = Par()
    for i in insdng
        x = ssum(tx -> sam(tx, i), taxdir)
        x != 0 && (TINS00[i] = x / COL(i))
        for tt in t
            tinsbar0[i, tt] = TINS00[i]
        end
    end
    _taxrate_path!(tinsbar0, taxrate0, taxdir, insdng, t, tmin)
    savtaxadj = C.savtaxadj
    mps010 = Par(); tins010 = Par()
    if any(x -> savtaxadj["mps", x] != 0, h)
        for i in insdng; mps010[i] = savtaxadj["mps", i]; end
    end
    if isempty(mps010)
        for i in insdng; any(ci -> sam(ci, i) != 0, capins) && (mps010[i] = 1); end
    end
    if any(x -> savtaxadj["tins", x] != 0, h)
        for i in insdng; tins010[i] = savtaxadj["tins", i]; end
    end
    if isempty(tins010)
        for i in insdng; any(tx -> sam(tx, i) != 0, taxdir) && (tins010[i] = 1); end
    end
    rho_sav0 = Par()
    for i in ins
        rho_sav0[i] = C.savelas[i]
    end
    mpsbar0 = Par()
    for i in insdng, tt in t
        (pop00[i] != 0 && MPS0[i, tt] != 0) || continue
        mpsbar0[i, tt] = MPS0[i, tt] / ((((1 - TINS00[i]) * YI00[i] / pop00[i])^C.savelas[i]))
    end
    INSSAV00 = Par(); alpha_sav00 = Par()
    for i in insdng
        INSSAV00[i] = ssum(ci -> (ci, i) in mcapins ? sam(ci, i) : 0.0, capins)
        alpha_sav00[i] = (INSSAV00[i] / pop00[i] - MPS00[i] * (1 - TINS00[i]) * YI00[i] / pop00[i]) / CPI00
        abs(alpha_sav00[i]) < 1e-12 && (alpha_sav00[i] = 0)
    end
    # household demand (LES)
    EH00 = Par(); QH00 = Par()
    for x in h
        EH00[x] = ssum(cc -> sam(cc, x), c) + ssum(aa -> sam(aa, x), a)
        for cc in c
            (PQ00[cc] != 0 && sam(cc, x) != 0) && (QH00[cc, x] = sam(cc, x) / PQ00[cc])
        end
    end
    # government
    YG00 = ssum(g -> COL(g), insgov)
    EG00 = YG00 - ssum(ci -> ssum(g -> (ci, g) in mcapins ? sam(ci, g) : 0.0, insgov), capins)
    QG00 = Par(); QG0 = Par()
    for cc in c
        PQ00[cc] != 0 && (QG00[cc] = ssum(g -> sam(cc, g) / PQ00[cc], insgov))
        v = QG00[cc]; QG0[cc, tmin] = v
        for tt in tnotmin
            v *= (1 + C.govspndgrw0[cc, tt]); QG0[cc, tt] = v
        end
    end
    qg010 = Par()
    for cc in c, tt in t
        any(g -> sam(cc, g) != 0, insgov) && (qg010[cc, cc, tt] = 1)
    end
    GSAV00 = ssum(ci -> ssum(g -> (ci, g) in mcapins ? sam(ci, g) : 0.0, insgov), capins)
    # HD services
    mchdins = Set{K}()
    for x in C.chd
        ssum(cc -> (x, cc) in mchdc ? QG00[cc] : 0.0, c) != 0 && push!(mchdins, (x, "govagg"))
        ssum(cc -> (x, cc) in mchdc ? QQ00[cc] - QG00[cc] : 0.0, c) > 1e-6 && push!(mchdins, (x, "ngovagg"))
    end
    C.mchdins = mchdins
    elashd = Par()
    chdces = GSet(String[])          # chdces empty in the datasets (elashd(chdces) template statement has no effect)
    C.chdces = chdces
    C.chdprfsub = sub(C.chd, x -> !(x in chdces))
    QHD0 = Par(); QHDAGG0 = Par()
    for x in C.chd, tt in t
        QHD0[x, "govagg", tt] = ssum(cc -> (x, cc) in mchdc ? QG0[cc, tt] : 0.0, c)
        QHD0[x, "ngovagg", tt] = ssum(cc -> (x, cc) in mchdc ? QQ00[cc] * gdpindex[tt] - QG0[cc, tt] : 0.0, c)
        QHDAGG0[x, tt] = QHD0[x, "govagg", tt] + QHD0[x, "ngovagg", tt]
    end
    QHDAGG00 = Par()
    for x in C.chd
        QHDAGG00[x] = QHDAGG0[x, tmin]
    end
    # LES calibration
    leselas1 = C.leselas1
    for cc in c, x in h
        (sam(cc, x) != 0 && leselas1[cc, x] == 0) && throw(DataError("missing leselas1 for $cc, $x"))
    end
    budshr = Par()
    for x in h
        den = ssum(cp -> sam(cp, x), c) + ssum(ap -> sam(ap, x), a)
        for cc in c
            sam(cc, x) != 0 && (budshr[cc, x] = sam(cc, x) / den)
        end
        any(aa -> sam(aa, x) != 0, a) && throw(UnsupportedFeature("home consumption (sam(a,h)) is not ported"))
    end
    for x in h
        el = ssum(cc -> budshr[cc, x] * leselas1[cc, x], c)
        el == 0 && continue
        for cc in c
            leselas1[cc, x] != 0 && (leselas1[cc, x] = leselas1[cc, x] / el)
        end
    end
    beta_m00 = Par(); beta_m0 = Par(); gamma_m = Par()
    for cc in c, x in h
        beta_m00[cc, x] = budshr[cc, x] * leselas1[cc, x]
        for tt in t
            beta_m0[cc, x, tt] = beta_m00[cc, x]
        end
        if budshr[cc, x] != 0
            gamma_m[cc, x] = (((ssum(cp -> sam(cp, x), c) + ssum(ap -> sam(ap, x), a)) / PQ00[cc]) *
                              (budshr[cc, x] + beta_m00[cc, x] / frisch[x])) / pop00[x]
        end
    end
    for x in h
        sub_ = ssum(cc -> pop00[x] * gamma_m[cc, x] * PQ00[cc], c)
        fr2 = -EH00[x] / (EH00[x] - sub_)
        abs(frisch[x] - fr2) > 1e-6 && throw(DataError("inconsistent LES parameters for $x (Frisch $(frisch[x]) vs $(fr2))"))
    end
    # investment
    QINV00 = Par(); capcomp0 = Par()
    for cc in c, iv in inv
        PQ00[cc] != 0 && sam(cc, iv) != 0 && (QINV00[cc, iv] = sam(cc, iv) / PQ00[cc])
    end
    for ff in fcap
        tot = 0.0
        for cc in c
            v = ssum(iv -> (ff, iv) in mfcapinv && PQ00[cc] != 0 ? sam(cc, iv) / PQ00[cc] : 0.0, inv)
            v != 0 && (capcomp0[cc, ff, tmin] = v; tot += v)
        end
        for cc in c
            capcomp0[cc, ff, tmin] == 0 && continue
            v = capcomp0[cc, ff, tmin] / tot
            for tt in t
                capcomp0[cc, ff, tt] = v
            end
        end
    end
    PK00 = Par()
    for ff in fcap
        PK00[ff] = ssum(cc -> ssum(iv -> (ff, iv) in mfcapinv ? capcomp0[cc, ff, tmin] * PQ00[cc] : 0.0, inv), c)
    end
    qdstg00 = Par(); qdstdng00 = Par()
    for cc in c
        (PQ00[cc] != 0 && any(d -> sam(cc, d) != 0, dstk)) || continue
        qdstg00[cc] = ssum(d -> (sam(cc, d) / ssum(cp -> sam(cp, d), c)) *
                               ssum(ci -> any(g -> sam(ci, g) != 0, insgov) ? sam(d, ci) : 0.0, capins) / PQ00[cc], dstk)
        qdstdng00[cc] = ssum(d -> (sam(cc, d) / ssum(cp -> sam(cp, d), c)) *
                                 ssum(ci -> any(x -> sam(ci, x) != 0, insdng) ? sam(d, ci) : 0.0, capins) / PQ00[cc], dstk)
    end
    qdstg0 = Par(); qdstdng0 = Par()
    for cc in c, tt in t
        qdstg0[cc, tt] = qdstg00[cc]; qdstdng0[cc, tt] = qdstdng00[cc]
    end
    # (dstkngov growth loops need ngovpayrule0('dstkngov',t1) = 1 and ngovpaygrw0 data; ngovpaygrw0 empty)
    FSAV00 = ssum(ci -> ssum(r -> (ci, r) in mcapins ? sam(ci, r) : 0.0, insrow), capins) / EXR00
    fdi00 = Par(); fdi0 = Par()
    for r in insrow
        fdi00[r] = ssum(iv -> ssum(cr -> sam(iv, cr), caprow), inv) / EXR00
    end
    for r in insrow
        fdi0[r, tmin] = fdi00[r]
    end
    let d0 = ssum(r -> fdi00[r], insrow)
        for tt in tnotmin
            for r in insrow
                fdi0[r, tt] = d0 * (1 + ngp["fdiz", "fdiz", r, tt])
            end
            d0 = ssum(r -> fdi0[r, tt], insrow)
        end
    end
    NFFG00 = ssum(ci -> ssum(g -> (ci, g) in mcapins ? ssum(cr -> sam(ci, cr), caprow) : 0.0, insgov), capins) / EXR00
    NFFDNG00 = ssum(ci -> ssum(cr -> sam(ci, cr), caprow), capinsdng) / EXR00
    NDFG00 = ssum(cg -> ssum(ci -> sam(cg, ci), capinsdng), capgov)
    NFFG0 = Par(); NFFDNG0 = Par(); NDFG0 = Par()
    for tt in t
        NFFG0[tt] = NFFG00; NFFDNG0[tt] = NFFDNG00; NDFG0[tt] = NDFG00
    end
    nffggrw = Par(); nffdnggrw = Par(); ndfggrw2 = Par()
    for tt in t
        NFFG00 > 0 && (nffggrw[tt] = C.govrecgrw0["nffgov", tt])
        NFFDNG00 > 0 && (nffdnggrw[tt] = ssum(ci -> ssum(r -> ngp["nffngov", ci, r, tt], insrow), capinsdng))
        NDFG00 != 0 && (ndfggrw2[tt] = C.govrecgrw0["ndfgov", tt])
    end
    for (P, g, v0) in ((NFFG0, nffggrw, NFFG00), (NFFDNG0, nffdnggrw, NFFDNG00), (NDFG0, ndfggrw2, NDFG00))
        isempty(g) && continue
        x = v0
        for tt in tnotmin
            x *= (1 + g[tt]); P[tt] = x
        end
    end
    DRF00 = 0.0
    DRF0 = Par()       # capfin empty -> DRF0 = 0 (unless data)
    for (k, v) in C.drf0.d
        DRF0[k...] = v
    end
    DRF0[tmin] = DRF00
    fsavalt = NFFG00 + NFFDNG00 + ssum(r -> fdi0[r, tmin], insrow) - DRF0[tmin]
    abs(fsavalt - FSAV00) > 1e-5 && throw(DataError("inconsistent foreign savings in the SAM (FSAV00 = $FSAV00, sum of financing = $fsavalt)"))
    for i in ins
        (MPS0[i, tmin] != 0 && i in insdng && !(i in hh)) && (rho_sav0[i] = EPS)
    end
    # investment shares
    gfcfshr0 = Par()
    shrinvcapins(iv, ci) = (s = ssum(ivp -> sam(ivp, ci), inv); s == 0 ? 0.0 : sam(iv, ci) / s)
    for ff in fcap, i in insng
        v = ssum(iv -> (ff, iv) in mfcapinv ? ssum(ci -> (ci, i) in mcapins ? shrinvcapins(iv, ci) : 0.0, capins) : 0.0, inv)
        for tt in t
            gfcfshr0[ff, i, tt] = v
        end
    end
    INVVALDNG00 = ssum(iv -> ssum(ci -> sam(iv, ci), capinsdng), inv)
    INVVAL00 = Par()
    totsavdng = ssum(ci -> ssum(x -> sam(ci, x), insdng), capins)
    for x in insdng
        INVVAL00[x] = INVVALDNG00 * ssum(ci -> sam(ci, x), capins) / totsavdng
    end
    # domestic tax scaling indicators td01 (data1 + template + mod 7486)
    td010 = Par()
    for tx in tax, tt in t
        if any(x -> (x in ins || x in f) && sam(tx, x) != 0, acnt)
            for x in acnt; td010[tx, x, tt] = 1; end
        end
    end
    for tx in vcat(collect(taxcom), collect(taxact)), tt in t
        if any(x -> sam(tx, x) != 0, acnt)
            for x in acnt; td010[tx, x, tt] = 1; end
        end
    end
    for tt in t
        td010["tax-dir", "h-rur", tt] = 1; td010["tax-dir", "h-urb", tt] = 1   # template statements
    end
    for (k, v) in collect(td010.d)
        tx, x, tt = k
        if tx == "taxfac"
            delete!(td010.d, k)
        elseif tx in taxdir
            (!(x in ins) || sam(tx, x) == 0 || !(x in insdng)) && delete!(td010.d, k)
        elseif tx in taxcom
            (!(x in c) || sam(tx, x) == 0) && delete!(td010.d, k)
        elseif tx in taxact
            (!(x in a) || sam(tx, x) == 0) && delete!(td010.d, k)
        end
    end
    # 'tax-dir'/'h-rur' template entries for tax accounts not in the SAM survive only if they are in taxdir
    for (k, v) in collect(td010.d)
        k[1] in tax || delete!(td010.d, k)
    end
    GDPNOMASHR00 = Par()
    let den = ssum(aa -> PVA00[aa] * QVA00[aa], a)
        for aa in a
            GDPNOMASHR00[aa] = PVA00[aa] * QVA00[aa] / den
        end
    end
    GDPREAL00 = GDPNOM00
    # government spending / receipts items
    GOVSPND00 = Par()
    for ff in fcap
        GOVSPND00[ff] = ssum(iv -> (ff, iv) in mfcapinv ? ssum(ci -> ssum(g -> (ci, g) in mcapins ? sam(iv, ci) : 0.0, insgov), capins) : 0.0, inv)
    end
    for cc in c
        GOVSPND00[cc] = ssum(g -> sam(cc, g), insgov)
    end
    GOVSPND00["trngovgov"] = ssum(x -> ssum(g -> sam(x, g), insgov), insdng)
    GOVSPND00["trrowgov"] = ssum(r -> ssum(g -> sam(r, g), insgov), insrow)
    GOVSPND00["qgz"] = ssum(cc -> ssum(g -> sam(cc, g), insgov), c)
    GOVSPND00["dkgovz"] = ssum(iv -> ssum(ci -> ssum(g -> (ci, g) in mcapins ? sam(iv, ci) : 0.0, insgov), capins), inv)
    GOVSPND00["ktrngovgov"] = ssum(ci -> ssum(cg -> sam(ci, cg), capgov), capinsdng)
    GOVSPNDGDP00 = Par(); GOVSPNDABS00 = Par()
    for (k, v) in GOVSPND00.d
        GOVSPNDGDP00[k...] = v / GDPNOM00
        GOVSPNDABS00[k...] = v / ABSNOM00
    end
    acgovspnd_all = unique(vcat(collect(keys(GOVSPND00.d)) .|> first, collect(C.acgovspnd)))
    GOVSPND0 = Par(); GOVSPNDGDP0 = Par(); GOVSPNDABS0 = Par()
    for (P, P00, dat) in ((GOVSPND0, GOVSPND00, Par()), (GOVSPNDGDP0, GOVSPNDGDP00, C.govspndgdp0), (GOVSPNDABS0, GOVSPNDABS00, C.govspndabs0))
        for (k, v) in dat.d
            P[k...] = v
        end
        for x in acgovspnd_all
            P[x, tmin] = P00[x]
            for tt in tnotmin
                (P[x, tt] == 0 && P[x, tmin] != 0) && (P[x, tt] = P00[x])
            end
        end
    end
    GOVREC00 = Par()
    GOVREC00["trgovngov"] = ssum(g -> ssum(x -> sam(g, x), insdng), insgov)
    GOVREC00["trgovrow"] = ssum(g -> ssum(r -> sam(g, r), insrow), insgov)
    GOVREC00["ndfgov"] = ssum(cg -> ssum(ci -> sam(cg, ci), capinsdng), capgov)
    GOVREC00["nffgov"] = ssum(cg -> ssum(cr -> sam(cg, cr), caprow), capgov)
    for tx in tax
        GOVREC00[tx] = ssum(x -> sam(tx, x), acnt)
    end
    GOVREC00["tax-dom"] = ssum(tx -> (tx in taxdir || tx in taxact || tx in taxcom) ? ssum(x -> sam(tx, x), acnt) : 0.0, tax) -
                          ssum(tx -> ssum(ff -> sam(tx, ff), f), taxdir)
    GOVREC0 = Par(); GOVRECGDP00 = Par(); GOVRECABS00 = Par(); GOVRECGDP0 = Par(); GOVRECABS0 = Par()
    for (k, v) in C.govrecgdp0.d; GOVRECGDP0[k...] = v; end
    for (k, v) in C.govrecabs0.d; GOVRECABS0[k...] = v; end
    for (k, v) in GOVREC00.d
        x = k[1]
        for tt in t; GOVREC0[x, tt] = v; end
        GOVRECGDP00[x] = v / GDPNOM00
        GOVRECABS00[x] = v / ABSNOM00
        GOVRECGDP0[x, tmin] = GOVRECGDP00[x]; GOVRECABS0[x, tmin] = GOVRECABS00[x]
        for tt in tnotmin
            (GOVRECGDP0[x, tt] == 0 && GOVRECGDP0[x, tmin] != 0) && (GOVRECGDP0[x, tt] = GOVRECGDP00[x])
            (GOVRECABS0[x, tt] == 0 && GOVRECABS0[x, tmin] != 0) && (GOVRECABS0[x, tt] = GOVRECABS00[x])
        end
    end
    DKNGABS00 = Par(); DKNGGDP00 = Par()
    for ff in fcap
        v = ssum(iv -> (ff, iv) in mfcapinv ? ssum(ci -> (ci in capinsdng || ci in caprow) ? sam(iv, ci) : 0.0, capins) : 0.0, inv)
        DKNGABS00[ff] = v / ABSNOM00
        DKNGGDP00[ff] = v / GDPNOM00
    end
    TRDGDP00 = ssum(cc -> ssum(r -> sam(cc, r) + sam(r, cc), insrow), c) / GDPREAL00
    TRDGDPA00 = Par()
    theta = theta0
    for aa in a
        TRDGDPA00[aa] = ssum(cc -> theta[aa, cc] != 0 ? ssum(r -> sam(cc, r) + sam(r, cc), insrow) : 0.0, c) / (PVA00[aa] * QVA00[aa])
    end
    GDPREALFC00 = GDPNOM00 - ssum(g -> ssum(tx -> sam(g, tx), C.taxind), insgov)
    GDPREALFC0 = Par()
    let x = GDPREALFC00
        GDPREALFC0[tmin] = x
        for tt in tnotmin
            x *= (1 + gdpgrw[tt]); GDPREALFC0[tt] = x
        end
    end
    # non-government payments
    NGOVPAY00 = Par()
    NGOVPAY00["trngovrow"] = ssum(x -> ssum(r -> sam(x, r), insrow), insdng)
    NGOVPAY00["trfacrow"] = ssum(ff -> ssum(r -> sam(ff, r), insrow), f)
    NGOVPAY00["nffngov"] = ssum(ci -> ssum(cr -> sam(ci, cr), caprow), capinsdng)
    NGOVPAY00["fdiz"] = ssum(iv -> ssum(cr -> sam(iv, cr), caprow), invprv)
    NGOVPAY00["trrowfac"] = ssum(r -> ssum(ff -> sam(r, ff), f), insrow)
    NGOVPAY00["trrowngov"] = ssum(r -> ssum(x -> sam(r, x), insdng), insrow)
    NGOVPAY00["dkngov"] = ssum(iv -> ssum(ci -> sam(iv, ci), capinsdng), inv)
    NGOVPAY00["dstkngov"] = ssum(d -> ssum(ci -> sam(d, ci), capinsdng), dstk)
    NGOVPAY00["gcf"] = NGOVPAY00["dkngov"] + NGOVPAY00["dstkngov"]
    NGOVPAY00["demgov"] = ssum(cc -> ssum(g -> sam(cc, g), insgov), c) + ssum(iv -> ssum(cg -> sam(iv, cg), capgov), inv) +
                          ssum(d -> ssum(cg -> sam(d, cg), capgov), dstk)
    NGOVPAY00["trddef"] = ssum(cc -> ssum(r -> sam(r, cc) - sam(cc, r), insrow), c)
    NGOVPAY0 = Par(); NGOVPAYABS00 = Par(); NGOVPAYGDP00 = Par(); NGOVPAYGDP0 = Par(); NGOVPAYABS0 = Par()
    for (k, v) in C.ngovpaygdp0.d; NGOVPAYGDP0[k...] = v; end
    for (k, v) in C.ngovpayabs0.d; NGOVPAYABS0[k...] = v; end
    for (k, v) in NGOVPAY00.d, tt in t
        NGOVPAY0[k[1], tt] = v
    end
    for x in C.acngovpay
        NGOVPAYABS00[x] = NGOVPAY00[x] / ABSNOM00
        NGOVPAYGDP00[x] = NGOVPAY00[x] / GDPNOM00
    end
    for x in keys(NGOVPAY00.d) .|> first
        NGOVPAYGDP0[x, tmin] = NGOVPAYGDP00[x]; NGOVPAYABS0[x, tmin] = NGOVPAYABS00[x]
        for tt in tnotmin
            (NGOVPAYGDP0[x, tt] == 0 && NGOVPAYGDP0[x, tmin] != 0) && (NGOVPAYGDP0[x, tt] = NGOVPAYGDP00[x])
            (NGOVPAYABS0[x, tt] == 0 && NGOVPAYABS0[x, tmin] != 0) && (NGOVPAYABS0[x, tt] = NGOVPAYABS00[x])
        end
    end
    # qfinsadj (shrqfinsloss = 0)
    qfinsadj0 = Par()
    # investment by institution, government capital stocks
    DKINS00 = Par()
    for ff in fcap
        PK00[ff] == 0 && continue
        for g in insgov
            DKINS00[g, ff] = ssum(iv -> (ff, iv) in mfcapinv ? ssum(cg -> sam(iv, cg), capgov) : 0.0, inv) / PK00[ff]
        end
        for r in insrow
            DKINS00[r, ff] = ssum(iv -> (ff, iv) in mfcapinv ? ssum(cr -> sam(iv, cr), caprow) : 0.0, inv) / PK00[ff]
        end
        for x in insdng
            DKINS00[x, ff] = (ssum(iv -> (ff, iv) in mfcapinv ? ssum(ci -> sam(iv, ci), capinsdng) : 0.0, inv) *
                              ssum(ci -> sam(ci, x), capinsdng) / ssum(ci -> ssum(y -> sam(ci, y), insdng), capinsdng)) / PK00[ff]
        end
    end
    DKINS0 = Par()
    for (k, v) in C.dkins0.d; DKINS0[k...] = v * C.scaling0["sam"]; end
    for (k, v) in DKINS00.d
        DKINS0[k..., tmin] = v
    end
    for i in ins, ff in C.fvafncap, tt in t
        DKINS0[i, ff, tt] = DKINS00[i, ff] * gdpindex[tt]
    end
    # government capital stocks
    govcapstock = Par()
    govinv = C.govinv
    t11 = C.t11
    ordt11 = Dict(x => i for (i, x) in enumerate(t11))
    govsergrw = C.govsergrw
    for ff in fcapgov
        govcapstock[ff] = 0
        any(x -> govinv[ff, x] != 0, t11) && any(cc -> (ff, cc) in mfcapgovc && govsergrw[cc] != 0, c) && (govcapstock[ff] = 1)
        any(x -> C.govinvpim[ff, x] != 0, t11) && (govcapstock[ff] = 2)
        C.govcapstk00[ff] != 0 && (govcapstock[ff] = 3)
    end
    for ff in fcapgov
        govcapstock[ff] == 1 || (govcapstock[ff] == 0 && any(g -> DKINS00[g, ff] != 0, insgov) &&
                                 throw(DataError("no data for the government capital stock $ff (govinv0, govinvpim or govcapstk00)")))
    end
    QFINS00g = Par()
    for ff in fcapgov
        govcapstock[ff] == 1 || continue
        yrs = [x for x in t11 if govinv[ff, x] != 0]
        mx = maximum(ordt11[x] for x in yrs); mn = minimum(ordt11[x] for x in yrs)
        govcapnew = ssum(x -> govinv[ff, x] * (1 - depr00[ff])^(mx - ordt11[x]), yrs)
        shrnondepr = (1 - depr00[ff])^(1 + mx - mn)
        # noyrsgovinv(c) = number of investment years related to c (via mfcapinv - mactinv - sam(a,c))
        function noyrsgovinv(cc)
            n = 0
            for fx in fcap, iv in inv, aa in a
                ((fx, iv) in mfcapinv && (aa, iv) in mactinv && sam(aa, cc) != 0) || continue
                n += count(x -> govinv[fx, x] != 0, t11)
            end
            n
        end
        conrat = ssum(cc -> (ff, cc) in mfcapgovc && govsergrw[cc] != 0 ? (1 + govsergrw[cc])^noyrsgovinv(cc) : 0.0, c)
        prehist = govcapnew / (conrat - shrnondepr)
        prehist < 0 && throw(DataError("negative pre-history government capital stock for $ff"))
        base = (prehist * shrnondepr + govcapnew) / PK00[ff]
        base < 0 && throw(DataError("negative base-year government capital stock for $ff"))
        for g in insgov
            any(iv -> (ff, iv) in mfcapinv && any(ci -> (ci, g) in mcapins && sam(iv, ci) != 0, capins), inv) || continue
            QFINS00[g, ff] = base
        end
    end
    for ff in fcapgov, g in insgov
        govcapstock[ff] == 3 && (QFINS00[g, ff] = C.govcapstk00[ff])
    end
    for i in ins, ff in fcapgov
        v = QFINS00[i, ff]
        QFINS0[i, ff, tmin] = v
        i in insgov || continue
        for tt in tnotmin
            v *= (1 + ssum(cc -> (ff, cc) in mfcapgovc ? C.govspndgrw0[cc, tt] : 0.0, c)); QFINS0[i, ff, tt] = v
        end
    end
    for i in ins, ff in fcapgov
        DKINS0[i, ff, tmin] = DKINS00[i, ff]
        i in insgov || continue
        v = DKINS00[i, ff]
        for tt in tnotmin
            C.govspndgrw0[ff, tt] == 0 && continue
            v *= (1 + C.govspndgrw0[ff, tt]); DKINS0[i, ff, tt] = v
        end
    end
    for g in insgov, ff in fcapgov, tt in tnotmin
        C.govspndgrw0[ff, tt] == 0 || continue
        DKINS0[g, ff, tt] = QFINS0[g, ff, tt] * (ssum(cc -> (ff, cc) in mfcapgovc ? C.govspndgrw0[cc, tt] : 0.0, c) + depr00[ff])
    end
    shrdkgov0 = Par()
    for ff in fcapgovinf2, tt in t; shrdkgov0[ff, tt] = 1; end
    DKGOV00 = Par()
    for ff in fcapgov
        DKGOV00[ff] = ssum(g -> DKINS00[g, ff], insgov) / shrdkgov0[ff, tmin]
    end
    QFCAPRED0 = Par()
    for i in ins, ff in fcap, tt in t
        QFCAPRED0[i, ff, tt] = (1 - depr0[ff, tt]) * QFINS0[i, ff, tt]
    end
    C.fintrat = copy(C.fintrat0)
    # TFP and trade weights
    tfplagtrd = md["tfplagtrd"]
    tfptrdwt0 = Par()
    for x in t, y in t1
        d = ordt1[x] - ordt1[y]
        (d >= 0 && d <= tfplagtrd - 1) && (tfptrdwt0[x, y] = 1 / tfplagtrd)
    end
    for x in t
        s = ssum(y -> tfptrdwt0[x, y], t1)
        if s != 1   # weights before the first year go to the first year (ORD(t1p) EQ 1)
            tfptrdwt0[x, first(t1)] = 1 - ssum(y -> y == first(t1) ? 0.0 : tfptrdwt0[x, y], t1)
        end
    end
    for (k, v) in collect(tfptrdwt0.d)
        abs(v) < 1e-6 && delete!(tfptrdwt0.d, k)
    end
    alphavag0 = Par()
    for aa in C.aprv, tt in tnotmin
        alphavag0[aa, tt] = C.tfpexoggrw[aa, tt]
    end
    ALPHAVA20 = Par()
    for aa in a
        ALPHAVA20[aa, tmin] = ALPHAVA00[aa]
    end
    tfp010 = C.tfp010
    if !any(aa -> tfp010[aa, tmin] != 0, a)
        for aa in a
            tfp010[aa, tmin] = aa in C.aprv ? 1.0 : 0.0
        end
    end
    for aa in a, tt in t
        tfp010[aa, tt] == 0 && (tfp010[aa, tt] = tfp010[aa, tmin])
    end
    for (i, tt) in enumerate(t.els)
        i == 1 && continue
        for aa in a
            ALPHAVA20[aa, tt] = ALPHAVA20[aa, t[i-1]] * (1 + alphavag0[aa, t[i-1]])
        end
    end
    tfpelas0 = Par()
    for aa in a, tt in t
        v = C.tfpelastrd0[aa, tt]
        v == 0 && (v = C.tfpelastrd0[aa, tmin])
        tfpelas0[aa, "trdgdp", tt] = v
    end
    # mpcapgov0 / mtfp0 (TFP link to public capital); mfcaptfp(fcap,fcap)$mpcapgov0
    mpcapgov0 = C.mpcapgov0
    mfcaptfp = Set{K}((ff, ff) for ff in fcap if mpcapgov0[ff] != 0)
    mtfp0 = Par()
    for (k, v) in C.mtfp0.d
        any(x -> (x, k[2]) in mfcaptfp, fcap) && (mtfp0[k...] = v)
    end
    for ff in f
        (mpcapgov0[ff] != 0) == any(aa -> mtfp0[aa, ff] != 0, a) ||
            throw(DataError("mpcapgov0 and mtfp0 must both be non-zero or both be zero for $ff"))
    end
    sva = ssum(ff -> ssum(aa -> sam(ff, aa), a), f)
    mpk00 = Par()
    for aa in a, ff in f
        (mpcapgov0[ff] != 0 && mtfp0[aa, ff] != 0) || continue
        mpk00[aa, ff] = mpcapgov0[ff] * (ssum(fp -> sam(fp, aa), f) / sva) * mtfp0[aa, ff]
    end
    for ff in f
        s = ssum(aa -> mpk00[aa, ff], a)
        s == 0 && continue
        for aa in a
            mpk00[aa, ff] != 0 && (mpk00[aa, ff] = mpk00[aa, ff] * mpcapgov0[ff] / s)
        end
    end
    # factor productivity
    fpelas0 = Par()
    for (k, v) in C.fpelas00.d   # fpelas00(sdg,f,a)
        for tt in t
            fpelas0[k[2], k[3], k[1], tt] = v
        end
    end
    fprdbar0 = Par()
    for ff in f, aa in a
        (delta_va[ff, aa] != 0 || any(fp -> delta_va2[ff, fp, aa] != 0, f)) || continue
        v = 1.0; fprdbar0[ff, aa, tmin] = v
        for tt in tnotmin
            v *= (1 + C.fprdbargrw[ff, aa, tt]); fprdbar0[ff, aa, tt] = v
        end
    end
    QHPC00 = (ssum(cc -> ssum(x -> sam(cc, x), hh), c)) / pop00["total"]
    GNEPC00 = (ssum(cc -> ssum(x -> PQ00[cc] * QH00[cc, x], h), c) + ssum(cc -> PQ00[cc] * QG00[cc], c) +
               ssum(cc -> ssum(iv -> PQ00[cc] * QINV00[cc, iv], inv), c) +
               ssum(cc -> PQ00[cc] * qdstg00[cc], c) + ssum(cc -> PQ00[cc] * qdstdng00[cc], c)) / pop00["total"]

    # ---------------- store
    for (n, v) in (:pds00 => PDS00, :pe00 => PE00, :px00 => PX00, :pxac00 => PXAC00, :pa00 => PA00, :qa00 => QA00,
        :qva00 => QVA00, :pva00 => PVA00, :iva0 => iva0, :qxac00 => QXAC00, :qx00 => QX00, :qe00 => QE00, :qe0 => QE0,
        :te00 => te00, :te0 => te0, :qd00 => QD00, :pdd00 => PDD00, :pm00 => PM00, :qm00 => QM00, :pwm00 => PWM00,
        :tm00 => tm00, :tm0 => tm0, :qq00 => QQ00, :pq00 => PQ00, :tq00 => tq00, :tq0 => tq0, :icd0 => icd0, :ice0 => ice0,
        :icm0 => icm0, :pwe00 => PWE00, :pwm0 => PWM0, :pwe0 => PWE0, :ta00 => ta00, :ta0 => ta0, :tva00 => tva00, :tva0 => tva0,
        :theta0 => theta0, :qinta00 => QINTA00, :ica0 => ica0, :inta0 => inta0, :pinta00 => PINTA00, :cwts => cwts, :dwts => dwts,
        :rho_q => rho_q, :rho_t0 => rho_t0, :rho_va => rho_va, :rho_va2 => rho_va2, :rho_ac => rho_ac, :delta_ac => delta_ac,
        :alpha_ac => alpha_ac, :depr0 => depr0, :depr00 => depr00, :qf00 => QF00, :qf0 => QF0, :qfs00 => QFS00, :shif00 => shif00,
        :shif0 => shif0, :uerat0 => UERAT0, :qfins00 => QFINS00, :pop00 => pop00, :qfins0 => QFINS0, :qfinslab0 => qfinslab0,
        :qfhhtot0 => qfhhtot0, :wf00 => WF00, :wfa => wfa, :phi_wf0 => phi_wf0, :wfdist00 => WFDIST00, :shropsurp00 => shropsurp00,
        :delta_va => delta_va, :fprd00 => FPRD00, :alphava00 => ALPHAVA00, :delta_va2 => delta_va2, :alpha_va200 => alpha_va200,
        :qint00 => QINT00, :qt00 => QT00, :delta_t0 => delta_t0, :alpha_t0 => alpha_t0, :delta_q0 => delta_q0, :alpha_q0 => alpha_q0,
        :qfpc0 => qfpc0, :yi00 => YI00, :yf00 => YF00, :yif00 => YIF00, :trnsfr00 => trnsfr00, :trnsfrpc00 => trnsfrpc00,
        :trnsfr0 => TRNSFR0, :trnsfrpc0 => TRNSFRPC0, :tf0 => tf0, :trii00 => TRII00, :trii0 => TRII0, :shii00 => shii00,
        :shii0 => shii0, :mps0 => MPS0, :mps00 => MPS00, :tins00 => TINS00, :tinsbar0 => tinsbar0, :mps010 => mps010,
        :tins010 => tins010, :rho_sav0 => rho_sav0, :mpsbar0 => mpsbar0, :inssav00 => INSSAV00, :alpha_sav00 => alpha_sav00,
        :eh00 => EH00, :qh00 => QH00, :qg00 => QG00, :qg0 => QG0, :qg010 => qg010, :qhd0 => QHD0, :qhdagg0 => QHDAGG0,
        :qhdagg00 => QHDAGG00, :beta_m00 => beta_m00, :beta_m0 => beta_m0, :gamma_m => gamma_m, :budshr => budshr,
        :qinv00 => QINV00, :capcomp0 => capcomp0, :pk00 => PK00, :qdstg00 => qdstg00, :qdstdng00 => qdstdng00, :qdstg0 => qdstg0,
        :qdstdng0 => qdstdng0, :fdi00 => fdi00, :fdi0 => fdi0, :nffg0 => NFFG0, :nffdng0 => NFFDNG0, :ndfg0 => NDFG0, :drf0 => DRF0,
        :gfcfshr0 => gfcfshr0, :invval00 => INVVAL00, :td010 => td010, :gdpnomashr00 => GDPNOMASHR00, :govspnd00 => GOVSPND00,
        :govspndgdp00 => GOVSPNDGDP00, :govspndabs00 => GOVSPNDABS00, :govspnd0 => GOVSPND0, :govspndgdp0 => GOVSPNDGDP0,
        :govspndabs0 => GOVSPNDABS0, :govrec00 => GOVREC00, :govrec0 => GOVREC0, :govrecgdp00 => GOVRECGDP00,
        :govrecabs00 => GOVRECABS00, :govrecgdp0 => GOVRECGDP0, :govrecabs0 => GOVRECABS0, :dkngabs00 => DKNGABS00,
        :dkngdp00 => DKNGGDP00, :trdgdpa00 => TRDGDPA00, :gdprealfc0 => GDPREALFC0, :ngovpay00 => NGOVPAY00, :ngovpay0 => NGOVPAY0,
        :ngovpayabs00 => NGOVPAYABS00, :ngovpaygdp00 => NGOVPAYGDP00, :ngovpaygdp0 => NGOVPAYGDP0, :ngovpayabs0 => NGOVPAYABS0,
        :qfinsadj0 => qfinsadj0, :dkins00 => DKINS00, :dkins0 => DKINS0, :shrdkgov0 => shrdkgov0, :dkgov00 => DKGOV00,
        :qfcapred0 => QFCAPRED0, :tfptrdwt0 => tfptrdwt0, :alphavag0 => alphavag0, :alphava20 => ALPHAVA20, :tfpelas0 => tfpelas0,
        :mtfp0 => mtfp0, :mpk00 => mpk00, :fpelas0 => fpelas0, :fprdbar0 => fprdbar0, :ueratmin => ueratmin, :tfp010 => tfp010,
        :govcapstock => govcapstock, :mpcapgov0 => mpcapgov0, :trgrw => trgrw)
        setproperty!(C, n, v)
    end
    C.dkngabs00 = DKNGABS00
    C.dknggdp00 = DKNGGDP00
    C.exr00 = EXR00; C.cpi00 = CPI00; C.dpi00 = DPI00; C.cpiind = cpiind; C.pvaavg00 = PVAAVG00
    C.eg00 = EG00; C.yg00 = YG00; C.gsav00 = GSAV00; C.fsav00 = FSAV00; C.nffg00 = NFFG00; C.nffdng00 = NFFDNG00
    C.ndfg00 = NDFG00; C.drf00 = DRF00; C.invvaldng00 = INVVALDNG00; C.gdpreal00 = GDPREAL00; C.trdgdp00 = TRDGDP00
    C.gdprealfc00 = GDPREALFC00; C.qhpc00 = QHPC00; C.gnepc00 = GNEPC00; C.absnom00 = ABSNOM00
    C.mfcaptfp = mfcaptfp
    C
end

"Exogenous tax-rate paths (taxrate0 data relative to the base year): x0(i,t) = x0(i,tmin)*rate(t)/rate(tmin)."
function _taxrate_path!(x0::Par, taxrate0::Par, taxset, items, t, tmin)
    for i in items
        base = ssum(tx -> taxrate0[tx, i, tmin], taxset)
        base == 0 && continue
        for tt in t
            x0[i, tt] = x0[i, tmin] * ssum(tx -> taxrate0[tx, i, tt], taxset) / base
        end
    end
end
