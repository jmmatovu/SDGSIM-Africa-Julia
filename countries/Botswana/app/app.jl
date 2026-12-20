# SDGSIM Studio - Genie / Stipple web application (replaces the Excel/VBA app).
# Uses only the public API of module SDGSIM (API.md), which must be loaded in Main before this file
# (app/run.jl loads src/SDGSIM.jl or the mock app/mock_sdgsim.jl).
module SDGApp

using Genie, Genie.Router, Genie.Requests, HTTP
using Stipple, Stipple.ReactiveTools, StippleUI, StipplePlotly
using DataFrames, CSV, JSON3, Dates, Printf, XLSX, Statistics

const S = Main.SDGSIM
const IS_MOCK = isdefined(S, :MOCK) && S.MOCK === true

include(joinpath(@__DIR__, "workbooks.jl"))
using .SDGWorkbooks
include(joinpath(@__DIR__, "helpers.jl"))
include(joinpath(@__DIR__, "views.jl"))

const VS = Vector{String}
const VI = Vector{Int}
const VVS = Vector{Vector{String}}
const VD = Vector{Dict{String,Any}}
const D = Dict{String,Any}

@app SDGModel begin
    # ---- common
    @in cur_page = "home"
    @in country = ""
    @out countries = String[]
    @out country_name = ""
    @out single = false
    @out mock = IS_MOCK
    @out engine = IS_MOCK ? "MOCK model (app/mock_sdgsim.jl, synthetic results)" : "SDGSIM module (src/SDGSIM.jl)"
    @in flash_msg = ""
    @out flash_type = "info"
    @in tick = 0
    @out poll = false
    @out goto = ""
    @private busy = false
    # ---- run state
    @out run_running = false
    @out run_frac = 0.0
    @out run_msg = ""
    @out run_log = ""
    @out run_kind = ""
    @out run_country = ""
    @out run_state = "IDLE"
    @out run_elapsed = ""
    @out run_result = ""
    @out active_list = ""
    @out run_years = ""
    @in btn_calib = false
    @in btn_run = false
    @in btn_stop = false
    # ---- home
    @out status_rows = VS[]
    # ---- data
    @in data_tab = "info"
    @out info_rows = VS[]
    @out files_cols = String[]
    @out files_rows = VS[]
    @in sam_groups = String[]
    @in sam_cgroups = String[]
    @out sam_group_opts = String[]
    @in sam_hide_zero = true
    @out sam_balanced = true
    @out sam_balance_msg = ""
    @out sam_unit_msg = ""
    @out sam_cols = String[]
    @out sam_rows = VS[]
    @out bal_cols = String[]
    @out bal_rows = VS[]
    @in sym_sel = ""
    @out sym_opts = D[]
    @in sym_search = ""
    @out sym_title = ""
    @out sym_desc = ""
    @out sym_source = ""
    @out sym_cols = String[]
    @out sym_rows = VS[]
    @out symlist_cols = String[]
    @out symlist_rows = VS[]
    @out assumptions = String[]
    @out buildlog = ""
    # ---- years
    @out base_year = 0
    @in final_year = 0
    @out final_year_opts = Int[]
    @in rep_first = 0
    @in rep_last = 0
    @out rep_year_opts = Int[]
    @in pov_years = Int[]
    @in ineq_years = Int[]
    @out years_warning = ""
    @out years_ok = ""
    @in btn_years_save = false
    @in btn_years_reset = false
    # ---- scenario manager
    @out scen_rows = D[]
    @in scen_sel = "base"
    @in new_name = ""
    @in new_desc = ""
    @in edit_name = ""
    @in edit_desc = ""
    @in btn_scen_new = false
    @in btn_scen_copy = false
    @in btn_scen_delete = false
    @in btn_scen_rename = false
    @in btn_scen_toggle = false
    @in btn_all_active = false
    @in btn_only_base = false
    # ---- shock designer
    @private store = D[]
    @in des_scen = ""
    @out des_scen_opts = String[]
    @out catalog_opts = D[]
    @in des_param = ""
    @out des_param_label = ""
    @out des_param_desc = ""
    @out des_param_unit = ""
    @out des_param_domain = ""
    @out des_item_opts = String[]
    @in des_items = String[]
    @in des_mode = ""
    @out des_mode_opts = String[]
    @out des_mode_help = ""
    @in des_value = 0.0
    @in des_from = 0
    @in des_to = 0
    @out des_year_opts = Int[]
    @out des_rows = VS[]
    @in des_idx = -1
    @out des_dirty = false
    @in btn_add = false
    @in btn_update = false
    @in btn_remove = false
    @in btn_save = false
    @in btn_revert = false
    @in btn_items_all = false
    @in mat_param = ""
    @out mat_param_opts = D[]
    @in mat_mode = ""
    @out mat_mode_opts = String[]
    @out mat_years = Int[]
    @out mat_items = String[]
    @in mat_vals = VS[]
    @out mat_note = ""
    @out mat_unit = ""
    @in mat_payload = ""
    @in mat_fill_v = ""
    @in mat_fill_from = 0
    @in mat_fill_to = 0
    @in btn_mat_reload = false
    # ---- results
    @in res_tab = "macro"
    @out run_opts = D[]
    @in res_run = ""
    @out run_info = ""
    @out scen_opts = String[]
    @in res_scens = String[]
    @in res_allyears = false
    @in res_mode = "level"
    @in mac_ind = "gdp_real"
    @out mac_ind_opts = D[]
    @out mac_traces = D[]
    @out mac_layout = D()
    @out mac_cols = String[]
    @out mac_rows = VS[]
    @in mac_scen_all = "base"
    @out macall_cols = String[]
    @out macall_rows = VS[]
    @in meso_group = ""
    @out meso_group_opts = String[]
    @in meso_ind = ""
    @out meso_ind_opts = D[]
    @in meso_scen = "base"
    @in meso_items = String[]
    @out meso_item_opts = String[]
    @out meso_traces = D[]
    @out meso_layout = D()
    @out meso_cols = String[]
    @out meso_rows = VS[]
    @in sdg_ind = "u5mr"
    @out sdg_ind_opts = D[]
    @out sdg_traces = D[]
    @out sdg_layout = D()
    @out sdg_cols = String[]
    @out sdg_rows = VS[]
    @out pov_cols = String[]
    @out pov_rows = VS[]
    @out edu_cols = String[]
    @out edu_rows = VS[]
    @in dash_scen = "base"
    @out dash_year = 0
    @out dash_cards = D[]
    @out dash_t1 = D[]
    @out dash_l1 = D()
    @out dash_t2 = D[]
    @out dash_l2 = D()
    @out dash_t3 = D[]
    @out dash_l3 = D()
    @out dash_t4 = D[]
    @out dash_l4 = D()
    @in cmp_a = "base"
    @in cmp_b = "base"
    @in cmp_year = 0
    @out cmp_year_opts = Int[]
    @out cmp_cols = String[]
    @out cmp_rows = VS[]
    @out cmp_traces = D[]
    @out cmp_layout = D()
    @out dl_files = D[]
    @in btn_export = false
    @out export_url = ""
    # ---- calibration report
    @out calib_exists = false
    @out calib_rows = VS[]
    @out calib_traces = D[]
    @out calib_layout = D()
    @out calgdp_cols = String[]
    @out calgdp_rows = VS[]
    @out solve_cols = String[]
    @out solve_rows = VS[]
    # ---- microsimulation
    @out ms_available = false
    @out ms_avail_msg = ""
    @out ms_tier = ""
    @out ms_info_rows = VS[]
    @out ms_notes = String[]
    @in ms_run = ""
    @out ms_run_opts = D[]
    @out ms_status = ""
    @out ms_has = false
    @out ms_can = false
    @in ms_occ = true
    @in ms_wage = true
    @in ms_price = true
    @in ms_cons = true
    @in ms_iter = 5.0
    @in ms_years = "default"
    @in ms_auto = true
    @in btn_ms_run = false
    @in btn_ms_save = false
    @out ms_report_url = ""
    @in ms_metric = "p0"
    @out ms_metric_opts = D[]
    @in ms_group = "National"
    @out ms_group_opts = String[]
    @in ms_scens = String[]
    @out ms_scen_opts = String[]
    @out ms_unit = ""
    @out ms_traces = D[]
    @out ms_layout = D()
    @out ms_cols = String[]
    @out ms_rows = VS[]
    @out ms_dec_traces = D[]
    @out ms_dec_layout = D()
    @in ms_gic_mode = "growth"
    @out ms_gic_traces = D[]
    @out ms_gic_layout = D()
    @out ms_lab_cols = String[]
    @out ms_lab_rows = VS[]
    @in ms_inc_scen = "base"
    @out ms_inc_cols = String[]
    @out ms_inc_rows = VS[]
    @out ms_shk_cols = String[]
    @out ms_shk_rows = VS[]
    # ---- distributive analysis (DASP)
    @in da_run = ""
    @out da_run_opts = D[]
    @out da_has = false
    @out da_can = false
    @out da_status = ""
    @out da_warn = ""
    @out da_report_url = ""
    @in da_year = 0
    @out da_year_opts = Int[]
    @in da_line = 1.0
    @in da_rel = 0.6
    @in da_part = 5.0
    @in da_trans = 1.0
    @in da_k = 0.4
    @in btn_da_run = false
    @in da_module = ""
    @out da_module_opts = String[]
    @in da_id = ""
    @out da_id_opts = D[]
    @in da_variant = ""
    @out da_variant_opts = String[]
    @in da_dist = ""
    @out da_dist_opts = String[]
    @in da_col = ""
    @out da_col_opts = String[]
    @out da_traces = D[]
    @out da_layout = D()
    @out da_cols = String[]
    @out da_rows = VS[]
    @out da_notes = String[]
    # ---- help
    @out cat_cols = String[]
    @out cat_rows = VS[]

    # ================================================================ handlers
    # values set in the page post hook (init_page!) are sent to the browser once it is connected
    @onchange isready begin
        @push
    end
    @onchange country begin
        if !__model__.busy[] && !isempty(country) && country != CURRENT[]
            CURRENT[] = country
            init_page!(__model__, cur_page)
        end
    end
    @onchange tick begin
        sync_run!(__model__)
    end
    @onbutton btn_calib begin
        on_calibrate!(__model__)
    end
    @onbutton btn_run begin
        on_run!(__model__)
    end
    @onbutton btn_stop begin
        if RUN.running
            RUN.stop = true
            runlog!("Stop requested")
            flash!(__model__, "Stop requested - the job stops at the next progress message.", "warn")
        end
    end
    # data
    @onchange data_tab begin
        __model__.busy[] || load_data_tab!(__model__)
    end
    @onchange sam_groups, sam_cgroups, sam_hide_zero begin
        __model__.busy[] || build_sam!(__model__)
    end
    @onchange sym_sel, sym_search begin
        __model__.busy[] || build_sym!(__model__)
    end
    # years
    @onchange final_year begin
        __model__.busy[] || years_changed!(__model__)
    end
    @onbutton btn_years_save begin
        save_years!(__model__)
    end
    @onbutton btn_years_reset begin
        reset_years!(__model__)
    end
    # scenario manager
    @onchange scen_sel begin
        __model__.busy[] || select_scen!(__model__)
    end
    @onbutton btn_scen_new begin
        scen_new!(__model__)
    end
    @onbutton btn_scen_copy begin
        scen_copy!(__model__)
    end
    @onbutton btn_scen_delete begin
        scen_delete!(__model__)
    end
    @onbutton btn_scen_rename begin
        scen_rename!(__model__)
    end
    @onbutton btn_scen_toggle begin
        scen_toggle!(__model__)
    end
    @onbutton btn_all_active begin
        scen_all!(__model__, true)
    end
    @onbutton btn_only_base begin
        scen_all!(__model__, false)
    end
    # designer
    @onchange des_scen begin
        __model__.busy[] || des_load_scen!(__model__)
    end
    @onchange des_param begin
        __model__.busy[] || des_param_changed!(__model__)
    end
    @onchange des_mode begin
        des_mode_help = get(MODE_HELP, des_mode, "")
    end
    @onchange des_idx begin
        __model__.busy[] || des_pick!(__model__)
    end
    @onbutton btn_items_all begin
        des_items = copy(des_item_opts)
    end
    @onbutton btn_add begin
        des_add!(__model__, false)
    end
    @onbutton btn_update begin
        des_add!(__model__, true)
    end
    @onbutton btn_remove begin
        des_remove!(__model__)
    end
    @onbutton btn_save begin
        des_save!(__model__)
    end
    @onbutton btn_revert begin
        init_designer!(__model__, des_scen)
        flash!(__model__, "Reloaded scenarios.json", "info")
    end
    @onchange mat_param begin
        __model__.busy[] || mat_param_changed!(__model__)
    end
    @onchange mat_mode begin
        __model__.busy[] || build_matrix!(__model__)
    end
    @onbutton btn_mat_reload begin
        build_matrix!(__model__)
    end
    @onchange mat_payload begin
        isempty(mat_payload) || mat_save!(__model__, mat_payload)
    end
    # results
    @onchange res_tab, res_run begin
        __model__.busy[] || load_results!(__model__)
    end
    @onchange res_scens, res_mode, res_allyears, mac_ind begin
        __model__.busy[] || build_tab!(__model__)
    end
    @onchange mac_scen_all begin
        __model__.busy[] || build_macall!(__model__)
    end
    @onchange meso_group, meso_ind, meso_scen, meso_items begin
        __model__.busy[] || build_meso!(__model__)
    end
    @onchange sdg_ind begin
        __model__.busy[] || build_poverty!(__model__)
    end
    @onchange dash_scen begin
        __model__.busy[] || build_dash!(__model__)
    end
    @onchange cmp_a, cmp_b, cmp_year begin
        __model__.busy[] || build_cmp!(__model__)
    end
    # microsimulation
    @onchange ms_run begin
        __model__.busy[] || load_ms!(__model__)
    end
    @onchange ms_metric, ms_group, ms_scens, ms_inc_scen, ms_gic_mode begin
        __model__.busy[] || build_ms!(__model__)
    end
    @onbutton btn_ms_run begin
        on_microsim!(__model__)
    end
    @onbutton btn_ms_save begin
        save_ms_opts!(__model__)
    end
    # distributive analysis
    @onchange da_run begin
        __model__.busy[] || load_da!(__model__)
    end
    @onchange da_module begin
        __model__.busy[] || da_cascade!(__model__, 2)
    end
    @onchange da_id begin
        __model__.busy[] || da_cascade!(__model__, 3)
    end
    @onchange da_variant begin
        __model__.busy[] || da_cascade!(__model__, 4)
    end
    @onchange da_dist, da_col begin
        __model__.busy[] || da_cascade!(__model__, 6)
    end
    @onbutton btn_da_run begin
        on_dasp!(__model__)
    end
    @onbutton btn_export begin
        export_excel!(__model__)
    end
end

# client side: 1-second poll for the run monitor, navigation after actions, log auto-scroll
@mounted SDGModel "setInterval(() => { if (this.poll) { this.tick = this.tick + 1 } }, 1000)"
@watch SDGModel """
  goto: function (v) { if (v) { window.location.href = v } },
  run_log: function (v) { this.\$nextTick(() => { const e = document.getElementById('run-log'); if (e) { e.scrollTop = e.scrollHeight } }) }
"""

# ====================================================================== generic
function flash!(m, msg, typ = "info")
    m.flash_type[] = typ
    m.flash_msg[] = ""          # re-trigger when the same message repeats
    m.flash_msg[] = msg
end

"""Run f with the busy flag set, so that cascaded @onchange handlers are skipped."""
function quiet(f, m)
    old = m.busy[]
    m.busy[] = true
    try
        f()
    finally
        m.busy[] = old
    end
end

"""Query parameter of the page request (only valid in the request context, i.e. the post hook)."""
qparam(k, default = "") = safe(() -> string(getpayload(k, default)), default)

function init_page!(m, page::String; url::Bool = false)
    if url        # /page?country=Kenya selects the country
        qc = qparam(:country, "")
        isempty(qc) || !(qc in S.countries()) || (CURRENT[] = qc)
    end
    c = current_country()
    quiet(m) do
        m.cur_page[] = page
        m.countries[] = S.countries()
        m.single[] = single_mode()
        m.country[] = c
        info = safe(() -> S.country_info(c), D())
        m.country_name[] = string(get(info, "name", c))
        m.poll[] = page in ("home", "run", "calibration", "microsim", "dasp")
    end
    sync_run!(m)
    try
        page == "home" && init_home!(m)
        page == "data" && init_data!(m; url)
        page == "years" && init_years!(m)
        page == "scenarios" && init_scen!(m)
        page == "designer" && init_designer!(m, url ? qparam(:scenario) : "")
        page == "run" && init_run!(m)
        if page == "results"
            if url
                t = qparam(:tab, "macro"); r = qparam(:run, "")
                quiet(m) do
                    t in first.(RESULT_TABS) && (m.res_tab[] = t)
                    isempty(r) || (m.res_run[] = r)
                end
            end
            load_results!(m)
        end
        page == "calibration" && init_calib!(m)
        page == "microsim" && init_microsim!(m)
        page == "dasp" && init_dasp!(m)
        page == "help" && init_help!(m)
    catch e
        @error "page init failed" page exception = (e, catch_backtrace())
        flash!(m, "Error: " * sprint(showerror, e), "error")
    end
    nothing
end

# ====================================================================== run monitor
const LAST_STATUS = Ref("")

function sync_run!(m)
    s = RUN
    lg = lock(RUNLOCK) do
        join(s.log[max(1, end - 400):end], "\n")
    end
    was = m.run_state[]
    m.run_running[] = s.running
    m.run_frac[] = s.frac
    m.run_msg[] = s.msg
    m.run_log[] != lg && (m.run_log[] = lg)
    m.run_kind[] = s.kind
    m.run_country[] = isempty(s.country) ? "" : "- " * s.country
    m.run_state[] = s.status
    m.run_result[] = s.result
    secs = s.status == "IDLE" ? 0 : round(Int, Dates.value((s.running ? now() : s.finished) - s.started) / 1000)
    m.run_elapsed[] = s.status == "IDLE" ? "" : @sprintf("%d:%02d", secs ÷ 60, secs % 60)
    if was == "RUNNING" && s.status != "RUNNING"
        # job finished: refresh the page data that depends on it
        if m.cur_page[] == "home"
            init_home!(m)
        elseif m.cur_page[] == "calibration"
            init_calib!(m)
        elseif m.cur_page[] == "microsim"
            init_microsim!(m)
        elseif m.cur_page[] == "dasp"
            init_dasp!(m)
        end
        s.status == "DONE" && flash!(m, "$(s.kind == "calibration" ? "Calibration" : s.kind == "microsim" ? "Microsimulation" : s.kind == "dasp" ? "Distributive analysis" : "Simulation run") finished: $(s.result)", "info")
        s.status == "FAILED" && flash!(m, "The $(s.kind) failed - see the log on the Run page.", "error")
    end
    nothing
end

function active_scenarios(c)
    v = safe(() -> S.scenarios(c), D[])
    [string(s["name"]) for s in v if get(s, "active", true) == true && string(s["name"]) != "base"]
end

function on_calibrate!(m)
    c = current_country()
    msg = start_job("calibration", c)
    if isempty(msg)
        flash!(m, "Calibration of $c started", "info")
        m.cur_page[] == "run" || (m.goto[] = "/run")
    else
        flash!(m, msg, "warn")
    end
end

function on_run!(m)
    c = current_country()
    if calib_run(c) === nothing
        flash!(m, "Calibrate the model first (no calibration for $c).", "warn")
        return
    end
    sc = active_scenarios(c)
    st = safe(() -> S.settings(c), D())
    msg = start_job("simulation", c; scen = sc, final_year = get(st, "final_year", nothing))
    if isempty(msg)
        flash!(m, "Simulation of $c started: base" * (isempty(sc) ? "" : ", " * join(sc, ", ")), "info")
        m.cur_page[] == "run" || (m.goto[] = "/run")
    else
        flash!(m, msg, "warn")
    end
end

function init_run!(m)
    c = current_country()
    sc = active_scenarios(c)
    m.active_list[] = join(vcat(["base"], sc), ", ")
    st = safe(() -> S.settings(c), D())
    info = safe(() -> S.country_info(c), D())
    m.run_years[] = string(get(info, "base_year", "?"), " - ", get(st, "final_year", "?"), "   (reports ",
        get(st, "rep_first", "?"), "-", get(st, "rep_last", "?"), ")")
    mm = years_mismatch(c)
    isempty(mm) || flash!(m, mm, "warn")
end

# ====================================================================== home
function years_mismatch(c)
    cr = calib_run(c)
    cr === nothing && return ""
    st = safe(() -> S.settings(c), D())
    cs = get(cr, "settings", nothing)
    diffs = String[]
    if cs isa AbstractDict
        for k in ("final_year", "rep_first", "rep_last")
            haskey(st, k) && haskey(cs, k) && string(st[k]) != string(cs[k]) && push!(diffs, "$k $(cs[k]) -> $(st[k])")
        end
    else
        yrs = get(cr, "years", Any[])
        length(yrs) == 2 && haskey(st, "final_year") && Int(yrs[2]) != Int(st["final_year"]) &&
            push!(diffs, "final year $(yrs[2]) -> $(st["final_year"])")
    end
    isempty(diffs) ? "" : "Years differ from the last calibration (" * join(diffs, ", ") * "): re-calibrate the model before running simulations."
end

function init_home!(m)
    c = current_country()
    info = safe(() -> S.country_info(c), D())
    st = safe(() -> S.settings(c), D())
    scs = safe(() -> S.scenarios(c), D[])
    rs = sim_runs(c)
    cr = calib_run(c)
    rows = VS[]
    push!(rows, ["Active dataset", string(get(info, "dataset", c), "  -  ", get(info, "name", c), " (", uppercase(string(get(info, "iso", ""))),
        "), base year ", get(info, "base_year", "?"), ", ", get(info, "n_accounts", "?"), " SAM accounts"), "info"])
    push!(rows, ["Model engine", IS_MOCK ? "MOCK model - synthetic results (app/mock_sdgsim.jl)" : "SDGSIM module (src/SDGSIM.jl), solver PATH", IS_MOCK ? "warn" : "ok"])
    if cr === nothing
        push!(rows, ["Base run (calibration)", "not calibrated - run Calibrate model", "bad"])
    else
        mm = years_mismatch(c)
        ok = string(get(cr, "status", "")) == "OK"
        push!(rows, ["Base run (calibration)", string(ok ? "calibrated " : "calibration FAILED ", get(cr, "finished", ""),
            "  - years ", join(string.(get(cr, "years", Any[])), "-"), isempty(mm) ? "" : "  - " * mm), ok && isempty(mm) ? "ok" : "bad"])
    end
    push!(rows, ["Simulation years", string(get(info, "base_year", "?"), "-", get(st, "final_year", "?"), "  |  reports ",
        get(st, "rep_first", "?"), "-", get(st, "rep_last", "?"), "  |  poverty years ", join(string.(get(st, "pov_years", Any[])), ", ")), "info"])
    if isempty(rs)
        push!(rows, ["Last simulation run", "none", "info"])
    else
        r = rs[1]
        push!(rows, ["Last simulation run", string(r["run_id"], "  -  ", join(string.(get(r, "scenarios", Any[])), ", "), "  -  ", get(r, "status", "")),
            string(get(r, "status", "")) == "OK" ? "ok" : "bad"])
    end
    na = count(s -> get(s, "active", true) == true, scs)
    push!(rows, ["Scenarios defined", "$(length(scs)) scenario(s), $na active for the next run", "info"])
    push!(rows, ["Latest results", isempty(rs) ? "-" : joinpath(cdir(c), "results", string(rs[1]["run_id"])), "info"])
    push!(rows, ["Run state", string(RUN.status, isempty(RUN.kind) ? "" : "  ($(RUN.kind) $(RUN.country))", RUN.running ? "  " * RUN.msg : ""),
        RUN.status == "DONE" ? "ok" : RUN.status in ("FAILED", "STOPPED") ? "bad" : RUN.status == "RUNNING" ? "warn" : "info"])
    m.status_rows[] = rows
end

# ====================================================================== data
function init_data!(m; url = false)
    tab = url ? qparam(:tab, "info") : m.data_tab[]
    tab in first.(DATA_TABS) || (tab = "info")
    quiet(m) do
        m.data_tab[] = tab
        m.sam_group_opts[] = copy(ACCOUNT_GROUPS)
    end
    load_data_tab!(m)
end

function load_data_tab!(m)
    c = current_country()
    tab = m.data_tab[]
    if tab == "info"
        info = safe(() -> S.country_info(c), D())
        rows = VS[]
        lbl = Dict("name" => "Country", "iso" => "ISO code", "dataset" => "Dataset", "base_year" => "Base year", "years" => "Model years (t2)",
            "survey" => "Household survey", "gdp_usd_mn" => "GDP (SAM)", "population" => "Population", "n_accounts" => "SAM accounts")
        for k in ["name", "iso", "dataset", "base_year", "years", "survey", "gdp_usd_mn", "population", "n_accounts"]
            haskey(info, k) || continue
            v = info[k]
            s = k == "years" && v isa AbstractVector && !isempty(v) ? "$(first(v)) - $(last(v)) ($(length(v)) years)" :
                v === nothing ? "none (lognormal approach)" : v isa Number ? fmt(v) : string(v)
            push!(rows, [lbl[k], s])
        end
        for (k, v) in info
            k in keys(lbl) || push!(rows, [k, v isa Number ? fmt(v) : string(v)])
        end
        push!(rows, ["Country folder", cdir(c)])
        m.info_rows[] = rows
        cd = cdir(c)
        fr = VS[]
        for f in workbook_files(cd)
            n = count(s -> s["file"] == basename(f), safe(() -> symbol_list(cd), D[]))
            push!(fr, [basename(f), fmt(filesize(f) / 1024, digits = 0) * " KB", Dates.format(unix2datetime(mtime(f)), "yyyy-mm-dd HH:MM"), string(n)])
        end
        m.files_cols[] = ["Workbook", "Size", "Modified", "Symbols"]
        m.files_rows[] = fr
    elseif tab == "sam"
        build_sam!(m)
    elseif tab == "browser"
        init_browser!(m)
    elseif tab == "assumptions"
        txt = build_log_text(cdir(c))
        m.buildlog[] = isempty(txt) ? "(no build log)" : txt
        lines = split(txt, '\n')
        i = findfirst(l -> startswith(strip(l), "ASSUMPTIONS"), lines)
        m.assumptions[] = i === nothing ? String[] : [String(strip(l)[3:end]) for l in lines[i+1:end] if startswith(strip(l), "- ")]
    end
end

const SAMCACHE = Dict{String,Tuple{Vector{String},Matrix{Float64}}}()

function sam_dense(c)
    get!(SAMCACHE, c) do
        df = S.sam(c)
        accs = String[]
        seen = Set{String}()
        for a in vcat(string.(df.row), string.(df.col))
            a in seen || (push!(accs, a); push!(seen, a))
        end
        go = Dict(g => i for (i, g) in enumerate(ACCOUNT_GROUPS))
        accs = accs[sortperm([go[account_group(a)] for a in accs]; alg = Base.Sort.DEFAULT_STABLE)]
        pos = Dict(a => i for (i, a) in enumerate(accs))
        M = zeros(length(accs), length(accs))
        for r in eachrow(df)
            M[pos[string(r.row)], pos[string(r.col)]] += Float64(r.value)
        end
        (accs, M)
    end
end

function build_sam!(m)
    c = current_country()
    accs, M = try
        sam_dense(c)
    catch e
        flash!(m, "SAM not available: " * sprint(showerror, e), "error")
        return
    end
    rt = vec(sum(M, dims = 2)); ct = vec(sum(M, dims = 1))
    diff = rt .- ct
    mx, imx = isempty(diff) ? (0.0, 0) : findmax(abs.(diff))
    tol = 1e-6 * max(1.0, maximum(abs.(rt); init = 0.0))
    m.sam_balanced[] = mx <= tol
    m.sam_balance_msg[] = mx <= tol ? "SAM is balanced: $(length(accs)) accounts, $(count(!iszero, M)) nonzero cells, max |row total - column total| = $(fmt(mx, digits = 6))" :
        "SAM NOT balanced: max |row total - column total| = $(fmt(mx)) in account $(accs[imx]) ($(count(d -> abs(d) > tol, diff)) unbalanced accounts)"
    info = safe(() -> S.country_info(c), D())
    m.sam_unit_msg[] = "Values: " * string(get(info, "sam_unit", "US\$ million")) * ". Totals are over all accounts; filters only select what is shown."
    rg = isempty(m.sam_groups[]) ? ACCOUNT_GROUPS : m.sam_groups[]
    cg = isempty(m.sam_cgroups[]) ? ACCOUNT_GROUPS : m.sam_cgroups[]
    ri = [i for i in eachindex(accs) if account_group(accs[i]) in rg && !(m.sam_hide_zero[] && rt[i] == 0 && ct[i] == 0)]
    ci = [j for j in eachindex(accs) if account_group(accs[j]) in cg && !(m.sam_hide_zero[] && rt[j] == 0 && ct[j] == 0)]
    if m.sam_hide_zero[]
        ri = [i for i in ri if any(!iszero, M[i, ci])] |> x -> isempty(x) ? ri : x
        ci = [j for j in ci if any(!iszero, M[ri, j])] |> x -> isempty(x) ? ci : x
    end
    m.sam_cols[] = vcat(["row \\ col"], accs[ci], ["Total"])
    rows = VS[]
    for i in ri
        push!(rows, vcat([accs[i]], [M[i, j] == 0 ? "" : fmt(M[i, j]) for j in ci], [fmt(rt[i])]))
    end
    push!(rows, vcat(["Total"], [fmt(ct[j]) for j in ci], [fmt(sum(M))]))
    m.sam_rows[] = rows
    m.bal_cols[] = ["Account", "Group", "Row total", "Column total", "Difference"]
    m.bal_rows[] = [[accs[i], account_group(accs[i]), fmt(rt[i]), fmt(ct[i]), fmt(diff[i], digits = 6)]
                    for i in sortperm(abs.(diff), rev = true)[1:min(end, 25)]]
end

function init_browser!(m)
    c = current_country()
    cd = cdir(c)
    syms = safe(() -> symbol_list(cd), D[])
    quiet(m) do
        m.sym_opts[] = [D("label" => string(s["symbol"], "  (", s["type"], ")  ", first(string(s["description"]), 70)), "value" => s["symbol"]) for s in syms]
        m.symlist_cols[] = ["Symbol", "Type", "Dims (rows/cols)", "Description", "Source / status", "Workbook"]
        m.symlist_rows[] = [[string(s["symbol"]), string(s["type"]), "$(s["rdim"])/$(s["cdim"])", string(s["description"]), string(s["status"]), string(s["file"])] for s in syms]
        (isempty(m.sym_sel[]) || !any(s -> s["symbol"] == m.sym_sel[], syms)) && (m.sym_sel[] = any(s -> s["symbol"] == "sam", syms) ? "gdpgrw" : isempty(syms) ? "" : syms[1]["symbol"])
    end
    build_sym!(m)
end

function build_sym!(m)
    c = current_country()
    isempty(m.sym_sel[]) && return
    b = safe(() -> symbol_block(cdir(c), m.sym_sel[]), nothing)
    if b === nothing
        m.sym_title[] = m.sym_sel[]; m.sym_desc[] = "(not found)"; m.sym_cols[] = String[]; m.sym_rows[] = VS[]
        return
    end
    m.sym_title[] = b["title"]; m.sym_desc[] = b["description"]; m.sym_source[] = b["source"]
    hdr = String.(b["header"])
    rows = [[x === nothing ? "" : x isa Number ? fmt(x) : string(x) for x in r] for r in b["rows"]]
    q = lowercase(strip(m.sym_search[]))
    isempty(q) || filter!(r -> any(x -> occursin(q, lowercase(x)), r), rows)
    n = length(rows)
    rows = rows[1:min(n, 3000)]
    w = maximum(length.(rows); init = length(hdr))
    hdr = vcat(hdr, fill("", max(0, w - length(hdr))))
    m.sym_cols[] = isempty(hdr) ? ["value"] : hdr
    m.sym_rows[] = [vcat(r, fill("", max(0, length(hdr) - length(r)))) for r in rows]
    n > 3000 && flash!(m, "$n rows - showing the first 3000", "warn")
end

# ====================================================================== years
function init_years!(m)
    c = current_country()
    info = safe(() -> S.country_info(c), D())
    st = safe(() -> S.settings(c), D())
    yrs = Int.(get(info, "years", Int[]))
    by = Int(get(info, "base_year", isempty(yrs) ? 2017 : first(yrs)))
    quiet(m) do
        m.base_year[] = by
        m.final_year_opts[] = filter(>(by), yrs)
        m.final_year[] = Int(get(st, "final_year", isempty(yrs) ? by : last(yrs)))
        m.rep_year_opts[] = filter(y -> y <= m.final_year[], yrs)
        m.rep_first[] = Int(get(st, "rep_first", by))
        m.rep_last[] = Int(get(st, "rep_last", m.final_year[]))
        m.pov_years[] = Int.(collect(get(st, "pov_years", Int[])))
        m.ineq_years[] = Int.(collect(get(st, "ineq_years", get(st, "pov_years", Int[]))))
    end
    m.years_warning[] = calib_run(c) === nothing ? "The model has not been calibrated yet for this country." : years_mismatch(c)
    m.years_ok[] = isempty(m.years_warning[]) ? "Settings match the last calibration." : ""
end

function years_changed!(m)
    c = current_country()
    info = safe(() -> S.country_info(c), D())
    yrs = Int.(get(info, "years", Int[]))
    fy = m.final_year[]
    m.rep_year_opts[] = filter(y -> y <= fy, yrs)
    m.rep_last[] > fy && (m.rep_last[] = fy)
    m.rep_first[] > m.rep_last[] && (m.rep_first[] = m.rep_last[])
    m.pov_years[] = filter(<=(fy), m.pov_years[])
    m.ineq_years[] = filter(<=(fy), m.ineq_years[])
end

function save_years!(m)
    c = current_country()
    fy, rf, rl = m.final_year[], m.rep_first[], m.rep_last[]
    if !(m.base_year[] < fy) || rf > rl || rl > fy || rf < m.base_year[]
        flash!(m, "Invalid years: base year < final year, base year <= first report year <= last report year <= final year.", "error")
        return
    end
    st = safe(() -> S.settings(c), D())
    st = D(string(k) => v for (k, v) in st)
    st["final_year"] = fy; st["rep_first"] = rf; st["rep_last"] = rl
    st["pov_years"] = sort(unique(m.pov_years[])); st["ineq_years"] = sort(unique(m.ineq_years[]))
    try
        S.save_settings(c, st)
    catch e
        flash!(m, "Could not save settings: " * sprint(showerror, e), "error")
        return
    end
    init_years!(m)
    flash!(m, "settings.json saved" * (isempty(m.years_warning[]) ? "" : " - recalibration needed"), isempty(m.years_warning[]) ? "info" : "warn")
end

function reset_years!(m)
    c = current_country()
    f = joinpath(cdir(c), "settings.json")
    isfile(f) && rm(f)
    init_years!(m)
    flash!(m, "Dataset values restored (settings.json removed)", "info")
end

# ====================================================================== scenario manager
const NAME_RE = r"^[A-Za-z0-9+_\-]{1,30}$"

function init_scen!(m)
    c = current_country()
    v = safe(() -> S.scenarios(c), D[])
    rows = D[]
    for s in v
        sh = get(s, "shocks", Any[])
        summ = join([shock_text(x) for x in sh[1:min(end, 3)]], "; ") * (length(sh) > 3 ? "; ..." : "")
        push!(rows, D("name" => string(s["name"]), "description" => string(get(s, "description", "")), "active" => get(s, "active", true) == true,
            "nshocks" => length(sh), "summary" => summ))
    end
    quiet(m) do
        m.scen_rows[] = rows
        any(r -> r["name"] == m.scen_sel[], rows) || (m.scen_sel[] = "base")
    end
    select_scen!(m)
end

function select_scen!(m)
    r = findfirst(r -> r["name"] == m.scen_sel[], m.scen_rows[])
    r === nothing && return
    m.edit_name[] = m.scen_rows[][r]["name"]
    m.edit_desc[] = m.scen_rows[][r]["description"]
end

function scen_modify!(f, m, okmsg)
    c = current_country()
    v = safe(() -> S.scenarios(c), D[])
    v = [D(string(k) => x for (k, x) in s) for s in v]
    err = f(v)
    if err isa String && !isempty(err)
        flash!(m, err, "error")
        return
    end
    try
        S.save_scenarios(c, v)
        flash!(m, okmsg(), "info")
    catch e
        flash!(m, "Could not save scenarios.json: " * sprint(showerror, e), "error")
    end
    init_scen!(m)
end

function scen_new!(m)
    nm = strip(m.new_name[])
    scen_modify!(m, () -> "Scenario '$nm' created") do v
        occursin(NAME_RE, nm) || return "Invalid name '$nm' (1-30 characters: letters, digits, + - _)"
        any(s -> s["name"] == nm, v) && return "Scenario '$nm' already exists"
        push!(v, D("name" => nm, "description" => strip(m.new_desc[]), "active" => true, "shocks" => Any[]))
        m.scen_sel[] = nm; m.new_name[] = ""; m.new_desc[] = ""
        ""
    end
end

function scen_copy!(m)
    src = m.scen_sel[]
    scen_modify!(m, () -> "Scenario '$src' copied to '$(m.scen_sel[])'") do v
        i = findfirst(s -> s["name"] == src, v)
        i === nothing && return "Select a scenario"
        k = 1; nm = "$src-copy"
        while any(s -> s["name"] == nm, v)
            k += 1; nm = "$src-copy$k"
        end
        nm = first(nm, 30)
        s = deepcopy(v[i]); s["name"] = nm; s["description"] = "copy of $src: " * string(get(s, "description", ""))
        push!(v, s)
        m.scen_sel[] = nm
        ""
    end
end

function scen_delete!(m)
    nm = m.scen_sel[]
    scen_modify!(m, () -> "Scenario '$nm' deleted") do v
        nm == "base" && return "'base' cannot be deleted"
        i = findfirst(s -> s["name"] == nm, v)
        i === nothing && return "Select a scenario"
        deleteat!(v, i)
        m.scen_sel[] = "base"
        ""
    end
end

function scen_rename!(m)
    old = m.scen_sel[]; nm = strip(m.edit_name[])
    scen_modify!(m, () -> old == nm ? "Description of '$nm' saved" : "Scenario '$old' renamed to '$nm'") do v
        i = findfirst(s -> s["name"] == old, v)
        i === nothing && return "Select a scenario"
        if nm != old
            old == "base" && return "'base' cannot be renamed"
            occursin(NAME_RE, nm) || return "Invalid name '$nm'"
            any(s -> s["name"] == nm, v) && return "Scenario '$nm' already exists"
        end
        v[i]["name"] = nm; v[i]["description"] = strip(m.edit_desc[])
        m.scen_sel[] = nm
        ""
    end
end

function scen_toggle!(m)
    nm = m.scen_sel[]
    scen_modify!(m, () -> "Scenario '$nm' (de)activated") do v
        i = findfirst(s -> s["name"] == nm, v)
        i === nothing && return "Select a scenario"
        v[i]["active"] = !(get(v[i], "active", true) == true)
        ""
    end
end

scen_all!(m, active::Bool) = scen_modify!(m, () -> active ? "All scenarios active" : "Only base active") do v
    for s in v
        s["active"] = active || s["name"] == "base"
    end
    ""
end

# ====================================================================== shock designer
catalog() = safe(() -> S.shock_catalog(), D[])
catentry(id) = (i = findfirst(x -> string(x["id"]) == id, catalog()); i === nothing ? nothing : catalog()[i])

function init_designer!(m, scen::String)
    c = current_country()
    v = safe(() -> S.scenarios(c), D[])
    st = safe(() -> S.settings(c), D())
    info = safe(() -> S.country_info(c), D())
    by = Int(get(info, "base_year", 2017)); fy = Int(get(st, "final_year", by + 20))
    want = scen
    names = [string(s["name"]) for s in v]
    if !(want in names) || isempty(want)
        want = length(names) > 1 ? names[2] : "base"
    end
    cat = catalog()
    quiet(m) do
        m.store[] = [D(string(k) => x for (k, x) in s) for s in v]
        m.des_scen_opts[] = names
        m.catalog_opts[] = [D("label" => "$(x["label"])  [$(x["id"])]", "value" => string(x["id"])) for x in cat]
        m.des_year_opts[] = collect(by:fy)
        m.des_scen[] = want
        m.des_dirty[] = false
        if isempty(m.des_param[]) && !isempty(cat)
            m.des_param[] = string(cat[1]["id"])
        end
        m.des_from[] = clamp(m.des_from[] == 0 ? by + 8 : m.des_from[], by, fy)
        m.des_to[] = fy
    end
    des_param_changed!(m)
    des_load_scen!(m)
end

cur_scen(m) = (i = findfirst(s -> s["name"] == m.des_scen[], m.store[]); i === nothing ? nothing : m.store[][i])

function des_load_scen!(m)
    s = cur_scen(m)
    shocks = s === nothing ? Any[] : get(s, "shocks", Any[])
    m.des_rows[] = [[string(get(x, "param", "")), (it = string.(get(x, "items", Any[])); length(it) > 8 ? join(it[1:8], ", ") * " ... (+$(length(it) - 8))" : join(it, ", ")),
                     string(get(x, "mode", "")), _shock_value_text(x), string(get(x, "from", "")), string(something(get(x, "to", nothing), "last"))] for x in shocks]
    quiet(m) do
        m.des_idx[] = -1
        ps = unique([string(get(x, "param", "")) for x in shocks])
        # all catalog parameters; those with shocks in this scenario first and marked
        cat = catalog(); ids = [string(x["id"]) for x in cat]
        order = vcat(filter(in(ids), ps), filter(!in(ps), ids))
        m.mat_param_opts[] = [D("label" => (e = catentry(p); (p in ps ? "* " : "") * (e === nothing ? p : "$(e["label"]) [$p]")), "value" => p) for p in order]
        m.mat_param[] in order || (m.mat_param[] = !isempty(ps) ? ps[1] : (m.des_param[] in order ? m.des_param[] : (isempty(order) ? "" : order[1])))
    end
    mat_param_changed!(m)
end

function des_param_changed!(m)
    c = current_country()
    e = catentry(m.des_param[])
    e === nothing && return
    dom = string(get(e, "domain", ""))
    items = isempty(dom) ? String[] : string.(safe(() -> S.domain_items(c, dom), String[]))
    modes = string.(get(e, "modes", ["pct"]))
    quiet(m) do
        m.des_param_label[] = string(e["label"]); m.des_param_desc[] = string(get(e, "description", ""))
        m.des_param_unit[] = string(get(e, "unit", "")); m.des_param_domain[] = isempty(dom) ? "economy-wide" : dom
        m.des_item_opts[] = items
        m.des_items[] = filter(in(items), m.des_items[])
        m.des_mode_opts[] = modes
        m.des_mode[] in modes || (m.des_mode[] = modes[1])
        m.des_mode_help[] = get(MODE_HELP, m.des_mode[], "")
    end
end

function des_pick!(m)
    s = cur_scen(m); i = m.des_idx[]
    (s === nothing || i < 0 || i >= length(get(s, "shocks", Any[]))) && return
    x = s["shocks"][i+1]
    quiet(m) do
        m.des_param[] = string(get(x, "param", ""))
    end
    des_param_changed!(m)
    quiet(m) do
        m.des_items[] = string.(get(x, "items", Any[]))
        m.des_mode[] = string(get(x, "mode", ""))
        m.des_mode_help[] = get(MODE_HELP, m.des_mode[], "")
        m.des_value[] = Float64(get(x, "value", 0))
        m.des_from[] = Int(get(x, "from", m.des_from[]))
        t = get(x, "to", nothing)
        m.des_to[] = t === nothing ? last(m.des_year_opts[]) : Int(t)
    end
end

function des_add!(m, update::Bool)
    s = cur_scen(m)
    s === nothing && return flash!(m, "Choose a scenario", "error")
    s["name"] == "base" && return flash!(m, "'base' has no shocks - choose or create another scenario", "error")
    e = catentry(m.des_param[])
    e === nothing && return flash!(m, "Choose a shock parameter", "error")
    !isempty(m.des_item_opts[]) && isempty(m.des_items[]) && return flash!(m, "Mark at least one item", "error")
    m.des_mode[] in string.(e["modes"]) || return flash!(m, "Mode $(m.des_mode[]) not allowed for $(e["id"])", "error")
    m.des_from[] > m.des_to[] && return flash!(m, "Start year after end year", "error")
    v = m.des_value[]
    (v isa Number && isfinite(v)) || return flash!(m, "Invalid value", "error")
    x = D("param" => string(e["id"]), "items" => copy(m.des_items[]), "from" => m.des_from[], "to" => m.des_to[],
          "mode" => m.des_mode[], "value" => Float64(v))
    sh = get!(s, "shocks", Any[])
    sh isa Vector{Any} || (s["shocks"] = sh = Any[sh...])
    if update
        i = m.des_idx[]
        (i < 0 || i >= length(sh)) && return flash!(m, "Select a shock in the list first", "error")
        sh[i+1] = x
    else
        push!(sh, x)
    end
    m.des_dirty[] = true
    des_load_scen!(m)
    flash!(m, update ? "Shock updated (not yet saved)" : "Shock added to $(s["name"]) (not yet saved)", "info")
end

function des_remove!(m)
    s = cur_scen(m); i = m.des_idx[]
    (s === nothing || i < 0 || i >= length(get(s, "shocks", Any[]))) && return flash!(m, "Select a shock in the list first", "error")
    deleteat!(s["shocks"], i + 1)
    m.des_dirty[] = true
    des_load_scen!(m)
end

function des_save!(m)
    c = current_country()
    try
        S.save_scenarios(c, m.store[])
        m.des_dirty[] = false
        flash!(m, "scenarios.json saved", "info")
    catch e
        flash!(m, "Could not save: " * sprint(showerror, e), "error")
    end
end

# ---------------------------------------------------------------- shock matrix (items x years, editable)
const ECONWIDE = "(economy-wide)"

_numtxt(v) = isinteger(v) && abs(v) < 1e15 ? string(Int(v)) : string(round(v, sigdigits = 6))

"Value column of the shock list: the size, or the range of by-year sizes of a matrix shock."
function _shock_value_text(x)
    pr = get(x, "profile", nothing)
    (pr === nothing || isempty(pr)) && return fmt(Float64(get(x, "value", 0)))
    vs = Float64[Float64(v) for v in values(pr)]
    lo, hi = extrema(vs)
    lo == hi ? fmt(lo) * " (by year)" : "by year: " * fmt(lo) * " .. " * fmt(hi)
end

"Years of a shock (matrix columns): the profile years, or from..to."
function _shock_cells(x, yrs)
    pr = get(x, "profile", nothing)
    if pr !== nothing && !isempty(pr)
        return [(parse(Int, string(k)), Float64(v)) for (k, v) in pairs(pr) if parse(Int, string(k)) in yrs]
    end
    f = Int(get(x, "from", first(yrs))); t = get(x, "to", nothing); t = t === nothing ? last(yrs) : Int(t)
    v = Float64(get(x, "value", 0))
    [(y, v) for y in yrs if f <= y <= t]
end

function _mat_rows_items(c, p)
    e = catentry(p)
    dom = e === nothing ? "" : string(get(e, "domain", ""))
    isempty(dom) ? [ECONWIDE] : string.(safe(() -> S.domain_items(c, dom), String[]))
end

function mat_param_changed!(m)
    s = cur_scen(m); p = m.mat_param[]
    e = catentry(p)
    modes = e === nothing ? String[] : string.(get(e, "modes", ["pct"]))
    used = s === nothing ? String[] : unique([string(get(x, "mode", "")) for x in get(s, "shocks", Any[]) if string(get(x, "param", "")) == p])
    quiet(m) do
        m.mat_mode_opts[] = modes
        if !(m.mat_mode[] in modes) || (!isempty(used) && !(m.mat_mode[] in used))
            m.mat_mode[] = !isempty(used) && used[1] in modes ? used[1] : (isempty(modes) ? "" : modes[1])
        end
        m.mat_unit[] = e === nothing ? "" : string(get(e, "unit", ""))
    end
    build_matrix!(m)
end

"Load the matrix of the current scenario / parameter / mode from the shock list."
function build_matrix!(m)
    c = current_country()
    s = cur_scen(m); p = m.mat_param[]; md = m.mat_mode[]
    by = isempty(m.des_year_opts[]) ? 0 : first(m.des_year_opts[])
    yrs = filter(>(by), m.des_year_opts[])            # shocks start after the base year
    if s === nothing || isempty(p)
        quiet(m) do
            m.mat_years[] = yrs; m.mat_items[] = String[]; m.mat_vals[] = VS[]; m.mat_note[] = ""
        end
        return
    end
    items = _mat_rows_items(c, p)
    ix = Dict(it => i for (i, it) in enumerate(items))
    V = [Union{Nothing,Float64}[nothing for _ in yrs] for _ in items]
    yix = Dict(y => j for (j, y) in enumerate(yrs))
    nother = 0; summed = false
    for x in get(s, "shocks", Any[])
        string(get(x, "param", "")) == p || continue
        if string(get(x, "mode", "")) != md
            nother += 1; continue
        end
        its = string.(get(x, "items", Any[]))
        its = isempty(its) ? items : its
        for it in its, (y, v) in _shock_cells(x, yrs)
            i = get(ix, lowercase(it), get(ix, it, 0)); i == 0 && continue
            j = yix[y]
            if V[i][j] === nothing
                V[i][j] = v
            else
                V[i][j] += v; summed = true
            end
        end
    end
    note = String[]
    nother > 0 && push!(note, "$nother other shock(s) of $p use another mode - they are kept when the matrix is saved (choose that mode to see them).")
    summed && push!(note, "Several shocks hit the same item and year: the matrix shows their sum and saving replaces them by one shock per row.")
    quiet(m) do
        m.mat_years[] = yrs
        m.mat_items[] = items
        m.mat_vals[] = [[v === nothing ? "" : _numtxt(v) for v in r] for r in V]
        m.mat_note[] = join(note, " ")
        m.mat_fill_from[] in yrs || (m.mat_fill_from[] = isempty(yrs) ? 0 : first(yrs))
        m.mat_fill_to[] in yrs || (m.mat_fill_to[] = isempty(yrs) ? 0 : last(yrs))
    end
end

"Save the edited matrix (JSON payload from the browser) as shocks of the scenario and write scenarios.json."
function mat_save!(m, payload::AbstractString)
    c = current_country()
    s = cur_scen(m); p = m.mat_param[]; md = m.mat_mode[]
    quiet(m) do
        m.mat_payload[] = ""
    end
    s === nothing && return flash!(m, "Choose a scenario", "error")
    s["name"] == "base" && return flash!(m, "'base' has no shocks - choose or create another scenario", "error")
    e = catentry(p)
    e === nothing && return flash!(m, "Choose a shock parameter", "error")
    md in string.(get(e, "modes", String[])) || return flash!(m, "Mode $md not allowed for $p", "error")
    vals = try
        [[string(v) for v in r] for r in JSON3.read(payload)["vals"]]
    catch err
        return flash!(m, "Could not read the matrix: " * sprint(showerror, err), "error")
    end
    items = m.mat_items[]; yrs = m.mat_years[]
    (length(vals) == length(items) && all(length(r) == length(yrs) for r in vals)) ||
        return flash!(m, "The matrix does not match the parameter - reload it", "error")
    rng = Dict("govclos" => 1:6, "siclos" => 1:5, "rowclos" => 1:4)
    # rows -> by-year values
    rows = Tuple{String,Vector{Tuple{Int,Float64}}}[]
    for (i, it) in enumerate(items)
        cells = Tuple{Int,Float64}[]
        for (j, y) in enumerate(yrs)
            t = strip(replace(vals[i][j], "," => "."))
            isempty(t) && continue
            v = tryparse(Float64, t)
            (v === nothing || !isfinite(v)) && return flash!(m, "Invalid value '$(vals[i][j])' for $it, $y", "error")
            if haskey(rng, p) && !(isinteger(v) && Int(v) in rng[p])
                return flash!(m, "$p must be an integer in $(rng[p]) ($it, $y)", "error")
            end
            push!(cells, (y, v))
        end
        isempty(cells) || push!(rows, (it, cells))
    end
    # one shock per distinct by-year profile (items with the same profile are grouped)
    groups = Dict{Vector{Tuple{Int,Float64}},Vector{String}}()
    order = Vector{Tuple{Int,Float64}}[]
    for (it, cells) in rows
        haskey(groups, cells) || (groups[cells] = String[]; push!(order, cells))
        push!(groups[cells], it)
    end
    new = Any[]
    for cells in order
        its = groups[cells] == [ECONWIDE] ? String[] : groups[cells]
        ys = first.(cells); vs = last.(cells)
        j1 = findfirst(==(ys[1]), yrs)
        contiguous = ys == yrs[j1:j1+length(ys)-1]
        x = D("param" => p, "items" => its, "from" => ys[1], "to" => ys[end], "mode" => md, "value" => vs[1])
        if !(contiguous && all(==(vs[1]), vs))
            x["profile"] = NamedTuple{Tuple(Symbol.(string.(ys)))}(Tuple(vs))   # years in order in scenarios.json
        end
        push!(new, x)
    end
    old = get(s, "shocks", Any[])
    pos = findfirst(x -> string(get(x, "param", "")) == p && string(get(x, "mode", "")) == md, old)
    keep = Any[x for x in old if !(string(get(x, "param", "")) == p && string(get(x, "mode", "")) == md)]
    pos = pos === nothing ? length(keep) + 1 : min(pos, length(keep) + 1)
    s["shocks"] = Any[keep[1:pos-1]..., new..., keep[pos:end]...]
    try
        S.save_scenarios(c, m.store[])
        m.des_dirty[] = false
    catch err
        m.des_dirty[] = true
        des_load_scen!(m)
        return flash!(m, "Could not save: " * sprint(showerror, err), "error")
    end
    des_load_scen!(m)
    flash!(m, "Shock matrix saved: $(length(new)) shock(s) of $p ($md) in scenario $(s["name"]) - scenarios.json written", "info")
end

# ====================================================================== results
function load_results!(m)
    c = current_country()
    quiet(m) do
        opts = run_options(c)
        m.run_opts[] = opts
        ids = [o["value"] for o in opts]
        okids = [string(r["run_id"]) for r in sim_runs(c) if string(get(r, "status", "")) == "OK"]
        (m.res_run[] in ids) || (m.res_run[] = !isempty(okids) ? okids[1] : isempty(ids) ? "" : ids[1])
    end
    rid = m.res_run[]
    if isempty(rid)
        m.run_info[] = ""; return
    end
    rr = filter(r -> string(r["run_id"]) == rid, sim_runs(c))
    if !isempty(rr)
        r = rr[1]; sv = get(r, "solves", D())
        m.run_info[] = string("years ", join(string.(get(r, "years", Any[])), "-"), " | ", get(r, "status", ""), " | started ", get(r, "started", ""),
            " | solves ", get(sv, "optimal", "?"), "/", get(sv, "total", "?"), " optimal")
    end
    df = rtable(c, rid, :macro)
    sc = nrow(df) == 0 ? String[] : unique(df.scenario)
    quiet(m) do
        m.scen_opts[] = sc
        keep = filter(in(sc), m.res_scens[])
        m.res_scens[] = isempty(keep) ? sc[1:min(end, 8)] : keep
        nb = filter(!=("base"), sc)
        m.dash_scen[] in sc && m.dash_scen[] != "base" || (m.dash_scen[] = isempty(nb) ? "base" : nb[1])
        m.cmp_a[] in sc || (m.cmp_a[] = "base")
        m.cmp_b[] in sc && m.cmp_b[] != "base" || (m.cmp_b[] = isempty(nb) ? "base" : nb[1])
        m.meso_scen[] in sc || (m.meso_scen[] = isempty(nb) ? "base" : nb[1])
        m.mac_scen_all[] in sc || (m.mac_scen_all[] = isempty(nb) ? "base" : nb[1])
        m.export_url[] = ""
    end
    build_tab!(m)
end

function build_tab!(m)
    isempty(m.res_run[]) && return
    t = m.res_tab[]
    try
        t == "macro" && (build_macro!(m); build_macall!(m))
        t == "meso" && build_meso!(m)
        t == "poverty" && build_poverty!(m)
        t == "dashboard" && build_dash!(m)
        t == "compare" && build_cmp!(m)
        t == "downloads" && build_downloads!(m)
    catch e
        @error "report failed" exception = (e, catch_backtrace())
        flash!(m, "Report error: " * sprint(showerror, e), "error")
    end
end

run_years_of(df) = nrow(df) == 0 ? Int[] : sort(unique(df.year))

function build_macro!(m)
    c = current_country(); df = rtable(c, m.res_run[], :macro)
    nrow(df) == 0 && return
    cat = ind_catalog(:macro)
    ids = unique(df.indicator)
    quiet(m) do
        m.mac_ind_opts[] = ind_options(cat, ids)
        m.mac_ind[] in ids || (m.mac_ind[] = "gdp_real" in ids ? "gdp_real" : ids[1])
    end
    ind = m.mac_ind[]; mode = m.res_mode[]
    ser = series_by(df[df.indicator .== ind, :])
    yrs = run_years_of(df)
    tyrs = report_years(c, yrs; all = m.res_allyears[])
    base = get(ser, "base", Dict{Int,Float64}())
    traces = D[]; rows = VS[]
    for (i, s) in enumerate(m.res_scens[])
        haskey(ser, s) || continue
        vals = [transform(get(ser[s], y, NaN), get(base, y, nothing), mode) for y in yrs]
        push!(traces, line_trace(s, yrs, vals, i; dash = s == "base" ? "dot" : "solid"))
        push!(rows, vcat([s], [fmt(transform(get(ser[s], y, NaN), get(base, y, nothing), mode)) for y in tyrs]))
    end
    unit = haskey(cat, ind) ? cat[ind][2] : ""
    m.mac_traces[] = traces
    m.mac_layout[] = plot_layout(ind_label(cat, ind) * " - " * mode_label(mode); ytitle = mode == "pct" ? "%" : unit)
    m.mac_cols[] = vcat(["Scenario"], string.(tyrs))
    m.mac_rows[] = rows
end

function build_macall!(m)
    c = current_country(); df = rtable(c, m.res_run[], :macro)
    nrow(df) == 0 && return
    cat = ind_catalog(:macro); s = m.mac_scen_all[]; mode = m.res_mode[]
    yrs = report_years(c, run_years_of(df); all = m.res_allyears[])
    rows = VS[]
    for ind in unique(df.indicator)
        sub = df[df.indicator .== ind, :]
        ser = series_by(sub)
        haskey(ser, s) || continue
        base = get(ser, "base", Dict{Int,Float64}())
        push!(rows, vcat([ind_label(cat, ind)], [fmt(transform(get(ser[s], y, NaN), get(base, y, nothing), mode)) for y in yrs]))
    end
    m.macall_cols[] = vcat(["Indicator ($(mode_label(mode)))"], string.(yrs))
    m.macall_rows[] = rows
end

function build_meso!(m)
    c = current_country(); df = rtable(c, m.res_run[], :meso)
    nrow(df) == 0 && return
    cat = ind_catalog(:meso)
    groups = unique(string.(df.group))
    quiet(m) do
        m.meso_group_opts[] = groups
        m.meso_group[] in groups || (m.meso_group[] = groups[1])
    end
    dg = df[string.(df.group) .== m.meso_group[], :]
    inds = unique(string.(dg.indicator))
    quiet(m) do
        m.meso_ind_opts[] = ind_options(cat, inds)
        m.meso_ind[] in inds || (m.meso_ind[] = inds[1])
    end
    di = dg[string.(dg.indicator) .== m.meso_ind[], :]
    items = unique(string.(di.item))
    quiet(m) do
        m.meso_item_opts[] = items
        keep = filter(in(items), m.meso_items[])
        m.meso_items[] = isempty(keep) ? items[1:min(end, 6)] : keep
    end
    s = m.meso_scen[]; mode = m.res_mode[]
    yrs = run_years_of(di); tyrs = report_years(c, yrs; all = m.res_allyears[])
    sc = di[di.scenario .== s, :]; bs = di[di.scenario .== "base", :]
    ser = series_by(sc, :item); bser = series_by(bs, :item)
    unit = haskey(cat, m.meso_ind[]) ? cat[m.meso_ind[]][2] : ""
    rows = VS[]
    for it in items
        haskey(ser, it) || continue
        b = get(bser, it, Dict{Int,Float64}())
        push!(rows, vcat([it], [fmt(transform(get(ser[it], y, NaN), get(b, y, nothing), mode)) for y in tyrs]))
    end
    if !(unit in ("index", "%")) && length(items) > 1
        tot(sr, y) = sum(get(sr[it], y, 0.0) for it in keys(sr))
        push!(rows, vcat(["Total"], [fmt(transform(tot(ser, y), isempty(bser) ? nothing : tot(bser, y), mode)) for y in tyrs]))
    end
    traces = D[]
    for (i, it) in enumerate(m.meso_items[])
        haskey(ser, it) || continue
        b = get(bser, it, Dict{Int,Float64}())
        push!(traces, line_trace(it, yrs, [transform(get(ser[it], y, NaN), get(b, y, nothing), mode) for y in yrs], i))
    end
    m.meso_traces[] = traces
    m.meso_layout[] = plot_layout("$(m.meso_group[]): $(ind_label(cat, m.meso_ind[])) - $s - $(mode_label(mode))"; ytitle = mode == "pct" ? "%" : unit)
    m.meso_cols[] = vcat([m.meso_group[]], string.(tyrs))
    m.meso_rows[] = rows
end

function pov_report_years(c, yrs)
    st = safe(() -> S.settings(c), D())
    py = Int.(collect(get(st, "pov_years", Int[])))
    ys = sort(unique(vcat(py, [first(yrs), Int(get(st, "rep_last", last(yrs))), last(yrs)])))
    filter(in(yrs), ys)
end

function build_poverty!(m)
    c = current_country(); rid = m.res_run[]
    sd = rtable(c, rid, :sdg)
    cat = ind_catalog(:sdg)
    scs = m.res_scens[]
    if nrow(sd) > 0
        inds = unique(string.(sd.indicator))
        quiet(m) do
            m.sdg_ind_opts[] = ind_options(cat, inds)
            m.sdg_ind[] in inds || (m.sdg_ind[] = inds[1])
        end
        yrs = run_years_of(sd); pys = pov_report_years(c, yrs)
        ser = series_by(sd[sd.indicator .== m.sdg_ind[], :])
        m.sdg_traces[] = [line_trace(s, yrs, [get(ser[s], y, NaN) for y in yrs], i; dash = s == "base" ? "dot" : "solid") for (i, s) in enumerate(scs) if haskey(ser, s)]
        m.sdg_layout[] = plot_layout(ind_label(cat, m.sdg_ind[]); ytitle = haskey(cat, m.sdg_ind[]) ? cat[m.sdg_ind[]][2] : "")
        rows = VS[]
        for ind in inds
            si = series_by(sd[sd.indicator .== ind, :])
            for s in scs
                haskey(si, s) && push!(rows, vcat(["$(ind_label(cat, ind)) - $s"], [fmt(get(si[s], y, NaN)) for y in pys]))
            end
        end
        m.sdg_cols[] = vcat(["Indicator - scenario"], string.(pys)); m.sdg_rows[] = rows
    end
    pv = rtable(c, rid, :poverty)
    if nrow(pv) > 0
        st = safe(() -> S.settings(c), D())
        yrs = run_years_of(pv)
        pys = pov_report_years(c, yrs)
        iys = filter(in(yrs), Int.(collect(get(st, "ineq_years", pys))))
        isempty(iys) && (iys = pys)
        hcol = "household" in names(pv) ? :household : Symbol(names(pv)[3])
        cols = ["Household - scenario"]; append!(cols, ["P0 $y (%)" for y in pys]); append!(cols, ["Gini $y" for y in iys])
        rows = VS[]
        for h in unique(string.(pv[!, hcol])), s in scs
            sub = pv[(string.(pv[!, hcol]) .== h) .& (pv.scenario .== s), :]
            nrow(sub) == 0 && continue
            g(ind, y) = (r = sub[(sub.indicator .== ind) .& (sub.year .== y), :value]; isempty(r) ? "" : fmt(r[1]))
            push!(rows, vcat(["$h - $s"], [g("p0", y) for y in pys], [g("gini", y) for y in iys]))
        end
        m.pov_cols[] = cols; m.pov_rows[] = rows
    end
    ed = rtable(c, rid, :education)
    if nrow(ed) > 0
        yrs = run_years_of(ed); pys = pov_report_years(c, yrs)
        ccol = "cycle" in names(ed) ? :cycle : Symbol(names(ed)[3])
        ecat = ind_catalog(:education)
        rows = VS[]
        for ind in unique(string.(ed.indicator)), cy in unique(string.(ed[!, ccol])), s in scs
            sub = ed[(string.(ed.indicator) .== ind) .& (string.(ed[!, ccol]) .== cy) .& (ed.scenario .== s), :]
            nrow(sub) == 0 && continue
            push!(rows, vcat(["$(ind_label(ecat, ind)) - $cy - $s"], [(r = sub[sub.year .== y, :value]; isempty(r) ? "" : fmt(r[1])) for y in pys]))
        end
        m.edu_cols[] = vcat(["Indicator - cycle - scenario"], string.(pys)); m.edu_rows[] = rows
    end
end

function getval(df, s, ind, y)
    nrow(df) == 0 && return NaN
    r = df[(df.scenario .== s) .& (string.(df.indicator) .== ind) .& (df.year .== y), :value]
    isempty(r) ? NaN : Float64(r[1])
end

function build_dash!(m)
    c = current_country(); rid = m.res_run[]
    mac = rtable(c, rid, :macro); sd = rtable(c, rid, :sdg); pv = rtable(c, rid, :poverty)
    nrow(mac) == 0 && return
    s = m.dash_scen[]
    yrs = run_years_of(mac); fy = last(yrs); m.dash_year[] = fy
    st = safe(() -> S.settings(c), D())
    rf = Int(get(st, "rep_first", first(yrs))); rl = Int(get(st, "rep_last", fy))
    avg(sc) = (v = [getval(mac, sc, "gdp_growth", y) for y in yrs if rf < y <= rl]; v = filter(isfinite, v); isempty(v) ? NaN : mean(v))
    p0(sc) = (v = getval(sd, sc, "p0", fy); isfinite(v) ? v : (nrow(pv) > 0 ? (r = pv[(pv.scenario .== sc) .& (string.(pv.indicator) .== "p0") .& (pv.year .== fy) .& (string.(pv[!, 3]) .== "total"), :value]; isempty(r) ? NaN : r[1]) : NaN))
    cards = D[]
    function card(label, b, v, unit, lowerbetter, color; pct = false)
        d = v - b
        good = isfinite(d) && (lowerbetter ? d < 0 : d > 0)
        dtxt = !isfinite(d) ? "" : pct ? @sprintf("%+.2f%%", b == 0 ? 0.0 : 100(v / b - 1)) : (d >= 0 ? "+" : "") * fmt(d)
        push!(cards, D("label" => label, "value" => fmt(v) * (isempty(unit) ? "" : " " * unit), "base" => fmt(b), "delta" => dtxt,
            "sign" => abs(d) < 1e-12 ? "" : good ? "pos" : "neg", "color" => color))
    end
    card("Real GDP growth $(rf)-$(rl)", avg("base"), avg(s), "%", false, NAVY)
    card("GDP per capita $fy", getval(mac, "base", "gdp_per_capita", fy), getval(mac, s, "gdp_per_capita", fy), "", false, TEAL; pct = true)
    card("Poverty headcount $fy", p0("base"), p0(s), "%", true, ORANGE)
    card("Under-5 mortality $fy", getval(sd, "base", "u5mr", fy), getval(sd, s, "u5mr", fy), "", true, "#7030A0")
    card("Government borrowing $fy", getval(mac, "base", "gov_borrowing_gdp", fy), getval(mac, s, "gov_borrowing_gdp", fy), "% GDP", true, GREY)
    card("Unemployment $fy", getval(mac, "base", "unemployment", fy), getval(mac, s, "unemployment", fy), "%", true, "#548235")
    m.dash_cards[] = cards
    cat = ind_catalog(:macro)
    ser(df, sc, ind) = [getval(df, sc, ind, y) for y in yrs]
    m.dash_t1[] = [line_trace("base", yrs, ser(mac, "base", "gdp_real"), 1; dash = "dot"), line_trace(s, yrs, ser(mac, s, "gdp_real"), 2)]
    m.dash_l1[] = plot_layout("Real GDP"; ytitle = haskey(cat, "gdp_real") ? cat["gdp_real"][2] : "", height = 300)
    tr = D[]
    for (i, ind) in enumerate(["gdp_real", "cons_real", "inv_real", "gov_cons", "exports", "imports"])
        b = ser(mac, "base", ind); v = ser(mac, s, ind)
        push!(tr, line_trace(ind_label(cat, ind) |> x -> split(x, " (")[1], yrs, [b[k] == 0 ? NaN : 100(v[k] / b[k] - 1) for k in eachindex(yrs)], i; width = 2))
    end
    m.dash_t2[] = tr; m.dash_l2[] = plot_layout("$s: % deviation from base"; ytitle = "%", height = 300)
    pb = [(v = getval(sd, "base", "p0", y); v) for y in yrs]; ps = [getval(sd, s, "p0", y) for y in yrs]
    m.dash_t3[] = [line_trace("base", yrs, pb, 1; dash = "dot"), line_trace(s, yrs, ps, 2)]
    m.dash_l3[] = plot_layout("Poverty headcount (%)"; ytitle = "%", height = 300)
    if nrow(sd) > 0
        scat = ind_catalog(:sdg)
        inds = unique(string.(sd.indicator))
        devs = [(b = getval(sd, "base", i, fy); v = getval(sd, s, i, fy); b == 0 ? 0.0 : 100(v / b - 1)) for i in inds]
        m.dash_t4[] = [D("x" => [split(ind_label(scat, i), " (")[1] for i in inds], "y" => devs, "type" => "bar", "name" => s,
            "marker" => D("color" => [d < 0 ? TEAL : ORANGE for d in devs]))]
        m.dash_l4[] = plot_layout("SDG indicators $fy: % deviation from base"; ytitle = "%", height = 300)
    end
end

function build_cmp!(m)
    c = current_country(); mac = rtable(c, m.res_run[], :macro)
    nrow(mac) == 0 && return
    yrs = run_years_of(mac)
    st = safe(() -> S.settings(c), D())
    quiet(m) do
        m.cmp_year_opts[] = yrs
        m.cmp_year[] in yrs || (m.cmp_year[] = Int(get(st, "rep_last", last(yrs))) in yrs ? Int(st["rep_last"]) : last(yrs))
    end
    a, b, y = m.cmp_a[], m.cmp_b[], m.cmp_year[]
    cat = ind_catalog(:macro)
    rows = VS[]
    for ind in unique(string.(mac.indicator))
        va = getval(mac, a, ind, y); vb = getval(mac, b, ind, y)
        push!(rows, [ind_label(cat, ind), fmt(va), fmt(vb), fmt(vb - va), va == 0 || !isfinite(va) ? "" : @sprintf("%+.2f", 100(vb / va - 1))])
    end
    m.cmp_cols[] = ["Indicator ($y)", "A: $a", "B: $b", "B - A", "% B vs A"]
    m.cmp_rows[] = rows
    tr = D[]
    for (i, ind) in enumerate(["gdp_real", "cons_real", "inv_real", "gov_cons", "exports", "imports"])
        sa = [getval(mac, a, ind, t) for t in yrs]; sb = [getval(mac, b, ind, t) for t in yrs]
        all(isnan, sa) && continue
        push!(tr, line_trace(split(ind_label(cat, ind), " (")[1], yrs, [sa[k] == 0 ? NaN : 100(sb[k] / sa[k] - 1) for k in eachindex(yrs)], i; width = 2))
    end
    m.cmp_traces[] = tr
    m.cmp_layout[] = plot_layout("$b compared with $a: % difference"; ytitle = "%")
end

function results_dir(c, rid)
    joinpath(cdir(c), "results", rid)
end

function build_downloads!(m)
    c = current_country(); rid = m.res_run[]
    d = results_dir(c, rid)
    isdir(d) || (m.dl_files[] = D[]; return)
    m.dl_files[] = [D("name" => f, "size" => fmt(filesize(joinpath(d, f)) / 1024, digits = 1) * " KB",
                      "url" => "/files/$(HTTP.escapeuri(c))/$(HTTP.escapeuri(rid))/$(HTTP.escapeuri(f))") for f in readdir(d) if isfile(joinpath(d, f))]
end

"""Excel export with XLSX.jl: macro indicators (levels and deviations), SDG, poverty, government."""
function export_excel!(m)
    c = current_country(); rid = m.res_run[]
    isempty(rid) && return flash!(m, "Choose a run", "error")
    mac = rtable(c, rid, :macro)
    nrow(mac) == 0 && return flash!(m, "No macro results", "error")
    scs = isempty(m.res_scens[]) ? unique(mac.scenario) : m.res_scens[]
    yrs = report_years(c, run_years_of(mac); all = m.res_allyears[])
    cat = ind_catalog(:macro)
    function wide(df, mode, catx)
        out = DataFrame(scenario = String[], indicator = String[], label = String[])
        for y in yrs
            out[!, string(y)] = Union{Missing,Float64}[]
        end
        for ind in unique(string.(df.indicator)), s in scs
            ser = series_by(df[(string.(df.indicator) .== ind), :])
            haskey(ser, s) || continue
            base = get(ser, "base", Dict{Int,Float64}())
            vals = [(v = transform(get(ser[s], y, NaN), get(base, y, nothing), mode); isfinite(v) ? v : missing) for y in yrs]
            push!(out, vcat([s, ind, ind_label(catx, ind)], vals))
        end
        out
    end
    sheets = Pair{String,DataFrame}[]
    push!(sheets, "macro_levels" => wide(mac, "level", cat))
    push!(sheets, "macro_pct_dev" => wide(mac, "pct", cat))
    for (t, nm) in ((:sdg, "sdg"), (:gov, "government"))
        df = rtable(c, rid, t)
        nrow(df) > 0 && push!(sheets, nm => wide(df, "level", ind_catalog(t)))
    end
    pv = rtable(c, rid, :poverty)
    nrow(pv) > 0 && push!(sheets, "poverty" => pv[in.(pv.scenario, Ref(scs)) .& in.(pv.year, Ref(yrs)), :])
    info = DataFrame(item = ["country", "run", "scenarios", "years", "created", "engine"],
                     value = [c, rid, join(scs, ", "), join(string.(yrs), ", "), string(now()), IS_MOCK ? "mock (synthetic)" : "SDGSIM"])
    pushfirst!(sheets, "info" => info)
    fname = "report-" * Dates.format(now(), "yyyymmdd-HHMMSS") * ".xlsx"
    path = joinpath(results_dir(c, rid), fname)
    try
        XLSX.writetable(path, sheets; overwrite = true)
    catch e
        return flash!(m, "Excel export failed: " * sprint(showerror, e), "error")
    end
    m.export_url[] = "/files/$(HTTP.escapeuri(c))/$(HTTP.escapeuri(rid))/$(HTTP.escapeuri(fname))"
    build_downloads!(m)
    flash!(m, "Excel report written: $fname", "info")
end

# ====================================================================== calibration report
function init_calib!(m)
    c = current_country()
    cr = calib_run(c)
    m.calib_exists[] = cr !== nothing
    m.years_warning[] = years_mismatch(c)
    if cr === nothing
        m.calib_rows[] = VS[]; m.calib_traces[] = D[]; m.solve_rows[] = VS[]; m.calgdp_rows[] = VS[]
        return
    end
    sv = get(cr, "solves", D())
    ok = string(get(cr, "status", "")) == "OK"
    m.calib_rows[] = [
        ["Status", string(get(cr, "status", "")), ok ? "ok" : "bad"],
        ["Message", string(get(cr, "message", "")), "info"],
        ["Years", join(string.(get(cr, "years", Any[])), " - "), "info"],
        ["Started / finished", string(get(cr, "started", ""), "  /  ", get(cr, "finished", "")), "info"],
        ["Solves", string(get(sv, "optimal", "?"), " optimal of ", get(sv, "total", "?")), get(sv, "optimal", -1) == get(sv, "total", -2) ? "ok" : "warn"],
    ]
    sol = rtable(c, "calib", :solve)
    if nrow(sol) > 0
        cols = names(sol)
        m.solve_cols[] = cols
        m.solve_rows[] = [[x isa Number ? (x isa AbstractFloat && abs(x) < 1e-3 && x != 0 ? @sprintf("%.2e", x) : fmt(x)) : string(x) for x in r] for r in eachrow(sol)]
    end
    mac = rtable(c, "calib", :macro)
    yrs = run_years_of(mac)
    calc = nrow(mac) == 0 ? Dict{Int,Float64}() : get(series_by(mac[string.(mac.indicator) .== "gdp_growth", :]), "base", Dict{Int,Float64}())
    tgt = nrow(mac) == 0 ? Dict{Int,Float64}() : get(series_by(mac[string.(mac.indicator) .== "gdp_growth_target", :]), "base", Dict{Int,Float64}())
    if isempty(tgt)      # target from the input workbook (gdpgrw, share)
        b = safe(() -> symbol_block(cdir(c), "gdpgrw"), nothing)
        if b !== nothing
            for r in b["rows"]
                y = tryparse(Int, string(r[1])); (y === nothing || length(r) < 2 || !(r[2] isa Number)) && continue
                tgt[y] = abs(r[2]) < 1 ? 100 * r[2] : r[2]
            end
        end
    end
    ys = isempty(yrs) ? Int[] : yrs[2:end]
    m.calib_traces[] = [line_trace("GDP growth target", ys, [get(tgt, y, NaN) for y in ys], 2; dash = "dash"),
                        line_trace("Calibrated path", ys, [get(calc, y, NaN) for y in ys], 1)]
    m.calib_layout[] = plot_layout("Real GDP growth (%)"; ytitle = "%", height = 330)
    m.calgdp_cols[] = ["Year", "Target %", "Calibrated %", "Difference"]
    m.calgdp_rows[] = [[string(y), fmt(get(tgt, y, NaN), digits = 3), fmt(get(calc, y, NaN), digits = 3),
                        fmt(get(calc, y, NaN) - get(tgt, y, NaN), digits = 4)] for y in ys]
end

# ====================================================================== help
function init_help!(m)
    m.cat_cols[] = ["Id", "Label", "Domain", "Unit", "Modes", "Description"]
    m.cat_rows[] = [[string(x["id"]), string(x["label"]), string(get(x, "domain", "")), string(get(x, "unit", "")),
                     join(string.(get(x, "modes", Any[])), ", "), string(get(x, "description", ""))] for x in catalog()]
end


# ====================================================================== microsimulation
const HAS_MS = isdefined(S, :microsim)
const MS_METRICS_APP = [("p0", "Poverty headcount (FGT0)", "%"), ("p1", "Poverty gap (FGT1)", "%"), ("p2", "Poverty severity (FGT2)", "%"),
    ("gini", "Gini coefficient", "x100"), ("theil", "Theil T", "x100"), ("mean_welfare", "Mean welfare", ""),
    ("poor_mn", "Number of poor", "million"), ("pop_mn", "Population", "million")]
const MS_TIER_LABEL = Dict("persons" => "persons - households and persons (occupations, wages, income sources)",
    "households" => "households - survey consumption and budget shares (no person-level labour data)",
    "synthetic" => "synthetic - no survey microdata: lognormal households of the poverty module")

ms_has(c, rid) = !isempty(rid) && isfile(joinpath(cdir(c), "results", rid, "microsim", "info.json"))
ms_can(c, rid) = !isempty(rid) && isfile(joinpath(cdir(c), "results", rid, "microlink.csv"))

function mstable(c, rid, t::Symbol)
    k = (c, rid, Symbol("ms_", t))
    haskey(RCACHE, k) && return RCACHE[k]
    df = safe(() -> S.microsim_results(c, rid, t), DataFrame())
    "scenario" in names(df) && (df.scenario = string.(df.scenario))
    RCACHE[k] = df
end

function init_microsim!(m)
    c = current_country()
    if !HAS_MS
        m.ms_available[] = false; m.ms_has[] = false; m.ms_can[] = false
        m.ms_avail_msg[] = "The model module has no microsimulation (mock model)."
        return
    end
    info = safe(() -> S.microsim_info(c), D("available" => false))
    st = safe(() -> S.settings(c), D())
    mo = get(st, "microsim", D())
    quiet(m) do
        m.ms_available[] = get(info, "available", false) == true
        m.ms_tier[] = string(get(info, "tier", ""))
        m.ms_info_rows[] = [["Micro database", get(MS_TIER_LABEL, m.ms_tier[], m.ms_tier[])], ["Survey", string(get(info, "survey", ""))],
            ["Survey year", string(something(get(info, "survey_year", nothing), "-"))], ["Households", fmt(get(info, "households", 0))],
            ["Persons", fmt(get(info, "persons", 0))], ["Welfare measure", string(get(info, "welfare_unit", ""))],
            ["Folder", joinpath(cdir(c), "microsim")]]
        m.ms_notes[] = string.(get(info, "notes", Any[]))
        m.ms_avail_msg[] = m.ms_available[] ? "" : "Microsimulation not available for this country: " * join(m.ms_notes[], " ")
        m.ms_occ[] = get(mo, "occupational_choice", true) == true
        m.ms_wage[] = get(mo, "wage_recalibration", true) == true
        m.ms_price[] = get(mo, "price_effects", true) == true
        m.ms_cons[] = get(mo, "macro_consistency", true) == true
        m.ms_iter[] = Float64(get(mo, "iterations", 5))
        m.ms_years[] = string(get(mo, "years", "default")) == "all" ? "all" : "default"
        m.ms_auto[] = get(st, "microsim_after_run", true) == true
        opts = run_options(c)
        m.ms_run_opts[] = opts
        ids = [string(o["value"]) for o in opts]
        if !(m.ms_run[] in ids)
            withms = [i for i in ids if ms_has(c, i)]
            m.ms_run[] = !isempty(withms) ? withms[1] : isempty(ids) ? "" : ids[1]
        end
        m.ms_metric_opts[] = [D("label" => isempty(u) ? l : "$l ($u)", "value" => id) for (id, l, u) in MS_METRICS_APP]
    end
    load_ms!(m)
end

function load_ms!(m)
    c = current_country(); rid = m.ms_run[]
    m.ms_has[] = HAS_MS && ms_has(c, rid)
    m.ms_can[] = HAS_MS && m.ms_available[] && ms_can(c, rid)
    m.ms_report_url[] = ""
    if isempty(rid)
        m.ms_status[] = "No simulation run yet: run the simulations first (Run page)."
    elseif m.ms_has[]
        inf = safe(() -> S.microsim_results(c, rid, :info), D())
        m.ms_status[] = string("Results of run ", rid, ": ", get(inf, "tier", ""), " tier, ", get(inf, "survey", ""), "; reference year ",
            get(inf, "base_year", "?"), ", final year ", get(inf, "final_year", "?"), "; generated ", first(string(get(inf, "generated", "")), 19),
            " in ", get(inf, "seconds", "?"), " s. RUN again to recompute with other options.")
        rep = string(get(inf, "report", ""))
        isempty(rep) || (m.ms_report_url[] = "/msfiles/$(HTTP.escapeuri(c))/$(rid)/$(basename(rep))")
    elseif m.ms_can[]
        m.ms_status[] = "Run $rid has no microsimulation results yet - press RUN MICROSIMULATION."
    elseif m.ms_available[]
        m.ms_status[] = "Run $rid was made before the microsimulation was added (no microlink.csv): run the simulations again."
    else
        m.ms_status[] = m.ms_avail_msg[]
    end
    m.ms_has[] || return
    Sm = mstable(c, rid, :summary)
    nrow(Sm) == 0 && return
    sc = unique(Sm.scenario); gr = unique(string.(Sm.group))
    quiet(m) do
        m.ms_scen_opts[] = sc
        keep = filter(in(sc), m.ms_scens[])
        m.ms_scens[] = isempty(keep) ? sc[1:min(end, 8)] : keep
        m.ms_group_opts[] = gr
        m.ms_group[] in gr || (m.ms_group[] = gr[1])
        m.ms_inc_scen[] in sc || (m.ms_inc_scen[] = length(sc) > 1 ? sc[2] : sc[1])
    end
    build_ms!(m)
end

function build_ms!(m)
    c = current_country(); rid = m.ms_run[]
    (HAS_MS && ms_has(c, rid)) || return
    try
        Sm = mstable(c, rid, :summary)
        inf = safe(() -> S.microsim_results(c, rid, :info), D())
        met = m.ms_metric[]; grp = m.ms_group[]; scs = m.ms_scens[]
        lab = Dict(id => (l, u) for (id, l, u) in MS_METRICS_APP)
        haskey(lab, met) || (met = "p0")
        unit = met == "mean_welfare" ? string(get(inf, "welfare_unit", "")) : lab[met][2]
        m.ms_unit[] = isempty(unit) ? "" : "unit: " * unit
        sub = Sm[(string.(Sm.group) .== grp) .& (Sm.metric .== met), :]
        yrs = sort(unique(Sm.year))
        ser = series_by(sub)
        m.ms_traces[] = [line_trace(s, yrs, [get(ser[s], y, NaN) for y in yrs], i; dash = s == "base" ? "dot" : "solid")
                         for (i, s) in enumerate(scs) if haskey(ser, s)]
        m.ms_layout[] = plot_layout("$(lab[met][1]) - $grp"; ytitle = unit)
        g = Sm[string.(Sm.group) .== grp, :]
        rows = VS[]
        for (id, l, u) in MS_METRICS_APP, s in scs
            si = g[(g.metric .== id) .& (g.scenario .== s), :]
            nrow(si) == 0 && continue
            push!(rows, vcat(["$l - $s"], [(r = si[si.year .== y, :value]; isempty(r) ? "" : fmt(r[1])) for y in yrs]))
        end
        m.ms_cols[] = vcat(["Indicator - scenario ($grp)"], string.(yrs)); m.ms_rows[] = rows
        by = Int(get(inf, "base_year", first(yrs))); fy = Int(get(inf, "final_year", last(yrs)))
        dec = mstable(c, rid, :deciles)
        tr = D[]
        for (i, s) in enumerate(scs)
            a = sort(dec[(dec.scenario .== s) .& (dec.year .== by), :], :decile)
            b = sort(dec[(dec.scenario .== s) .& (dec.year .== fy), :], :decile)
            (nrow(a) == 10 && nrow(b) == 10) || continue
            push!(tr, bar_trace(s, collect(1:10), 100 .* (Float64.(b.mean_welfare) ./ Float64.(a.mean_welfare) .- 1), i))
        end
        m.ms_dec_traces[] = tr
        m.ms_dec_layout[] = merge(plot_layout("Mean welfare growth $by-$fy by decile"; ytitle = "%"),
            D("barmode" => "group", "legend" => D("orientation" => "h", "y" => -0.3),
              "xaxis" => D("title" => D("text" => "decile of base-year welfare (1 = poorest)"), "dtick" => 1)))
        gic = mstable(c, rid, :gic)
        col = m.ms_gic_mode[] == "vs_base" ? :vs_base : :growth
        tr = D[]
        for (i, s) in enumerate(scs)
            (col == :vs_base && s == "base") && continue
            gs = sort(gic[gic.scenario .== s, :], :percentile)
            nrow(gs) == 0 && continue
            push!(tr, line_trace(s, collect(gs.percentile), [x isa Number ? Float64(x) : NaN for x in gs[!, col]], i; width = 2))
        end
        m.ms_gic_traces[] = tr
        m.ms_gic_layout[] = merge(plot_layout(col == :growth ? "Welfare growth $by-$fy by percentile" :
                                                 "Final year $fy: % difference from base by percentile"; ytitle = "%"),
            D("legend" => D("orientation" => "h", "y" => -0.3), "xaxis" => D("title" => D("text" => "percentile of welfare"))))
        lb = mstable(c, rid, :labour)
        if nrow(lb) > 0
            cols = ["Labour type - occupation", "$by"]; append!(cols, ["$fy $s" for s in scs]); append!(cols, ["change $s" for s in scs])
            rows = VS[]
            for L in unique(string.(lb.labtype)), o in unique(string.(lb.occupation))
                v(s, y) = (r = lb[(lb.scenario .== s) .& (lb.year .== y) .& (string.(lb.labtype) .== L) .& (string.(lb.occupation) .== o), :persons];
                           isempty(r) ? NaN : r[1] / 1000)
                b0 = v("base", by)
                push!(rows, vcat(["$L - $o", fmt(b0)], [fmt(v(s, fy)) for s in scs], [fmt(v(s, fy) - b0) for s in scs]))
            end
            m.ms_lab_cols[] = cols; m.ms_lab_rows[] = rows
        else
            m.ms_lab_cols[] = String[]; m.ms_lab_rows[] = VS[]
        end
        inc = mstable(c, rid, :income)
        if nrow(inc) > 0
            ii = sort(inc[inc.scenario .== m.ms_inc_scen[], :], :decile)
            m.ms_inc_cols[] = ["Decile", "Wages", "Farm income", "Non-farm self-employment", "Other income", "Price index (ref. year = 1)"]
            m.ms_inc_rows[] = [[string(r.decile), fmt(r.wage), fmt(r.farm), fmt(r.selfemp), fmt(r.other), fmt(r.price_index; digits = 3)] for r in eachrow(ii)]
        end
        sh = mstable(c, rid, :shocks)
        if nrow(sh) > 0
            sf = sh[sh.year .== fy, :]
            ks = unique(collect(zip(string.(sf.shock), string.(sf.item))))
            m.ms_shk_cols[] = vcat(["Shock", "Item"], ["$s $fy" for s in scs])
            m.ms_shk_rows[] = [vcat([k, it], [(r = sf[(sf.scenario .== s) .& (string.(sf.shock) .== k) .& (string.(sf.item) .== it), :ratio];
                                                isempty(r) ? "" : fmt(r[1]; digits = 3)) for s in scs]) for (k, it) in ks]
        end
    catch e
        @error "microsimulation report failed" exception = (e, catch_backtrace())
        flash!(m, "Microsimulation report error: " * sprint(showerror, e), "error")
    end
end

ms_opts(m) = (iterations = max(1, round(Int, m.ms_iter[])), occupational_choice = m.ms_occ[], wage_recalibration = m.ms_wage[],
    price_effects = m.ms_price[], macro_consistency = m.ms_cons[], years = m.ms_years[] == "all" ? "all" : nothing)

function save_ms_opts!(m; silent = false)
    c = current_country()
    st = safe(() -> S.settings(c), D())
    old = get(st, "microsim", D())
    st["microsim_after_run"] = m.ms_auto[]
    st["microsim"] = D("iterations" => max(1, round(Int, m.ms_iter[])), "seed" => get(old, "seed", 20240101),
        "occupational_choice" => m.ms_occ[], "wage_recalibration" => m.ms_wage[], "price_effects" => m.ms_price[],
        "macro_consistency" => m.ms_cons[], "years" => m.ms_years[])
    safe(() -> S.save_settings(c, st), nothing)
    silent || flash!(m, "Microsimulation options saved (settings.json); they are also used after every simulation run.", "info")
end

function on_microsim!(m)
    c = current_country(); rid = m.ms_run[]
    if !(HAS_MS && ms_can(c, rid))
        flash!(m, "Choose a simulation run made with this version (it must contain microlink.csv).", "warn")
        return
    end
    save_ms_opts!(m; silent = true)
    msg = start_job("microsim", c; run_id = rid, msopts = ms_opts(m))
    isempty(msg) ? flash!(m, "Microsimulation of run $rid started", "info") : flash!(m, msg, "warn")
end

include(joinpath(@__DIR__, "dasp_page.jl"))

# ====================================================================== routes
const LAYOUT = DEFAULT_LAYOUT(; title = "SDGSIM Studio", head_content = [CSS], footer = "")

const PAGES = [("/", "home", view_home), ("/home", "home", view_home), ("/data", "data", view_data), ("/years", "years", view_years),
    ("/scenarios", "scenarios", view_scenarios), ("/designer", "designer", view_designer), ("/run", "run", view_run),
    ("/results", "results", view_results), ("/calibration", "calibration", view_calibration), ("/help", "help", view_help),
    ("/microsim", "microsim", view_microsim), ("/dasp", "dasp", view_dasp)]

function setup_routes()
    for (url, pg, view) in PAGES
        html = view()          # static template, rendered once
        Stipple.Pages.Page(url; view = html, model = SDGModel, layout = LAYOUT, post = m -> (init_page!(m, pg; url = true); nothing))
    end
    route("/files/:country/:run/:file") do
        c = HTTP.unescapeuri(string(params(:country))); r = HTTP.unescapeuri(string(params(:run))); f = HTTP.unescapeuri(string(params(:file)))
        ok = c in S.countries() && occursin(r"^[A-Za-z0-9_\-]+$", r) && occursin(r"^[A-Za-z0-9_\-\.]+$", f) && !occursin("..", f)
        p = joinpath(cdir(c), "results", r, f)
        (ok && isfile(p)) || return HTTP.Response(404, "not found")
        ct = endswith(f, ".csv") ? "text/csv" : endswith(f, ".json") ? "application/json" :
             endswith(f, ".xlsx") ? "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" : "application/octet-stream"
        HTTP.Response(200, ["Content-Type" => ct, "Content-Disposition" => "attachment; filename=\"$(c)-$(r)-$(f)\""], read(p))
    end
    route("/msfiles/:country/:run/:file") do
        c = HTTP.unescapeuri(string(params(:country))); r = HTTP.unescapeuri(string(params(:run))); f = HTTP.unescapeuri(string(params(:file)))
        ok = c in S.countries() && occursin(r"^[A-Za-z0-9_\-]+$", r) && occursin(r"^[A-Za-z0-9_\-\.]+$", f) && !occursin("..", f)
        p = joinpath(cdir(c), "results", r, "microsim", f)
        (ok && isfile(p)) || return HTTP.Response(404, "not found")
        ct = endswith(f, ".csv") ? "text/csv" : endswith(f, ".xlsx") ? "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" : "application/octet-stream"
        HTTP.Response(200, ["Content-Type" => ct, "Content-Disposition" => "attachment; filename=\"$(f)\""], read(p))
    end
    route("/health") do
        "OK " * (IS_MOCK ? "mock" : "SDGSIM")
    end
end

end # module
