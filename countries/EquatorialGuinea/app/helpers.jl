# Helpers of the SDGSIM Studio web app: formatting, result cache, run state, report builders.
# Everything model-related goes through the public API of module SDGSIM (const S).

const NAVY = "#1F4E78"; const TEAL = "#009696"; const ORANGE = "#C05000"; const GREY = "#595959"
const PALETTE = ["#1F4E78", "#C05000", "#009696", "#7F7F7F", "#548235", "#7030A0", "#BF9000", "#C00000", "#2E75B6", "#00B0F0"]

# ------------------------------------------------------------------ formatting
function thousands(s::AbstractString)
    neg = startswith(s, "-"); s = neg ? s[2:end] : s
    parts = split(s, '.')
    ip = parts[1]; out = IOBuffer(); n = length(ip)
    for (i, ch) in enumerate(ip)
        print(out, ch)
        (n - i) % 3 == 0 && i < n && print(out, ',')
    end
    r = String(take!(out))
    length(parts) > 1 && (r *= "." * parts[2])
    (neg ? "-" : "") * r
end

function fmt(x; digits = nothing)
    (x === missing || x === nothing) && return ""
    x isa AbstractString && return x
    x isa Bool && return x ? "yes" : "no"
    x isa Integer && return string(x)
    x isa Number || return string(x)
    isfinite(x) || return ""
    a = abs(x)
    d = digits !== nothing ? digits : a >= 1e4 ? 0 : a >= 100 ? 1 : a >= 1 ? 2 : a == 0 ? 0 : a >= 0.01 ? 3 : 5
    round(x, digits = d) == 0 && (x = 0.0)          # no "-0.00"
    thousands(@sprintf("%.*f", d, x))
end

fmtyear(y) = string(y)

# ------------------------------------------------------------------ country folders
"""Folder of a country. Uses SDGSIM.country_dir when the module provides it; otherwise the documented layouts:
shared root (ROOT/countries/<c>) or single-country folder (ROOT itself holds datasets/, results/, ...)."""
function cdir(c)
    if isdefined(S, :country_dir)
        try
            return string(S.country_dir(c))
        catch
        end
    end
    p = joinpath(S.ROOT, "countries", c)
    isdir(p) && return p
    return string(S.ROOT)
end

"""Single-country mode: packaged country folder (SDGSIM_COUNTRY_DIR set or only one country)."""
single_mode() = haskey(ENV, "SDGSIM_COUNTRY_DIR") || length(safe(() -> S.countries(), String[])) == 1


# ------------------------------------------------------------------ app state (single local user)
const CURRENT = Ref("")

function default_country()
    cs = S.countries()
    isempty(cs) && return ""
    "SierraLeone" in cs ? "SierraLeone" : first(cs)
end

current_country() = (isempty(CURRENT[]) || !(CURRENT[] in S.countries())) ? (CURRENT[] = default_country()) : CURRENT[]

mutable struct RunState
    running::Bool
    kind::String          # "calibration" / "simulation"
    country::String
    frac::Float64
    msg::String
    log::Vector{String}
    stop::Bool
    result::String        # run id
    status::String        # IDLE / RUNNING / DONE / FAILED / STOPPED
    started::DateTime
    finished::DateTime
end

const RUN = RunState(false, "", "", 0.0, "", String[], false, "", "IDLE", now(), now())
const RUNLOCK = ReentrantLock()
struct StopRequested <: Exception end
Base.showerror(io::IO, ::StopRequested) = print(io, "stopped by the user")

function runlog!(msg)
    lock(RUNLOCK) do
        push!(RUN.log, Dates.format(now(), "HH:MM:SS") * "  " * msg)
        length(RUN.log) > 2000 && deleteat!(RUN.log, 1:(length(RUN.log)-2000))
    end
end

function progress_cb(msg, frac)
    lock(RUNLOCK) do
        RUN.frac = clamp(Float64(frac), 0.0, 1.0)
        RUN.msg = string(msg)
    end
    runlog!(string(msg))
    RUN.stop && throw(StopRequested())
    nothing
end

"""Start a calibration or a simulation run in a background task. Returns an error message or ""."""
function start_job(kind::String, c::String; scen::Vector{String} = String[], final_year = nothing, run_id = "", msopts = NamedTuple())
    RUN.running && return "A $(RUN.kind) of $(RUN.country) is already running."
    lock(RUNLOCK) do
        RUN.running = true; RUN.kind = kind; RUN.country = c; RUN.frac = 0.0; RUN.msg = "starting"
        RUN.log = String[]; RUN.stop = false; RUN.result = ""; RUN.status = "RUNNING"; RUN.started = now()
    end
    runlog!("$(kind == "calibration" ? "Calibration" : kind == "microsim" ? "Microsimulation" : kind == "dasp" ? "Distributive analysis" : "Simulations") of $c started" *
            (kind in ("microsim", "dasp") ? " - run " * run_id : "") *
            (kind == "simulation" ? " - scenarios: " * join(scen, ", ") : ""))
    job = function ()
        try
            if kind == "calibration"
                d = S.calibrate(c; progress = progress_cb)
                RUN.result = "calib"
                runlog!("Calibration status: " * string(get(d, "status", "?")) * "  " * string(get(d, "message", "")))
                RUN.status = string(get(d, "status", "OK")) == "OK" ? "DONE" : "FAILED"
            elseif kind == "microsim"
                S.microsim(c, run_id; msopts..., progress = progress_cb)
                RUN.result = run_id
                runlog!("Microsimulation results written to " * joinpath(cdir(c), "results", run_id, "microsim"))
                RUN.status = "DONE"
            elseif kind == "dasp"
                S.run_dasp(c, run_id; msopts..., progress = progress_cb)
                RUN.result = run_id
                RUN.status = "DONE"
            else
                rid = S.run(c, scen; final_year = final_year, progress = progress_cb)
                RUN.result = rid
                runlog!("Results written to " * joinpath(cdir(c), "results", rid))
                RUN.status = "DONE"
            end
            RUN.frac = 1.0
        catch e
            if e isa StopRequested || (e isa TaskFailedException && occursin("stopped by the user", sprint(showerror, e)))
                RUN.status = "STOPPED"; runlog!("Stopped by the user")
            else
                RUN.status = "FAILED"; runlog!("ERROR: " * sprint(showerror, e))
                @error "job failed" exception = (e, catch_backtrace())
            end
        finally
            RUN.running = false; RUN.finished = now()
            empty!(RCACHE)
        end
    end
    # a separate thread keeps the web server responsive during CPU-bound solves
    if Threads.nthreads(:default) > 1 || Threads.nthreads(:interactive) > 0
        Threads.@spawn :default job()
    else
        @async job()
    end
    return ""
end

# ------------------------------------------------------------------ results cache
const RCACHE = Dict{Tuple{String,String,Symbol},DataFrame}()

function rtable(c, rid, t::Symbol)
    k = (c, rid, t)
    haskey(RCACHE, k) && return RCACHE[k]
    df = try
        S.results(c, rid, t)
    catch e
        DataFrame()
    end
    # normalise column types
    if "year" in names(df)
        df.year = [y isa Integer ? Int(y) : parse(Int, string(y)) for y in df.year]
    end
    if "scenario" in names(df)
        df.scenario = string.(df.scenario)
    end
    RCACHE[k] = df
end

sim_runs(c) = filter(r -> string(get(r, "run_id", "")) != "calib", safe(() -> S.runs(c), Dict{String,Any}[]))
calib_run(c) = (v = filter(r -> string(get(r, "run_id", "")) == "calib", safe(() -> S.runs(c), Dict{String,Any}[])); isempty(v) ? nothing : v[1])

function safe(f, default)
    try
        f()
    catch e
        @warn "call failed" exception = e
        default
    end
end

run_label(r) = string(r["run_id"], "  [", join(string.(get(r, "scenarios", Any[])), ", "), "]  ", get(r, "status", ""))
run_options(c) = [Dict{String,Any}("label" => run_label(r), "value" => string(r["run_id"])) for r in sim_runs(c)]

function ind_catalog(t::Symbol)
    df = safe(() -> S.indicators(t), DataFrame())
    d = Dict{String,Tuple{String,String,String}}()
    nrow(df) == 0 && return d
    idcol = "indicator" in names(df) ? "indicator" : "id" in names(df) ? "id" : names(df)[1]
    for r in eachrow(df)
        d[string(r[idcol])] = ("label" in names(df) ? string(r.label) : string(r[idcol]),
                               "unit" in names(df) ? string(something(r.unit, "")) : "",
                               "group" in names(df) ? string(something(r.group, "")) : "")
    end
    d
end

ind_label(cat, id) = haskey(cat, id) ? (isempty(cat[id][2]) ? cat[id][1] : "$(cat[id][1]) ($(cat[id][2]))") : id
ind_options(cat, ids) = [Dict{String,Any}("label" => ind_label(cat, i), "value" => i) for i in ids]

# ------------------------------------------------------------------ year helpers
function report_years(c, years::Vector{Int}; all = false)
    all && return years
    st = safe(() -> S.settings(c), Dict{String,Any}())
    rf = Int(get(st, "rep_first", first(years))); rl = Int(get(st, "rep_last", last(years)))
    ys = filter(y -> y == first(years) || (rf <= y <= rl) || y == last(years), years)
    isempty(ys) ? years : ys
end

"""Series transformation relative to the base scenario: level, pct (% deviation), diff (absolute)."""
function transform(v::Float64, b, mode)
    mode == "level" && return v
    (b === nothing || b === missing) && return NaN
    mode == "diff" && return v - b
    return b == 0 ? NaN : 100 * (v / b - 1)
end

mode_label(mode) = mode == "level" ? "level" : mode == "pct" ? "% deviation from base" : "difference from base"

# long table (scenario, year, value) -> Dict scenario => Dict year => value
function series_by(df::DataFrame, key::Symbol = :scenario)
    out = Dict{String,Dict{Int,Float64}}()
    for r in eachrow(df)
        v = r.value
        (v isa Number) || continue
        get!(out, string(r[key]), Dict{Int,Float64}())[r.year] = Float64(v)
    end
    out
end

line_trace(name, xs, ys, i; dash = "solid", width = 2.5) = Dict{String,Any}("x" => xs, "y" => [isfinite(y) ? y : nothing for y in ys],
    "type" => "scatter", "mode" => "lines+markers", "name" => name,
    "line" => Dict("color" => PALETTE[mod1(i, length(PALETTE))], "width" => width, "dash" => dash), "marker" => Dict("size" => 4))

bar_trace(name, xs, ys, i) = Dict{String,Any}("x" => xs, "y" => ys, "type" => "bar", "name" => name,
    "marker" => Dict("color" => PALETTE[mod1(i, length(PALETTE))]))

plot_layout(title; ytitle = "", height = 360) = Dict{String,Any}(
    "title" => Dict("text" => title, "font" => Dict("size" => 14, "color" => NAVY)),
    "height" => height, "autosize" => true, "margin" => Dict("l" => 60, "r" => 20, "t" => 40, "b" => 40),
    "legend" => Dict("orientation" => "h", "y" => -0.15), "yaxis" => Dict("title" => Dict("text" => ytitle), "gridcolor" => "#e5e5e5"),
    "xaxis" => Dict("gridcolor" => "#f0f0f0"), "plot_bgcolor" => "#ffffff", "paper_bgcolor" => "#ffffff",
    "font" => Dict("family" => "Segoe UI, Arial, sans-serif", "size" => 11))

# ------------------------------------------------------------------ scenarios helpers
deepcopy_scen(v) = [Dict{String,Any}(k => deepcopy(x) for (k, x) in s) for s in v]

shock_text(s) = string(get(s, "param", ""), " [", join(string.(get(s, "items", Any[])), ", "), "] ",
    get(s, "mode", ""), " ", fmt(Float64(get(s, "value", 0))), "  ", get(s, "from", ""), "-", something(get(s, "to", nothing), "last"))

const MODE_HELP = Dict(
    "abs" => "abs - set the parameter to the value in the chosen years",
    "pct" => "pct - % change from the base path",
    "add" => "add - add the value to the base value (e.g. percentage points of TFP growth)",
    "growth" => "growth - annual growth rate (%) applied from the start year")

"""Value of a shock parameter for item x year, combining all shocks of one parameter (shock matrix)."""
function shock_matrix(shocks, param, items, years)
    M = Dict{Tuple{String,Int},String}()
    for s in shocks
        string(get(s, "param", "")) == param || continue
        f = Int(get(s, "from", first(years))); t = get(s, "to", nothing); t = t === nothing ? last(years) : Int(t)
        v = Float64(get(s, "value", 0)); mode = string(get(s, "mode", ""))
        its = string.(get(s, "items", Any[])); isempty(its) && (its = ["(economy-wide)"])
        for it in its, y in years
            f <= y <= t || continue
            txt = mode == "pct" ? (v >= 0 ? "+" : "") * fmt(v) * "%" :
                  mode == "add" ? (v >= 0 ? "+" : "") * fmt(v) :
                  mode == "growth" ? "x" * fmt((1 + v / 100)^(y - f + 1), digits = 3) :
                  "=" * fmt(v)
            M[(it, y)] = haskey(M, (it, y)) ? M[(it, y)] * " " * txt : txt
        end
    end
    M
end
