# Reading the SDGSIM Studio input workbooks (equivalent of gdxxrw + $LOADDC in data1.gms).
# Layout (written by builder/wbwriter.py): sheet Index lists every symbol (A type, B name, C range, D rdim, E cdim);
# one-dimensional sets are columns of sheet Sets (elements from row 6), other symbols have their own sheet.

"Input data of a country: sets (1-dim ordered), multi-dim sets (tuples) and parameters (sparse)."
struct SDGData
    country::String
    iso::String
    dir::String
    sets::Dict{String,GSet}
    msets::Dict{String,Set{K}}
    pars::Dict{String,Par}
    order::Vector{String}          # symbols in load order
    uel::Vector{String}            # labels in order of first appearance (GAMS universe order)
end

"""
Country base folder. Multi-country layout: ROOT/countries/<c>. Single-country mode (a self-contained country folder):
the folder given by ENV["SDGSIM_COUNTRY_DIR"], or the parent folder of the package if it contains `datasets/`;
then datasets/, scenarios.json, settings.json, results/ and reference/ are directly inside that folder.
All path logic of the package goes through this function.
"""
function country_dir(c::AbstractString = "")
    sc = single_country_dir()
    if sc !== nothing
        (c == "" || c == basename(sc)) || error("single-country mode ($(basename(sc))): unknown country $c")
        return sc
    end
    c == "" && error("country name required")
    joinpath(ROOT_DIR[], "countries", c)
end

"Folder of the single country, or nothing in the multi-country layout."
function single_country_dir()
    e = get(ENV, "SDGSIM_COUNTRY_DIR", "")
    # a trailing separator (e.g. %~dp0 in a batch file) would make basename() empty
    e = rstrip(strip(strip(e), '"'), ['\\', '/'])
    e != "" && return normpath(abspath(e))
    isdir(joinpath(ROOT_DIR[], "datasets")) && return rstrip(normpath(ROOT_DIR[]), ['\\', '/'])
    nothing
end

"Base path (configurable): set_root!(path)."
const ROOT_DIR = Ref(ROOT)
set_root!(p::AbstractString) = (ROOT_DIR[] = normpath(abspath(p)); nothing)

countrydir(c) = country_dir(c)
datadir(c) = joinpath(country_dir(c), "datasets")

function workbook_paths(c)
    d = datadir(c)
    isdir(d) || error("no datasets folder for country $c ($d)")
    fs = readdir(d)
    g = findfirst(f -> endswith(lowercase(f), "-general-data.xlsx") && !startswith(f, "~"), fs)
    s = findfirst(f -> endswith(lowercase(f), "-sdg-data.xlsx") && !startswith(f, "~"), fs)
    g === nothing && error("no <iso>-general-data.xlsx in $d")
    iso = lowercase(split(fs[g], "-")[1])
    (general = joinpath(d, fs[g]), sdg = s === nothing ? nothing : joinpath(d, fs[s]), iso = iso)
end

# ---------------------------------------------------------------- cell helpers
_lab(x) = x === missing || x === nothing ? "" :
          x isa AbstractFloat ? (isinteger(x) ? string(Int(x)) : string(x)) :
          x isa Integer ? string(x) : lowercase(strip(string(x)))
function _val(x)
    (x === missing || x === nothing) && return nothing
    x isa Number && return Float64(x)
    s = lowercase(strip(string(x)))
    s == "" && return nothing
    s in ("eps",) && return EPS
    s in ("inf", "+inf") && return Inf
    s == "-inf" && return -Inf
    s in ("na", "undf") && return nothing
    v = tryparse(Float64, s)
    v === nothing && error("non-numeric cell value '$x'")
    v
end

"Matrix of a sheet with Excel row/column numbering (row 1 = Excel row 1)."
function sheetmatrix(xf, name)
    sh = xf[name]
    dim = XLSX.get_dimension(sh)
    m = sh[:]
    r0 = dim.start.row_number
    c0 = dim.start.column_number
    M = Matrix{Any}(missing, r0 - 1 + size(m, 1), c0 - 1 + size(m, 2))
    M[r0:end, c0:end] .= m
    M
end

_cell(M, r, c) = (r <= size(M, 1) && c <= size(M, 2)) ? M[r, c] : missing

function _parse_range(rng)
    # "Sheet!B6:B166" or "Sheet!A5"
    sh, cells = split(rng, "!")
    m = match(r"^([A-Z]+)(\d+)", uppercase(cells))
    col = 0
    for ch in m.captures[1]
        col = col * 26 + (Int(ch) - Int('A') + 1)
    end
    (String(sh), parse(Int, m.captures[2]), col)
end

"Read one workbook into sets/msets/pars (adds to existing dicts)."
function read_workbook!(path, sets, msets, pars, order, uel)
    xf = XLSX.readxlsx(path)
    ix = sheetmatrix(xf, "Index")
    cache = Dict{String,Matrix{Any}}()
    getm(sh) = get!(() -> sheetmatrix(xf, sh), cache, sh)
    adduel(x) = (x != "" && !(x in uelset) && (push!(uel, x); push!(uelset, x)))
    uelset = Set(uel)
    for r in 2:size(ix, 1)
        typ = _lab(_cell(ix, r, 1))
        typ in ("set", "par") || continue
        name = _lab(_cell(ix, r, 2))
        rng = string(_cell(ix, r, 3))
        rdim = Int(something(_val(_cell(ix, r, 4)), 0.0))
        cdim = Int(something(_val(_cell(ix, r, 5)), 0.0))
        sh, r0, c0 = _parse_range(rng)
        M = getm(sh)
        push!(order, name)
        if typ == "set"
            if rdim + cdim == 1
                els = String[]
                for i in r0:size(M, 1)
                    x = _lab(_cell(M, i, c0))
                    x == "" && continue
                    push!(els, x)
                    adduel(x)
                end
                sets[name] = GSet(els)
            else
                tup = Set{K}()
                for i in r0:size(M, 1)
                    k = Tuple(_lab(_cell(M, i, c0 + j)) for j in 0:rdim-1)
                    all(==(""), k) && continue
                    any(==(""), k) && continue
                    foreach(adduel, k)
                    push!(tup, k)
                end
                msets[name] = tup
            end
        else
            p = Par()
            if rdim == 0 && cdim == 0
                v = _val(_cell(M, r0, c0))
                v === nothing || (p.d[()] = v)
            elseif cdim == 0
                for i in r0:size(M, 1)
                    k = Tuple(_lab(_cell(M, i, c0 + j)) for j in 0:rdim-1)
                    any(==(""), k) && continue
                    v = _val(_cell(M, i, c0 + rdim))
                    (v === nothing || v == 0) && continue
                    foreach(adduel, k)
                    p.d[k] = v
                end
            else  # cdim == 1: header row r0 (column labels from column c0+rdim), data rows from r0+1
                hdr = Tuple{Int,String}[]
                for j in (c0+rdim):size(M, 2)
                    h = _lab(_cell(M, r0, j))
                    h == "" && continue
                    push!(hdr, (j, h))
                    adduel(h)
                end
                for i in r0+1:size(M, 1)
                    k = Tuple(_lab(_cell(M, i, c0 + j)) for j in 0:rdim-1)
                    any(==(""), k) && continue
                    foreach(adduel, k)
                    for (j, h) in hdr
                        v = _val(_cell(M, i, j))
                        (v === nothing || v == 0) && continue
                        p.d[(k..., h)] = v
                    end
                end
            end
            pars[name] = p
        end
    end
    nothing
end

"""
    load_data(c) -> SDGData

Reads the two input workbooks of country `c` (all symbols of the Index sheets), equivalent to gdxxrw and the
\$LOADDC statements of the GAMS version. Labels are converted to lower case.
"""
function load_data(c::AbstractString)
    p = workbook_paths(c)
    sets = Dict{String,GSet}()
    msets = Dict{String,Set{K}}()
    pars = Dict{String,Par}()
    order = String[]
    uel = String[]
    read_workbook!(p.general, sets, msets, pars, order, uel)
    p.sdg === nothing || read_workbook!(p.sdg, sets, msets, pars, order, uel)
    SDGData(String(c), p.iso, countrydir(c), sets, msets, pars, order, uel)
end

getset(D::SDGData, n) = get(D.sets, n, GSet())
getmset(D::SDGData, n) = get(D.msets, n, Set{K}())
getpar(D::SDGData, n) = haskey(D.pars, n) ? copy(D.pars[n]) : Par()

"SAM of the country as a long DataFrame (row, col, value in US\$ million)."
function sam(c::AbstractString)
    D = load_data(c)
    S = D.pars["sam"]
    rows = String[]; cols = String[]; vals = Float64[]
    for (k, v) in sort(collect(S.d), by = x -> x[1])
        push!(rows, k[1]); push!(cols, k[2]); push!(vals, v)
    end
    DataFrame(row = rows, col = cols, value = vals)
end
