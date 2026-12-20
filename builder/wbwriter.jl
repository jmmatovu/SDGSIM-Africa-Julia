# SDGSIM input workbooks: symbol store, Excel writer in the SDGSIM Studio layout (Contents, Index, Sources, Sets, one sheet
# per symbol; assumption values in RED) and a reader that follows the Index sheet the way GDXXRW does.
# Port of SDGSIM-Africa/builder/wbwriter.py (= the WB class of SDGSIM-SierraLeone/src/build_sln_workbooks.py).
# The xlsx files are written directly as OOXML (ZipFile), so styles and layout are fully controlled.

using ZipFile
using Printf

const WB_LOG = String[]
wblog(a...) = (s = join(string.(a), " "); push!(WB_LOG, s); println(s); flush(stdout); s)

# ----------------------------------------------------------------------------- rounding as in Python
"""Python's built-in round(x, n) for a Python float: the exact binary value rounded half-even to n decimals, then the
nearest double."""
function pyround(x::Real, n::Integer)
    x isa Integer && return x
    xf = Float64(x)
    isfinite(xf) || return xf
    r = Rational{BigInt}(xf) * big(10)^n
    q = round(BigInt, r, RoundNearest)          # ties to even
    s = string(abs(q))
    if n > 0
        s = lpad(s, n + 1, '0')
        s = s[1:end-n] * "." * s[end-n+1:end]
    elseif n < 0
        s = s * repeat("0", -n)
    end
    v = parse(Float64, s)
    return (q < 0 || (q == 0 && signbit(xf))) ? -v : v
end

"""round() applied to a numpy float64 (np.round: rint(x * 10^n) / 10^n)."""
function npround(x::Real, n::Integer)
    if n >= 0
        p = 10.0^n
        return round(Float64(x) * p, RoundNearest) / p
    else
        p = 10.0^(-n)
        return round(Float64(x) / p, RoundNearest) * p
    end
end

# ----------------------------------------------------------------------------- symbol store
const Key = Tuple{Vararg{String}}

mutable struct Sym
    name::String
    typ::String            # "set" | "par"
    dims::Vector{String}
    desc::String
    src::String
    assumed::Bool
    keys::Vector{Key}      # insertion order (like an OrderedDict)
    vals::Dict{Key,Any}
    red::Set{Key}
end

tokey(k::Key) = k
tokey(k::AbstractString) = (String(k),)
tokey(k::Tuple) = Tuple(String(x) for x in k)

function add!(s::Sym, key, v=nothing; red::Bool=false)
    k = tokey(key)
    haskey(s.vals, k) || push!(s.keys, k)
    s.vals[k] = v
    red && push!(s.red, k)
    return s
end
add!(s::Sym, key, v, red::Bool) = add!(s, key, v; red=red)

Base.haskey(s::Sym, key) = haskey(s.vals, tokey(key))
Base.get(s::Sym, key, d) = get(s.vals, tokey(key), d)
recs(s::Sym) = ((k, s.vals[k]) for k in s.keys)

mutable struct WB
    title::String
    country::String
    who::String                       # "country data" (Africa) / "Sierra Leone data"
    order::Vector{String}
    syms::Dict{String,Sym}
end
WB(title, country=""; who="country data") = WB(title, country, who, String[], Dict{String,Sym}())

function sym!(W::WB, name, typ, dims, desc, src, assumed::Bool=false)
    s = Sym(name, typ, collect(String, dims), desc, src, assumed, Key[], Dict{Key,Any}(), Set{Key}())
    haskey(W.syms, name) || push!(W.order, name)
    W.syms[name] = s
    return s
end
symbols(W::WB) = (W.syms[n] for n in W.order)

# ----------------------------------------------------------------------------- xlsx writing
# cellXfs: 0 default, 1 text, 2 text+red, 3 red, 4 bold, 5 text+bold, 6 symbol title, 7 source (red), 8 source (grey),
#          9 contents title, 10 italic red, 11 header (white on dark blue)
const ST_TEXT, ST_TEXTRED, ST_RED, ST_BOLD, ST_TEXTBOLD, ST_TITLE, ST_SRCRED, ST_SRCGREY, ST_CTITLE, ST_ITRED, ST_HDR =
    1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11

const STYLES_XML = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<fonts count="9">
<font><sz val="11"/><name val="Calibri"/><family val="2"/></font>
<font><color rgb="FFC00000"/><sz val="11"/><name val="Calibri"/><family val="2"/></font>
<font><b/><sz val="11"/><name val="Calibri"/><family val="2"/></font>
<font><b/><color rgb="FF1F3864"/><sz val="13"/><name val="Calibri"/><family val="2"/></font>
<font><color rgb="FFC00000"/><sz val="8"/><name val="Calibri"/><family val="2"/></font>
<font><color rgb="FF595959"/><sz val="8"/><name val="Calibri"/><family val="2"/></font>
<font><b/><color rgb="FF1F3864"/><sz val="15"/><name val="Calibri"/><family val="2"/></font>
<font><i/><color rgb="FFC00000"/><sz val="11"/><name val="Calibri"/><family val="2"/></font>
<font><b/><color rgb="FFFFFFFF"/><sz val="11"/><name val="Calibri"/><family val="2"/></font>
</fonts>
<fills count="3"><fill><patternFill/></fill><fill><patternFill patternType="gray125"/></fill>
<fill><patternFill patternType="solid"><fgColor rgb="FF1F3864"/><bgColor rgb="FF1F3864"/></patternFill></fill></fills>
<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>
<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
<cellXfs count="12">
<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
<xf numFmtId="49" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>
<xf numFmtId="49" fontId="1" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1"/>
<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>
<xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1"/>
<xf numFmtId="49" fontId="2" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1"/>
<xf numFmtId="0" fontId="3" fillId="0" borderId="0" xfId="0" applyFont="1"/>
<xf numFmtId="0" fontId="4" fillId="0" borderId="0" xfId="0" applyFont="1"/>
<xf numFmtId="0" fontId="5" fillId="0" borderId="0" xfId="0" applyFont="1"/>
<xf numFmtId="0" fontId="6" fillId="0" borderId="0" xfId="0" applyFont="1"/>
<xf numFmtId="0" fontId="7" fillId="0" borderId="0" xfId="0" applyFont="1"/>
<xf numFmtId="0" fontId="8" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/>
</cellXfs>
<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>
</styleSheet>
"""

mutable struct XSheet
    name::String
    cells::Dict{Tuple{Int,Int},Tuple{Any,Int}}   # (row, col) -> (value, style)
    widths::Vector{Pair{Int,Float64}}
    maxrow::Int
end
XSheet(name) = XSheet(name, Dict{Tuple{Int,Int},Tuple{Any,Int}}(), Pair{Int,Float64}[], 0)

function setcell!(ws::XSheet, r::Int, c::Int, v, style::Int=0)
    ws.cells[(r, c)] = (v, style)
    ws.maxrow = max(ws.maxrow, r)
    return nothing
end
setstyle!(ws::XSheet, r, c, style) = (v = get(ws.cells, (r, c), (nothing, 0))[1]; setcell!(ws, r, c, v, style))
appendrow!(ws::XSheet, vals::Vector, style::Int=0) = (r = ws.maxrow + 1; for (j, v) in enumerate(vals)
        (v === nothing || v == "") ? setcell!(ws, r, j, nothing, style) : setcell!(ws, r, j, v, style)
    end; ws.maxrow = r; r)

function collet(n::Int)
    s = ""
    while n > 0
        n, r = divrem(n - 1, 26)
        s = string(Char('A' + r)) * s
    end
    return s
end

xesc(s::AbstractString) = replace(s, "&" => "&amp;", "<" => "&lt;", ">" => "&gt;", "\"" => "&quot;")

fmtnum(v::Integer) = string(v)
function fmtnum(v::AbstractFloat)
    s = string(Float64(v))                      # shortest round-trip representation
    endswith(s, ".0") && (s = s[1:end-2])
    return s
end

function sheet_xml(ws::XSheet, sst::Dict{String,Int}, sstlist::Vector{String})
    io = IOBuffer()
    print(io, """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">""")
    if !isempty(ws.widths)
        print(io, "<cols>")
        for (c, w) in sort(ws.widths; by=first)
            print(io, "<col min=\"$c\" max=\"$c\" width=\"$w\" customWidth=\"1\"/>")
        end
        print(io, "</cols>")
    end
    print(io, "<sheetData>")
    byrow = Dict{Int,Vector{Int}}()
    for (r, c) in keys(ws.cells)
        push!(get!(byrow, r, Int[]), c)
    end
    for r in sort!(collect(keys(byrow)))
        print(io, "<row r=\"$r\">")
        for c in sort!(byrow[r])
            v, st = ws.cells[(r, c)]
            ref = collet(c) * string(r)
            sa = st == 0 ? "" : " s=\"$st\""
            if v === nothing
                st == 0 || print(io, "<c r=\"$ref\"$sa/>")
            elseif v isa AbstractString
                i = get!(sst, v) do
                    push!(sstlist, v)
                    length(sstlist) - 1
                end
                print(io, "<c r=\"$ref\"$sa t=\"s\"><v>$i</v></c>")
            elseif v isa Bool
                print(io, "<c r=\"$ref\"$sa t=\"b\"><v>$(Int(v))</v></c>")
            elseif v isa Real
                print(io, "<c r=\"$ref\"$sa><v>$(fmtnum(v))</v></c>")
            else
                error("cannot write value $(repr(v))")
            end
        end
        print(io, "</row>")
    end
    print(io, "</sheetData></worksheet>")
    return String(take!(io))
end

function save_xlsx(path::AbstractString, sheets::Vector{XSheet})
    sst = Dict{String,Int}()
    sstlist = String[]
    sxml = [sheet_xml(ws, sst, sstlist) for ws in sheets]
    tmp = path * ".tmp"
    w = ZipFile.Writer(tmp)
    function put(name, txt)
        f = ZipFile.addfile(w, name; method=ZipFile.Deflate)
        write(f, txt)
    end
    n = length(sheets)
    put("[Content_Types].xml", """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/><Override PartName="/xl/sharedStrings.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml"/>""" *
        join(["<Override PartName=\"/xl/worksheets/sheet$i.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>" for i in 1:n]) *
        "<Override PartName=\"/docProps/core.xml\" ContentType=\"application/vnd.openxmlformats-package.core-properties+xml\"/><Override PartName=\"/docProps/app.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.extended-properties+xml\"/></Types>")
    put("_rels/.rels", """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/><Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/extended-properties" Target="docProps/app.xml"/></Relationships>""")
    put("docProps/core.xml", """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"><dc:creator>SDGSIM-Africa-Julia builder</dc:creator></cp:coreProperties>""")
    put("docProps/app.xml", """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties"><Application>Microsoft Excel</Application></Properties>""")
    put("xl/workbook.xml", """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><bookViews><workbookView activeTab="0"/></bookViews><sheets>""" *
        join(["<sheet name=\"$(xesc(ws.name))\" sheetId=\"$i\" r:id=\"rId$i\"/>" for (i, ws) in enumerate(sheets)]) * "</sheets></workbook>")
    put("xl/_rels/workbook.xml.rels", """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">""" *
        join(["<Relationship Id=\"rId$i\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet$i.xml\"/>" for i in 1:n]) *
        "<Relationship Id=\"rId$(n+1)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles\" Target=\"styles.xml\"/><Relationship Id=\"rId$(n+2)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings\" Target=\"sharedStrings.xml\"/></Relationships>")
    put("xl/styles.xml", STYLES_XML)
    for (i, x) in enumerate(sxml)
        put("xl/worksheets/sheet$i.xml", x)
    end
    io = IOBuffer()
    print(io, """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="$(length(sstlist))" uniqueCount="$(length(sstlist))">""")
    for s in sstlist
        sp = (startswith(s, " ") || endswith(s, " ") || occursin('\n', s)) ? " xml:space=\"preserve\"" : ""
        print(io, "<si><t$sp>", xesc(s), "</t></si>")
    end
    print(io, "</sst>")
    put("xl/sharedStrings.xml", String(take!(io)))
    close(w)
    mv(tmp, path; force=true)
    return path
end

"""Writes the workbook in the SDGSIM Studio layout (identical to wbwriter.py)."""
function write_wb(W::WB, path::AbstractString)
    con, ix, so, st = XSheet("Contents"), XSheet("Index"), XSheet("Sources"), XSheet("Sets")
    sheets = [con, ix, so, st]
    appendrow!(ix, Any["", "", "", "rdim", "cdim", "values"])
    setcell!(st, 1, 1, "One-dimensional sets (one per column, elements from row 6)")
    setcell!(st, 2, 1, "set"); setcell!(st, 3, 1, "description"); setcell!(st, 4, 1, "domain")
    col = 1
    setcell!(con, 1, 2, "SDGSIM input data - $(W.country) ($(basename(path)))", ST_CTITLE)
    setcell!(con, 2, 2, "Edit the data sheets, save, then use SDGSIM Studio > Data > Compile Excel data.  Values in RED are " *
                        "ASSUMPTIONS / placeholders (template or illustrative values) to be replaced with $(W.who).", ST_ITRED)
    con.maxrow = 3                                           # con.append([])
    appendrow!(con, Any["", "#", "Symbol", "Type", "Dim", "Description", "Records", "Source / status", "Sheet"], ST_HDR)
    appendrow!(so, Any["Symbol", "Description", "Source", "Status"], ST_HDR)
    used = Set(["Contents", "Index", "Sources", "Sets"])
    for (i, s) in enumerate(symbols(W))
        nm = s.name
        d = length(s.dims)
        anyred = s.assumed || !isempty(s.red)
        status = s.assumed ? "ASSUMPTION - replace" : (!isempty(s.red) ? "partly assumed (red cells)" : "data")
        isred(k) = s.assumed || (k in s.red)
        local sheet
        if s.typ == "set" && d == 1
            col += 1
            L = collet(col)
            setcell!(st, 2, col, nm, ST_BOLD)
            setcell!(st, 3, col, s.desc)
            setcell!(st, 4, col, join(s.dims, ","))
            for (j, k) in enumerate(s.keys)
                setcell!(st, 5 + j, col, k[1], isred(k) ? ST_TEXTRED : ST_TEXT)
            end
            appendrow!(ix, Any["set", nm, "Sets!$(L)6:$(L)$(6 + length(s.keys) + 100)", 1, 0, "NoData"])
            sheet = "Sets!" * L
        else
            sh = first(nm, 31)
            while sh in used
                sh = first(sh, 29) * "_" * string(length(used))
            end
            push!(used, sh)
            ws = XSheet(sh)
            push!(sheets, ws)
            setcell!(ws, 1, 1, d > 0 ? "$nm($(join(s.dims, ",")))" : nm, ST_TITLE)
            setcell!(ws, 2, 1, s.desc)
            setcell!(ws, 3, 1, "Source: " * s.src * (anyred ? "   (RED = assumption / placeholder)" : ""), anyred ? ST_SRCRED : ST_SRCGREY)
            if s.typ == "set"
                for j in 1:d
                    setcell!(ws, 5, j, s.dims[j], ST_BOLD)
                end
                for (r, k) in enumerate(s.keys)
                    for j in 1:d
                        setcell!(ws, 5 + r, j, k[j], isred(k) ? ST_TEXTRED : ST_TEXT)
                    end
                end
                appendrow!(ix, Any["set", nm, "$(sh)!A6", d, 0, "NoData"])
            elseif d == 0
                v = get(s.vals, (), nothing)
                setcell!(ws, 5, 1, v, s.assumed ? ST_RED : 0)
                appendrow!(ix, Any["par", nm, "$(sh)!A5", 0, 0])
            elseif d == 1
                setcell!(ws, 4, 1, s.dims[1], ST_BOLD)
                setcell!(ws, 4, 2, "value", ST_BOLD)
                for (r, k) in enumerate(s.keys)
                    setcell!(ws, 4 + r, 1, k[1], ST_TEXT)
                    setcell!(ws, 4 + r, 2, s.vals[k], isred(k) ? ST_RED : 0)
                end
                appendrow!(ix, Any["par", nm, "$(sh)!A5", 1, 0])
            else
                rows = Dict{Key,Int}(); rorder = Key[]
                cols = Dict{String,Int}(); corder = String[]
                for k in s.keys
                    rk = k[1:end-1]
                    haskey(rows, rk) || (rows[rk] = length(rorder); push!(rorder, rk))
                    haskey(cols, k[end]) || (cols[k[end]] = length(corder); push!(corder, k[end]))
                end
                if d == 2 && s.dims[1] == s.dims[2]
                    order = vcat([r[1] for r in rorder], [c for c in corder if !haskey(rows, (c,))])
                    rows = Dict{Key,Int}((a,) => i - 1 for (i, a) in enumerate(order)); rorder = [(a,) for a in order]
                    cols = Dict{String,Int}(a => i - 1 for (i, a) in enumerate(order)); corder = order
                end
                for j in 1:d-1
                    setcell!(ws, 5, j, s.dims[j], ST_BOLD)
                end
                for cl in corder
                    setcell!(ws, 5, d + cols[cl], cl, ST_TEXTBOLD)
                end
                for rk in rorder
                    for j in 1:d-1
                        setcell!(ws, 6 + rows[rk], j, rk[j], ST_TEXT)
                    end
                end
                for k in s.keys
                    setcell!(ws, 6 + rows[k[1:end-1]], d + cols[k[end]], s.vals[k], isred(k) ? ST_RED : 0)
                end
                appendrow!(ix, Any["par", nm, "$(sh)!A5", d - 1, 1])
            end
            sheet = sh
        end
        r = appendrow!(con, Any["", i, nm, s.typ, d, s.desc, length(s.keys), status, sheet])
        anyred && setstyle!(con, r, 8, ST_RED)
        r = appendrow!(so, Any[nm, s.desc, s.src, status])
        anyred && setstyle!(so, r, 4, ST_RED)
    end
    for (ws, widths) in ((con, [2, 5, 18, 8, 5, 60, 9, 26, 14]), (so, [18, 60, 70, 26]))
        for (j, w) in enumerate(widths)
            push!(ws.widths, j => Float64(w))
        end
    end
    push!(ix.widths, 3 => 22.0)
    save_xlsx(path, sheets)
    wblog(@sprintf("written %s (%d symbols)", path, length(W.order)))
    return path
end

# ----------------------------------------------------------------------------- xlsx reading (GDXXRW-like, via Index)
function zipread(path)
    r = ZipFile.Reader(path)
    d = Dict{String,String}()
    for f in r.files
        d[f.name] = String(read(f))
    end
    close(r)
    return d
end

xunesc(s) = replace(s, "&lt;" => "<", "&gt;" => ">", "&quot;" => "\"", "&apos;" => "'", "&amp;" => "&")

function colnum(L)
    n = 0
    for ch in L
        n = 26n + (ch - 'A' + 1)
    end
    return n
end

"""Reads all sheets of an xlsx: Dict sheet => Dict((row,col) => (value, red::Bool))."""
function read_xlsx_cells(path)
    z = zipread(path)
    ss = String[]
    if haskey(z, "xl/sharedStrings.xml")
        for m in eachmatch(r"<si>(.*?)</si>"s, z["xl/sharedStrings.xml"])
            push!(ss, xunesc(join(x[1] for x in eachmatch(r"<t[^>]*>(.*?)</t>"s, m[1]))))
        end
    end
    st = z["xl/styles.xml"]
    fontsxml = match(r"<fonts[^>]*>(.*?)</fonts>"s, st)[1]
    fontred = [m[1] !== nothing && occursin(r"rgb=\"FFC00000\""i, m[1])
               for m in eachmatch(r"<font\b[^>]*?(?:/>|>(.*?)</font>)"s, fontsxml)]
    xfs = match(r"<cellXfs[^>]*>(.*?)</cellXfs>"s, st)[1]
    xfred = Bool[]
    for m in eachmatch(r"<xf ([^>]*?)/?>", xfs)
        fid = match(r"fontId=\"(\d+)\"", m[1])
        push!(xfred, fid === nothing ? false : fontred[parse(Int, fid[1])+1])
    end
    wbx = z["xl/workbook.xml"]
    rels = z["xl/_rels/workbook.xml.rels"]
    relmap = Dict{String,String}()
    for m in eachmatch(r"<Relationship ([^>]*)/>", rels)
        id = match(r"Id=\"([^\"]+)\"", m[1])[1]
        tg = match(r"Target=\"([^\"]+)\"", m[1])[1]
        relmap[id] = replace(tg, r"^/?xl/" => "")
    end
    out = Dict{String,Dict{Tuple{Int,Int},Tuple{Any,Bool}}}()
    for m in eachmatch(r"<sheet [^>]*?name=\"([^\"]+)\"[^>]*?r:id=\"([^\"]+)\"", wbx)
        name = xunesc(m[1])
        xml = z["xl/" * relmap[m[2]]]
        cells = Dict{Tuple{Int,Int},Tuple{Any,Bool}}()
        for c in eachmatch(r"<c r=\"([A-Z]+)(\d+)\"([^>]*?)(?:/>|>(.*?)</c>)"s, xml)
            attrs = c[3]
            body = c[4] === nothing ? "" : c[4]
            sm = match(r"s=\"(\d+)\"", attrs)
            red = sm === nothing ? false : xfred[parse(Int, sm[1])+1]
            tm = match(r"t=\"(\w+)\"", attrs)
            t = tm === nothing ? "n" : tm[1]
            vm = match(r"<v>(.*?)</v>"s, body)
            v = nothing
            if t == "s"
                v = ss[parse(Int, vm[1])+1]
            elseif t == "inlineStr"
                v = xunesc(join(x[1] for x in eachmatch(r"<t[^>]*>(.*?)</t>"s, body)))
            elseif t == "str"
                v = vm === nothing ? "" : xunesc(vm[1])
            elseif t == "b"
                v = vm[1] == "1"
            elseif vm !== nothing
                v = parse(Float64, vm[1])
            end
            cells[(parse(Int, c[2]), colnum(c[1]))] = (v, red)
        end
        out[name] = cells
    end
    return out
end

struct RSym
    typ::String
    dim::Int
    recs::Dict{Key,Any}       # key -> value (nothing for sets)
    red::Set{Key}
    order::Vector{Key}
end

cellstr(v) = v === nothing ? nothing : v isa AbstractString ? (isempty(strip(v)) ? nothing : String(strip(v))) :
             (v isa Float64 && isinteger(v) ? string(Int(v)) : string(v))

"""Reads the symbols of an input workbook as GDXXRW does with index=Index!A1 (type, name, range, rdim, cdim)."""
function read_wb(path)
    S = read_xlsx_cells(path)
    ixs = S["Index"]
    out = Dict{String,RSym}()
    idx = Vector{Tuple{String,String,String,Int,Int}}()
    r = 2
    while haskey(ixs, (r, 1)) && ixs[(r, 1)][1] !== nothing
        g(c) = get(ixs, (r, c), (nothing, false))[1]
        push!(idx, (g(1), g(2), g(3), Int(g(4)), Int(g(5))))
        r += 1
    end
    for (typ, nm, rng, rdim, cdim) in idx
        sh, ref = split(rng, "!")
        m = match(r"^([A-Z]+)(\d+)(?::([A-Z]+)(\d+))?$", ref)
        c0, r0 = colnum(m[1]), parse(Int, m[2])
        rlast = m[4] === nothing ? typemax(Int) : parse(Int, m[4])
        cells = S[String(sh)]
        get_(rr, cc) = get(cells, (rr, cc), (nothing, false))
        recs = Dict{Key,Any}(); red = Set{Key}(); order = Key[]
        put!(k, v, isr) = (haskey(recs, k) || push!(order, k); recs[k] = v; isr && push!(red, k))
        if typ == "set"
            rr = r0
            while rr <= rlast
                ks = [cellstr(get_(rr, c0 + j)[1]) for j in 0:rdim-1]
                if any(isnothing, ks)
                    m[4] === nothing && break
                    rr += 1; continue
                end
                put!(Tuple(String.(ks)), nothing, any(get_(rr, c0 + j)[2] for j in 0:rdim-1))
                rr += 1
            end
            out[nm] = RSym("set", rdim, recs, red, order)
        elseif rdim == 0 && cdim == 0
            v, isr = get_(r0, c0)
            v === nothing || put!((), v, isr)
            out[nm] = RSym("par", 0, recs, red, order)
        elseif cdim == 0
            rr = r0
            while true
                k = cellstr(get_(rr, c0)[1])
                k === nothing && break
                v, isr = get_(rr, c0 + 1)
                v === nothing || put!((k,), v, isr)
                rr += 1
            end
            out[nm] = RSym("par", 1, recs, red, order)
        else
            # column headers in row r0 from column c0+rdim, row keys from row r0+1 in columns c0..c0+rdim-1
            hdr = Dict{Int,String}()
            cc = c0 + rdim
            while (h = cellstr(get_(r0, cc)[1])) !== nothing
                hdr[cc] = h; cc += 1
            end
            rr = r0 + 1
            while true
                ks = [cellstr(get_(rr, c0 + j)[1]) for j in 0:rdim-1]
                any(isnothing, ks) && break
                for (c, h) in sort!(collect(hdr); by=first)
                    v, isr = get_(rr, c)
                    v === nothing && continue
                    put!(Tuple(vcat(String.(ks), h)), v, isr)
                end
                rr += 1
            end
            out[nm] = RSym("par", rdim + cdim, recs, red, order)
        end
    end
    return out, [x[2] for x in idx]
end
