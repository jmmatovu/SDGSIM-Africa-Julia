# Start SDGSIM Studio (web):   julia --project=. app/run.jl      (from the shared root or from a country folder)
#                         or:   app/start_app.bat                 (double-click)
#
#   SDGSIM_MOCK=1        use the mock model (app/mock_sdgsim.jl) instead of src/SDGSIM.jl
#   SDGSIM_PORT=8050     port (default 8050);  SDGSIM_HOST=127.0.0.1
#   SDGSIM_NO_BROWSER=1  do not open the browser
#
# Without SDGSIM_MOCK the app loads src/SDGSIM.jl and falls back to the mock when it is missing or fails to load.
# Solves run in a background task; start Julia with threads (julia -t 2 ...) so that the web server stays
# responsive during CPU-bound solves (the script re-launches itself with 2 threads when started with one).

const APPDIR = @__DIR__
const PROJ = normpath(joinpath(APPDIR, ".."))

if Threads.nthreads() == 1 && Threads.nthreads(:interactive) == 0 && get(ENV, "SDGSIM_NO_RELAUNCH", "") != "1" && !isinteractive()
    @info "Re-launching with 2 threads"
    withenv("SDGSIM_NO_RELAUNCH" => "1") do
        Base.run(`$(Base.julia_cmd()) --project=$PROJ --threads=2 --depwarn=no $(@__FILE__)`)
    end
    exit(0)
end

say(msg) = (println(msg); flush(stdout))

function load_engine()
    if get(ENV, "SDGSIM_MOCK", "") in ("1", "true", "yes")
        @info "SDGSIM_MOCK=1: using the mock model"
        include(joinpath(APPDIR, "mock_sdgsim.jl"))
        return :mock
    end
    src = normpath(joinpath(@__DIR__, "..", "src", "SDGSIM.jl"))
    say("  loading the SDGSIM model ...")
    if isfile(src)
        try
            include(src)
            isdefined(Main, :SDGSIM) || error("src/SDGSIM.jl does not define module SDGSIM")
            M = Base.invokelatest(getglobal, Main, :SDGSIM)     # binding defined in a newer world (Julia 1.12)
            # the API used by the app (see API.md)
            for f in (:countries, :country_info, :sam, :settings, :save_settings, :scenarios, :save_scenarios, :shock_catalog,
                      :domain_items, :calibrate, :run, :runs, :results, :indicators)
                isdefined(M, f) || error("SDGSIM.$f is missing")
            end
            @info "Using the SDGSIM model (src/SDGSIM.jl)"
            return :real
        catch e
            @warn "src/SDGSIM.jl could not be loaded - falling back to the mock model" exception = (e, catch_backtrace())
        end
    else
        @warn "src/SDGSIM.jl not found - using the mock model"
    end
    # a failed include may have left a partial module SDGSIM: the mock replaces the binding
    include(joinpath(APPDIR, "mock_sdgsim.jl"))
    return :mock
end

say("SDGSIM Studio: starting (Julia $(VERSION), $(Threads.nthreads()) threads)")
const ENGINE = load_engine()

say("  loading the web application (the first start compiles for 1-3 minutes) ...")
using Genie, Stipple, Sockets
include(joinpath(APPDIR, "app.jl"))

const HOST = get(ENV, "SDGSIM_HOST", "127.0.0.1")
"first free port from p0 (another app or a second country may already use 8050)"
function free_port(p0)
    for p in p0:p0+30
        try
            s = Sockets.listen(Sockets.IPv4(HOST), p)
            close(s)
            return p
        catch
        end
    end
    error("no free port between $p0 and $(p0 + 30)")
end
const PORT = free_port(parse(Int, get(ENV, "SDGSIM_PORT", "8050")))

Genie.config.run_as_server = true
Genie.config.server_host = HOST
Genie.config.server_port = PORT
Genie.config.log_requests = false
Genie.config.websockets_server = true
SDGApp.setup_routes()

up(PORT, HOST; async = true)
say("\n============================================================")
say(" SDGSIM Studio is running: http://$HOST:$PORT   ($(ENGINE == :mock ? "MOCK model" : "SDGSIM model"))")
say(" Open this address in your browser if it does not open by itself.")
say(" Keep this window open while you use the app; close it to stop.")
say("============================================================\n")
if get(ENV, "SDGSIM_NO_BROWSER", "") != "1" && Sys.iswindows()
    try
        Base.run(`cmd /c start http://$HOST:$PORT`; wait = false)
    catch
    end
end
while true          # keep the server running (Ctrl+C to stop)
    sleep(1)
end
