# GTAP 11b (2017) SAM of one region -> SDGSIM/MAMS "raw" SAM (US$ million, 2017).  Port of gtap_sam.py.
#
# Source: data/gtap/GSAM.csv = the rows of D:\EDIP\Data\MRIO\GTAP\gtapsam\GSAM.csv for the 38 African regions (lines
# copied verbatim). Account treatment (see gtap_sam.py):
#   a_<i> -> a-<s>; d_/m_<i> -> c-<s>; Land, NatRes -> f-land; UnSkLab -> f-labn; SkLab -> f-labsk; Capital -> f-capprv;
#   tssd_/tssm_ (sales taxes) -> tax-com via the commodity column; tee_ -> tax-exp; tmm_ -> tax-imp; tprd_, tfe_ -> tax-act;
#   tinc_ -> tax-dir (paid by households); ww_/otp_/wtp_/atp_ -> row; REGHOUS removed; PRIV -> HH; GOVT -> gov;
#   SAVINV -> INV and savings accounts. Depreciation is paid to households and saved by them.

using LinearAlgebra
using CSV, DataFrames

const SAMD = Dict{Tuple{String,String},Float64}

# aggregation of the 65 GTAP sectors: code, description, class, GTAP sectors
const AGG = [
    ("cere", "cereals (paddy, wheat, other grains)", "agr", "pdr wht gro"),
    ("vegf", "vegetables, fruit, nuts, roots", "agr", "v_f"),
    ("ocrp", "oil seeds, sugar crops, fibres, other crops", "agr", "osd c_b pfb ocr"),
    ("lvst", "livestock and animal products", "agr", "ctl oap rmk wol"),
    ("frst", "forestry", "agr", "frs"),
    ("fish", "fishing", "agr", "fsh"),
    ("ogas", "coal, crude oil and gas", "min", "coa oil gas"),
    ("omin", "other mining", "min", "oxt"),
    ("food", "food, beverages and tobacco", "man", "cmt omt vol mil pcr sgr ofd b_t"),
    ("text", "textiles, apparel, leather", "man", "tex wap lea"),
    ("wood", "wood, paper and printing", "man", "lum ppp"),
    ("petr", "petroleum and coal products", "man", "p_c"),
    ("chem", "chemicals, pharmaceuticals, rubber and plastics", "man", "chm bph rpp"),
    ("metl", "minerals and metals", "man", "nmm i_s nfm fmp"),
    ("mach", "machinery, equipment and vehicles", "man", "ele eeq ome mvh otn"),
    ("omnf", "other manufacturing", "man", "omf"),
    ("elec", "electricity and gas distribution", "util", "ely gdt"),
    ("watr", "water supply", "util", "wtr"),
    ("cons", "construction", "cons", "cns"),
    ("trad", "trade", "ser", "trd"),
    ("hotl", "accommodation and food services", "ser", "afs"),
    ("tran", "transport and storage", "ser", "otp wtp atp whs"),
    ("comm", "communication", "ser", "cmn"),
    ("finc", "finance and insurance", "ser", "ofi ins"),
    ("real", "real estate and dwellings", "ser", "rsa dwe"),
    ("busi", "business services", "ser", "obs"),
    ("osrv", "other services (incl. recreation)", "ser", "ros"),
    ("admn", "public administration and defence", "gov", "osg"),
    ("educ", "education", "gov", "edu"),
    ("heal", "health and social work", "gov", "hht"),
]
const G2S = Dict(g => s for (s, _, _, gs) in AGG for g in split(gs))
const SDESC = Dict(s => d for (s, d, _, _) in AGG)
const SCLASS = Dict(s => k for (s, _, k, _) in AGG)

const _GSAM = Ref{Any}(nothing)

"""GTAP-SAM rows of all regions: Dict region => (r, c, v) vectors (file order)."""
function load_gsam()
    if _GSAM[] === nothing
        df = CSV.read(joinpath(DATA, "gtap", "GSAM.csv"), DataFrame; types=[String, String, String, Float64])
        rename!(df, [:r, :c, :reg, :v])
        d = Dict{String,DataFrame}()
        for g in groupby(df, :reg; sort=false)
            d[g.reg[1]] = DataFrame(g)
        end
        _GSAM[] = d
    end
    return _GSAM[]
end
gsam(reg) = load_gsam()[reg]

function mapacc(x::AbstractString)
    startswith(x, "a_") && return "a-" * G2S[x[3:end]]
    (startswith(x, "d_") || startswith(x, "m_")) && return "c-" * G2S[x[3:end]]
    x in ("Land", "NatRes") && return "f-land"
    x == "UnSkLab" && return "f-labn"
    x == "SkLab" && return "f-labsk"
    x == "Capital" && return "f-capprv"
    startswith(x, "tmm_") && return "tax-imp"
    startswith(x, "tee_") && return "tax-exp"
    (startswith(x, "tprd_") || startswith(x, "tfe_")) && return "tax-act"
    startswith(x, "tinc_") && return "tax-dir"
    any(p -> startswith(x, p), ("ww_", "otp_", "wtp_", "atp_")) && return "row"
    x == "PRIV" && return "HH"
    x == "GOVT" && return "gov"
    x == "SAVINV" && return "SAVINV"
    x == "REGHOUS" && return "REGHOUS"
    (startswith(x, "tssd_") || startswith(x, "tssm_")) && return "SALESTAX:" * G2S[x[6:end]]
    error("unknown GTAP account $x")
end

acc!(N, k, v) = (N[k] = get(N, k, 0.0) + v)
popk!(N, k) = pop!(N, k, 0.0)
psum(itr) = foldl(+, itr; init=0.0)          # left-to-right like Python's sum over numpy floats

function totals(N)
    rt, ct = Dict{String,Float64}(), Dict{String,Float64}()
    for ((r, c), v) in N
        rt[r] = get(rt, r, 0.0) + v
        ct[c] = get(ct, c, 0.0) + v
    end
    return rt, ct
end
tget(d, a) = get(d, a, 0.0)

function imbalance(N)
    rt, ct = totals(N)
    out = Dict{String,Float64}()
    for a in union(keys(rt), keys(ct))
        x = tget(rt, a) - tget(ct, a)
        abs(x) > 1e-6 && (out[a] = x)
    end
    return out
end

"""dict (row, col) -> value (US\$ million) for GTAP region reg, plus an info dict"""
function raw_sam(reg)
    k = gsam(reg)
    M = SAMD()
    for (r, c, v) in zip(k.r, k.c, k.v)
        acc!(M, (mapacc(r), mapacc(c)), Float64(v))
    end
    N = SAMD()
    info = Dict{String,Float64}()
    for ((r, c), v) in M
        if startswith(r, "SALESTAX:")
            com = "c-" * split(r, ":")[2]
            acc!(N, (com, c), v)
            acc!(N, ("tax-com", com), v)
        elseif startswith(c, "SALESTAX:")
            acc!(N, (r, "tax-com"), v)
        else
            acc!(N, (r, c), v)
        end
    end
    tinc = psum(v for ((r, c), v) in N if r == "tax-dir")
    dep = psum(v for ((r, c), v) in N if r == "SAVINV" && startswith(c, "f-"))
    for (r, c) in collect(keys(N))
        if startswith(c, "f-") && r in ("tax-dir", "REGHOUS", "SAVINV")
            acc!(N, ("HH", c), pop!(N, (r, c)))
        end
    end
    acc!(N, ("tax-dir", "HH"), tinc)
    info["income_tax"] = tinc
    info["depreciation"] = dep
    for (r, c) in collect(keys(N))
        if r == "REGHOUS" && startswith(c, "tax-")
            acc!(N, ("gov", c), pop!(N, (r, c)))
        end
    end
    for (r, c) in collect(keys(N))
        (c == "REGHOUS" || r == "REGHOUS") && pop!(N, (r, c))
    end
    rowsav = psum(v for ((r, c), v) in N if r == "SAVINV" && c == "row")
    pop!(N, ("SAVINV", "row"), nothing)
    for (r, c) in collect(keys(N))
        if c == "SAVINV" && haskey(N, (r, c))
            acc!(N, (r, "INV"), pop!(N, (r, c)))
        end
    end
    pop!(N, ("SAVINV", "SAVINV"), nothing)
    for (r, c) in collect(keys(N))
        r == c && pop!(N, (r, c))
    end
    info["rowsav"] = rowsav
    rt, ct = totals(N)
    hh_sav = tget(rt, "HH") - tget(ct, "HH")
    gov_sav = tget(rt, "gov") - tget(ct, "gov")
    acc!(N, ("SAV", "HH"), hh_sav)
    acc!(N, ("SAV", "gov"), gov_sav)
    acc!(N, ("SAV", "row"), rowsav)
    acc!(N, ("INV", "SAV"), hh_sav + gov_sav + rowsav)
    rt, ct = totals(N)
    info["inv_gap"] = tget(rt, "INV") - tget(ct, "INV")
    return SAMD(k => v for (k, v) in N if abs(v) > 0), info
end

"""Drops cells below rel * (total of the matrix), then restores exact balance by a weighted least-squares adjustment
x_ij = x0_ij + |x0_ij| (l_i - l_j)."""
function clean_and_balance(N::SAMD; rel=2e-6, keep=())
    tot = psum(abs(v) for v in values(N))
    thr = rel * tot
    N = SAMD(k => v for (k, v) in N if abs(v) >= thr || k in keep)
    acc = sort!(collect(union(Set(r for (r, c) in keys(N)), Set(c for (r, c) in keys(N)))))
    ix = Dict(a => i for (i, a) in enumerate(acc))
    n = length(acc)
    for it in 1:5
        rt, ct = totals(N)
        d = [tget(rt, a) - tget(ct, a) for a in acc]
        maximum(abs, d) < 1e-9 * tot && break
        L = zeros(n, n)
        for ((r, c), v) in N
            w = abs(v)
            i, j = ix[r], ix[c]
            i == j && continue
            L[i, i] += w
            L[j, j] += w
            L[i, j] -= w
            L[j, i] -= w
        end
        lam = pinv(L) * (-d)                 # minimum-norm least-squares solution (as numpy lstsq)
        N = SAMD((r, c) => v + abs(v) * (lam[ix[r]] - lam[ix[c]]) for ((r, c), v) in N)
    end
    return N
end
