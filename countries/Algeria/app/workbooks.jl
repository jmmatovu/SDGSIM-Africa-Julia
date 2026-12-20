# Reader for the SDGSIM Studio input workbooks (<iso>-general-data.xlsx, <iso>-sdg-data.xlsx).
# Layout: "Index" sheet (type, symbol, anchor like "sam!A5", rdim, cdim), "Contents" sheet (descriptions),
# "Sets" sheet (row 2 = set names from column B, elements from row 6), one sheet per parameter
# (row 1 "sym(dims)", row 2 description, row 3 source, header row at the anchor, data below).
# Used by app/mock_sdgsim.jl and by the app's data browser (the documented public API has no symbol accessor).
module SDGWorkbooks

using XLSX

export country_dir, workbook_files, iso_code, symbol_list, symbol_block, read_sets, sam_matrix, build_log_text,
       account_group, ACCOUNT_GROUPS

struct Book
    path::String
    mtime::Float64
    sheets::Dict{String,Matrix{Any}}
    index::Vector{NamedTuple{(:type, :symbol, :sheet, :row, :col, :rdim, :cdim),Tuple{String,String,String,Int,Int,Int,Int}}}
    contents::Dict{String,Tuple{String,String}}   # symbol => (description, source/status)
end

const CACHE = Dict{String,Book}()
const LOCK = ReentrantLock()

country_dir(root::AbstractString, c::AbstractString) = joinpath(root, "countries", c)

function workbook_files(cdir::AbstractString)
    d = joinpath(cdir, "datasets")
    isdir(d) || return String[]
    fs = filter(f -> endswith(lowercase(f), ".xlsx") && !startswith(f, "~\$"), readdir(d))
    # general data first, then sdg data, then anything else
    sort!(fs, by = f -> occursin("general", f) ? 0 : occursin("sdg", f) ? 1 : 2)
    return [joinpath(d, f) for f in fs]
end

function iso_code(cdir::AbstractString)
    for f in workbook_files(cdir)
        m = match(r"^([A-Za-z]{3})-", basename(f))
        m === nothing || return lowercase(m.captures[1])
    end
    return ""
end

col_index(s::AbstractString) = foldl((a, ch) -> 26a + (Int(uppercase(ch)) - 64), collect(s); init = 0)

function parse_anchor(a::AbstractString)
    m = match(r"^'?([^'!]+)'?!\$?([A-Za-z]+)\$?(\d+)", a)
    m === nothing && return nothing
    return (String(m.captures[1]), parse(Int, m.captures[3]), col_index(m.captures[2]))
end

function sheet_matrix(ws)
    dim = XLSX.get_dimension(ws)
    stop = dim.stop
    rng = XLSX.CellRange(XLSX.CellRef(1, 1), stop)
    return XLSX.getdata(ws, rng)
end

cellstr(x) = (x === missing || x === nothing) ? "" : x isa AbstractFloat && isinteger(x) && abs(x) < 1e15 ? string(Int(x)) : strip(string(x))

function read_book(path::AbstractString)::Book
    lock(LOCK) do
        mt = mtime(path)
        b = get(CACHE, path, nothing)
        (b !== nothing && b.mtime == mt) && return b
        sheets = Dict{String,Matrix{Any}}()
        XLSX.openxlsx(path) do xf
            for sn in XLSX.sheetnames(xf)
                try
                    sheets[sn] = sheet_matrix(xf[sn])
                catch
                    sheets[sn] = Matrix{Any}(undef, 0, 0)
                end
            end
        end
        idx = NamedTuple{(:type, :symbol, :sheet, :row, :col, :rdim, :cdim),Tuple{String,String,String,Int,Int,Int,Int}}[]
        if haskey(sheets, "Index")
            M = sheets["Index"]
            for r in 1:size(M, 1)
                size(M, 2) >= 5 || break
                t = cellstr(M[r, 1]); s = cellstr(M[r, 2]); a = cellstr(M[r, 3])
                (t in ("set", "par", "dset") && !isempty(s)) || continue
                p = parse_anchor(a)
                p === nothing && continue
                rd = tryparse(Int, cellstr(M[r, 4])); cd = tryparse(Int, cellstr(M[r, 5]))
                push!(idx, (type = t, symbol = s, sheet = p[1], row = p[2], col = p[3],
                            rdim = something(rd, 1), cdim = something(cd, 0)))
            end
        end
        contents = Dict{String,Tuple{String,String}}()
        if haskey(sheets, "Contents")
            M = sheets["Contents"]
            for r in 1:size(M, 1), c in 1:max(size(M, 2) - 5, 0)
                s = cellstr(M[r, c])
                if !isempty(s) && cellstr(M[r, c+1]) in ("set", "par", "parameter")
                    contents[s] = (cellstr(M[r, c+3]), cellstr(M[r, c+5]))
                end
            end
        end
        b = Book(String(path), mt, sheets, idx, contents)
        CACHE[path] = b
        return b
    end
end

"""All symbols of the input workbooks: Vector of Dicts (symbol, type, file, sheet, dims, description, status)."""
function symbol_list(cdir::AbstractString)
    out = Dict{String,Any}[]
    for f in workbook_files(cdir)
        b = read_book(f)
        for e in b.index
            desc, status = get(b.contents, e.symbol, ("", ""))
            if isempty(desc) && e.type == "par" && haskey(b.sheets, e.sheet) && size(b.sheets[e.sheet], 1) >= 2
                desc = cellstr(b.sheets[e.sheet][2, 1])
            end
            push!(out, Dict{String,Any}("symbol" => e.symbol, "type" => e.type, "file" => basename(f),
                "sheet" => e.sheet, "rdim" => e.rdim, "cdim" => e.cdim, "description" => desc, "status" => status))
        end
    end
    return out
end

"""Read the block of one symbol. Returns Dict with title, description, source, header::Vector{String}, rows::Vector{Vector{Any}}."""
function symbol_block(cdir::AbstractString, sym::AbstractString)
    for f in workbook_files(cdir)
        b = read_book(f)
        for e in b.index
            e.symbol == sym || continue
            M = get(b.sheets, e.sheet, Matrix{Any}(undef, 0, 0))
            if e.type == "set"
                # set column: name in row 2, elements from row 6
                els = String[]
                for r in e.row:size(M, 1)
                    e.col <= size(M, 2) || break
                    s = cellstr(M[r, e.col]); isempty(s) || push!(els, s)
                end
                desc = size(M, 1) >= 3 && e.col <= size(M, 2) ? cellstr(M[3, e.col]) : ""
                return Dict{String,Any}("symbol" => sym, "type" => "set", "title" => "$sym (set)", "description" => desc,
                    "source" => "", "header" => ["element"], "rows" => [Any[x] for x in els], "file" => basename(f))
            end
            title = size(M, 1) >= 1 ? cellstr(M[1, 1]) : sym
            desc = size(M, 1) >= 2 ? cellstr(M[2, 1]) : ""
            src = size(M, 1) >= 3 ? cellstr(M[3, 1]) : ""
            # cdim = 0: the anchor is the first data row (header "label | value" just above it);
            # cdim >= 1: the anchor is the (first) column-header row
            hr = e.cdim == 0 ? e.row - 1 : e.row + e.cdim - 1   # last header row
            header = String[]
            lastc = e.col - 1
            if hr <= size(M, 1)
                for c in e.col:size(M, 2)
                    s = cellstr(M[hr, c])
                    if !isempty(s) || c < e.col + e.rdim
                        lastc = c
                    end
                end
                header = [cellstr(M[hr, c]) for c in e.col:lastc]
            end
            rows = Vector{Any}[]
            for r in (hr+1):size(M, 1)
                labels = [cellstr(M[r, c]) for c in e.col:min(e.col + e.rdim - 1, size(M, 2))]
                all(isempty, labels) && continue
                push!(rows, Any[M[r, c] === missing ? nothing : M[r, c] for c in e.col:lastc])
            end
            return Dict{String,Any}("symbol" => sym, "type" => e.type, "title" => title, "description" => desc,
                "source" => src, "header" => header, "rows" => rows, "file" => basename(f))
        end
    end
    return nothing
end

"""All one-dimensional sets of the workbooks (Sets sheets): name => elements."""
function read_sets(cdir::AbstractString)
    sets = Dict{String,Vector{String}}()
    for f in workbook_files(cdir)
        b = read_book(f)
        M = get(b.sheets, "Sets", nothing)
        (M === nothing || size(M, 1) < 2) && continue
        for c in 2:size(M, 2)
            name = cellstr(M[2, c])
            isempty(name) && continue
            els = String[]
            for r in 6:size(M, 1)
                s = cellstr(M[r, c]); isempty(s) || push!(els, s)
            end
            haskey(sets, name) || (sets[name] = els)
        end
    end
    return sets
end

"""SAM of the general-data workbook: (accounts::Vector{String}, M::Matrix{Float64}, unit::String)."""
function sam_matrix(cdir::AbstractString)
    blk = symbol_block(cdir, "sam")
    blk === nothing && return (String[], zeros(0, 0), "")
    colacc = String.(blk["header"][2:end])
    rowacc = [cellstr(r[1]) for r in blk["rows"]]
    accs = unique(vcat(rowacc, colacc))
    pos = Dict(a => i for (i, a) in enumerate(accs))
    M = zeros(length(accs), length(accs))
    for r in blk["rows"]
        i = pos[cellstr(r[1])]
        for (k, a) in enumerate(colacc)
            v = k + 1 <= length(r) ? r[k+1] : nothing
            v isa Number && (M[i, pos[a]] += Float64(v))
        end
    end
    unit = (m = match(r"\(([^()]*)\)\s*$", blk["description"])) === nothing ? "" : m.captures[1]
    return (accs, M, unit)
end

const ACCOUNT_GROUPS = ["activities", "commodities", "factors", "households", "taxes", "capital", "investment", "other"]

function account_group(a::AbstractString)
    startswith(a, "a-") && return "activities"
    startswith(a, "c-") && return "commodities"
    startswith(a, "f-") && return "factors"
    startswith(a, "h-") && return "households"
    startswith(a, "tax") && return "taxes"
    startswith(a, "cap") && return "capital"
    (startswith(a, "inv") || a == "dstk") && return "investment"
    return "other"
end

function build_log_text(cdir::AbstractString)
    d = joinpath(cdir, "datasets")
    isdir(d) || return ""
    fs = filter(f -> endswith(f, "build-log.txt"), readdir(d))
    isempty(fs) && return ""
    return read(joinpath(d, fs[1]), String)
end

end # module
