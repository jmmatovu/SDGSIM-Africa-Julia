# Calibration, part 1: translation of data1.gms (defaults), data2.gms + the dataset include files (<iso>-general-data2.inc,
# <iso>-sdg-data2.inc: identical template for all GTAP datasets, hard-coded here) and the SAM treatment at the
# start of mod.gms (netting of capital-account payments, scaling, balancing with sambal.inc).
# Only the features used by the datasets are ported; unsupported features stop with an error (check_supported).
#
# Naming: all GAMS parameter names in lower case (C.qfins0 = QFINS0); C is an NS name space.

"SAM with cached row/column totals."
mutable struct SAMData
    d::Dict{Tuple{String,String},Float64}
    acc::Vector{String}
    row::Dict{String,Float64}
    col::Dict{String,Float64}
end
(s::SAMData)(i::AbstractString, j::AbstractString) = get(s.d, (i, j), 0.0)
function settotals!(s::SAMData)
    s.row = Dict{String,Float64}(); s.col = Dict{String,Float64}()
    for ((i, j), v) in s.d
        s.row[i] = get(s.row, i, 0.0) + v
        s.col[j] = get(s.col, j, 0.0) + v
    end
    s
end
srow(s::SAMData, i) = get(s.row, i, 0.0)   # sam(i,'total')  (receipts, row total)
scol(s::SAMData, j) = get(s.col, j, 0.0)   # sam('total',j)  (outlays, column total)
function setsam!(s::SAMData, i, j, v)
    if v == 0
        delete!(s.d, (i, j))
    else
        s.d[(i, j)] = v
    end
end

struct UnsupportedFeature <: Exception
    msg::String
end
Base.showerror(io::IO, e::UnsupportedFeature) = print(io, "SDGSIM: unsupported dataset feature: ", e.msg)

"Data check that stops a run (as ABORT in GAMS)."
struct DataError <: Exception
    msg::String
end
Base.showerror(io::IO, e::DataError) = print(io, "SDGSIM data error: ", e.msg)

const _SETS1 = ["t11", "t1", "t2", "tminrep", "tmaxrep", "tpovdata", "a", "aprv", "aagr", "aind", "aindmin", "aindman",
    "asernongov", "c", "cagr", "cind", "cindmin", "cindman", "csernongov", "f", "flab", "fcap", "fcapgov", "fcapgovinf2",
    "ins", "h", "hrur", "insgov", "insngov", "insrow", "tacd", "tax", "taximp", "taxcom", "taxact", "taxexp", "capins",
    "ced", "cencet", "ghg", "insngo", "intdomrow", "tace", "tacm", "taxva", "taxvac", "subcom", "capfin", "fcapgovinf",
    "hpovcpi", "inv", "dstk", "sdg", "p0", "u5mr", "matmr", "watar", "sanar", "cedu", "cedup1", "cedus", "cedut", "grd",
    "prmngr", "aces"]

function check_supported(D::SDGData)
    for s in ("taxva", "taxvac", "subcom", "insngo", "intdomrow", "capfin", "ced", "cencet", "ghg", "fcapgovinf")
        isempty(getset(D, s)) || throw(UnsupportedFeature("set $s is not empty (not used by the GTAP datasets, not ported)"))
    end
    m = getmset(D, "mapaggreg")
    any(k -> k[1] != k[2], m) && throw(UnsupportedFeature("SAM aggregation (mapaggreg) is not ported"))
    nothing
end

"""
    prepare(D) -> C

Sets and data after data1/data2 (with the dataset template includes) and the SAM treatment of mod.gms
(netting, scaling, balancing). Returns the name space C.
"""
function prepare(D::SDGData)
    check_supported(D)
    C = NS()
    C.D = D
    for s in _SETS1
        setproperty!(C, Symbol(s), getset(D, s))
    end
    for (k, v) in D.msets
        setproperty!(C, Symbol(k), v)
    end
    for (k, v) in D.pars
        k == "sam" && continue
        setproperty!(C, Symbol(k), copy(v))
    end
    for s in ("mfcapinv", "mactinv", "mfacnest", "mapaggreg", "mhpov", "trgyrsdg", "mchdc", "mflabc", "mwageprem",
              "mcedugrdlabent")
        haskey(C, Symbol(s)) || setproperty!(C, Symbol(s), Set{K}())
    end
    C.sdgmodel = haskey(D.pars, "sdgkeyindic") || !isempty(getset(D, "sdg"))
    C.hh = C.h

    haskey(D.pars, "sam") || throw(DataError("no SAM in the general-data workbook"))
    S = SAMData(Dict{Tuple{String,String},Float64}(), String[], Dict(), Dict())
    for (k, v) in D.pars["sam"].d
        v == 0 && continue
        S.d[(k[1], k[2])] = v
    end
    accset = Set{String}()
    for (i, j) in keys(S.d)
        push!(accset, i); push!(accset, j)
    end
    S.acc = [x for x in D.uel if x in accset]
    for x in accset
        x in S.acc || push!(S.acc, x)
    end
    # data checks (diagnostics-data.inc): negative cells only where GAMS accepts them
    for ((i, j), v) in S.d
        if v < 0 && !_neg_ok(C, i, j)
            throw(DataError("negative SAM cell sam($i,$j) = $v"))
        end
    end
    # ---------------- netting of capital-account payments (mod.gms, "Data Aggregation")
    capins, insgov, insrow, h = C.capins, C.insgov, C.insrow, C.h
    for ci in capins
        setsam!(S, ci, ci, 0.0)
    end
    for grp in (insrow, h)
        old = copy(S.d)
        os(i, j) = get(old, (i, j), 0.0)
        for ci in capins, cj in capins
            if any(g -> os(ci, g) != 0, insgov) && any(r -> os(cj, r) != 0, grp)
                setsam!(S, ci, cj, os(ci, cj) - os(cj, ci))
            end
        end
        for ci in capins, cj in capins
            if any(g -> S(cj, g) != 0, insgov) && any(r -> S(ci, r) != 0, grp)
                setsam!(S, ci, cj, 0.0)
            end
        end
    end

    # ---------------- scaling (mod.gms "Data Scaling")
    sc = C.scaling0
    for f in C.f
        (sc[f] == 0 && !(f in C.fcap)) && (sc[f] = 1.0)
    end
    sc["qlab"] == 0 && (sc["qlab"] = 1.0)
    sc["sam"] == 0 && (sc["sam"] = 1.0)
    ssam = sc["sam"]; slab = sc["qlab"]
    for k in collect(keys(S.d))
        S.d[k] *= ssam
    end
    for p in (:drf0, :govinv0, :govcapstk00, :fdi0, :dkins0)
        P = getproperty(C, p)
        for k in collect(keys(P.d))
            P.d[k] *= ssam
        end
    end
    qfb = Par()
    for (k, v) in C.qfbase0.d
        f = k[1]
        if f in C.flab
            qfb[k...] = v * slab
        elseif sc[f] != 0
            qfb[k...] = v * sc[f]
        else
            qfb[k...] = v
        end
    end
    C.qfbase = qfb
    for p in (:pop0, :qenr00, :qenrnewoth0)
        P = getproperty(C, p)
        for k in collect(keys(P.d))
            P.d[k] *= slab
        end
    end
    C.govinv = copy(C.govinv0)

    # tax accounts with zero net receipts (positive and negative cells that cancel) carry no revenue; the GAMS
    # reference SAMs contain no cells for them after sambal.inc (e.g. tax-exp of Nigeria), so they are removed
    for tx in C.tax
        cells = [k for k in keys(S.d) if k[1] == tx]
        isempty(cells) && continue
        tot = sum(S.d[k] for k in cells)
        if abs(tot) < 1e-9 * max(1.0, sum(abs(S.d[k]) for k in cells))
            for k in cells
                delete!(S.d, k)
            end
            for k in [k for k in keys(S.d) if k[2] == tx]
                delete!(S.d, k)
            end
        end
    end
    # ---------------- SAM balancing (sambal.inc)
    for k in collect(keys(S.d))
        abs(S.d[k]) < 1e-8 && delete!(S.d, k)
    end
    settotals!(S)
    sumabsdef = sum(abs(srow(S, a) - scol(S, a)) for a in S.acc)
    C.sumabsdef = sumabsdef
    if sumabsdef > 1e-6
        tot = sum(srow(S, a) for a in S.acc)
        if sumabsdef > 0.01 * tot
            worst = sort([(abs(srow(S, a) - scol(S, a)), a) for a in S.acc], rev = true)[1]
            throw(DataError("SAM is not balanced: sum of absolute row-column imbalances = $(round(sumabsdef / ssam, sigdigits=4)) " *
                            "(largest: account $(worst[2]), $(round(worst[1] / ssam, sigdigits=4)))"))
        end
        sam_balance!(S, C)
        settotals!(S)
    end
    C.S = S
    C
end

"Negative SAM cells that GAMS accepts (samlegalneg in diagnostics-data.inc)."
function _neg_ok(C, i, j)
    D = C.D
    S = D.pars["sam"]
    mcap(ci, x) = S[ci, x] != 0
    (i in C.taxva && j in C.a) && return true
    (i in C.taxact && j in C.a) && return true
    ((i in C.taxexp || i in C.taximp || i in C.taxcom) && j in C.c) && return true
    (i in C.capins && j in C.ins && mcap(i, j)) && return true
    (i in C.insgov && j in C.tax) && return true
    (i in C.capins && j in C.capins) && return true        # capgov-capinsdng, capinsd-caprow, invprv1 flows
    (i in C.capfin || j in C.capfin) && return true
    (i in C.inv && j in C.capins) && return true
    (i in C.dstk && j in C.capins) && return true
    (i in C.c && j in C.dstk) && return true
    false
end

"""
SAM balancing of sambal.inc: cross-entropy program (minimise sum COEFF*(log(COEFF+delta) - log(coeff0+delta)))
subject to row = column totals, sum of coefficients = 1 and, for households, savings share = capital-income share
(savcapshr). Solved through its first-order (KKT) conditions as an MCP with PATH. One row-column balance and one
savcapshr equation are redundant and dropped (the primal solution is unchanged).
"""
function sam_balance!(S::SAMData, C)
    acc = S.acc
    settotals!(S)
    irow = Set(acc)
    for a in acc
        if srow(S, a) <= 0
            delete!(irow, a)
            r = srow(S, a); c = scol(S, a)
            for b in acc
                v = S(b, a)
                (v != 0 && r != 0) && (S.d[(b, a)] = v * c / r)
            end
        end
    end
    totw = sum(values(S.d))
    dl = 1e-5
    dl2 = 1e-8 / totw
    cells = [(k, v / totw) for (k, v) in S.d if v > 0 && k[1] in irow && k[2] in irow]
    fixedc = Dict(k => v / totw for (k, v) in S.d if !(v > 0 && k[1] in irow && k[2] in irow))
    n = length(cells)
    idx = Dict(cells[i][1] => i for i in 1:n)
    m = Model(PATHSolver.Optimizer)
    set_silent(m)
    set_attribute(m, "convergence_tolerance", 1e-11)
    set_attribute(m, "major_iteration_limit", 1000)
    @variable(m, x[i = 1:n] >= dl2, start = cells[i][2])
    rows = [a for a in acc if a in irow]
    bal = rows[1:end-1]
    @variable(m, lam[bal], start = 0.0)
    @variable(m, mu, start = 0.0)
    hh = [h for h in C.h if any(ci -> S(ci, h) != 0, C.capins) && any(f -> S(h, f) != 0, C.fcap)]
    shh = hh[1:end-1]
    @variable(m, nu[shh], start = 0.0)
    cval(k) = haskey(idx, k) ? x[idx[k]] : get(fixedc, k, 0.0)
    hhcap = [(ci, h) for h in C.h for ci in C.capins if S(ci, h) != 0]
    hhfac = [(h, f) for h in C.h for f in C.fcap if S(h, f) != 0]
    sav(h) = sum((cval(k) for k in hhcap if k[2] == h); init = AffExpr(0.0))
    kin(h) = sum((cval(k) for k in hhfac if k[1] == h); init = AffExpr(0.0))
    Ssum = sum((cval(k) for k in hhcap); init = AffExpr(0.0))
    Ksum = sum((cval(k) for k in hhfac); init = AffExpr(0.0))
    hhcapS = Set(hhcap); hhfacS = Set(hhfac)
    function dsav(h, k)
        e = AffExpr(0.0)
        (k[2] == h && k in hhcapS) && (e += Ksum)
        k in hhfacS && (e += sav(h))
        (k[1] == h && k in hhfacS) && (e -= Ssum)
        k in hhcapS && (e -= kin(h))
        e
    end
    for i in 1:n
        k = cells[i][1]
        c0 = cells[i][2]
        ex = log(x[i] + dl) - log(c0 + dl) + x[i] / (x[i] + dl) - mu
        (k[2] in bal) && (ex = ex - lam[k[2]])
        (k[1] in bal) && (ex = ex + lam[k[1]])
        for h in shh
            d = dsav(h, k)
            iszero(d) || (ex = ex - nu[h] * d)
        end
        @constraint(m, ex ⟂ x[i])
    end
    for a in bal
        @constraint(m, sum(cval((b, a)) for b in acc) - sum(cval((a, b)) for b in acc) ⟂ lam[a])
    end
    @constraint(m, sum(x) + sum(values(fixedc); init = 0.0) - 1.0 ⟂ mu)
    for h in shh
        @constraint(m, sav(h) * Ksum - kin(h) * Ssum ⟂ nu[h])
    end
    optimize!(m)
    termination_status(m) == MOI.LOCALLY_SOLVED ||
        throw(DataError("SAM balancing (cross-entropy, sambal.inc) failed: $(termination_status(m))"))
    for i in 1:n
        S.d[cells[i][1]] = value(x[i]) * totw
    end
    S
end
