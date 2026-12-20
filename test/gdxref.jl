# Reading GAMS reference results (gdxdump) for validation
const GDXDUMP = get(ENV, "GDXDUMP", raw"C:\GAMS\43\gdxdump.exe")
"Read a GDX symbol as Dict{Tuple,Float64} (field: L for variables, value for parameters)."
function gdxread(gdx, sym; field = "L")
    out = Dict{Tuple,Float64}()
    txt = try
        read(`$GDXDUMP $gdx symb=$sym format=csv CSVAllFields`, String)
    catch
        return out
    end
    lines = split(txt, '\n')
    isempty(lines) && return out
    hdr = [strip(x, ['"', ' ', '\r']) for x in split(lines[1], ',')]
    fi = findfirst(==("Val"), hdr)
    fi === nothing && (fi = findfirst(==(field), hdr))
    fi === nothing && return out
    nd = fi - 1
    hasL = findfirst(==(field), hdr)
    col = hasL === nothing ? fi : hasL
    for l in lines[2:end]
        l = strip(l, ['\r', ' '])
        isempty(l) && continue
        p = [strip(x, ['"', ' ']) for x in split(l, ',')]
        length(p) < col && continue
        k = Tuple(lowercase.(p[1:nd]))
        v = p[col]
        x = v == "Eps" ? 0.0 : v == "+Inf" ? Inf : v == "-Inf" ? -Inf : tryparse(Float64, v)
        x === nothing && continue
        out[k] = x
    end
    out
end
