# Distributive analysis (DASP): page, charts and tables. The analyses are computed by src/dasp_report.jl after the
# microsimulation; this page shows every analysis of dasp_index.csv (tables, curves, surfaces) and runs it with other options.

const DA_ALL = "(compare all)"
const DACACHE = Dict{Symbol,Any}()

"tables of the analysis of a run (cached until the files change) or nothing"
function da_data(c, rid)
    (isempty(rid) || !S.has_dasp(c, rid)) && return nothing
    f = joinpath(cdir(c), "results", rid, "microsim", "dasp_info.json")
    k = (f, mtime(f))
    if get(DACACHE, :key, nothing) != k
        DACACHE[:data] = Dict(t => S.dasp_results(c, rid, t) for t in (:index, :tables, :curves, :notes, :info))
        DACACHE[:key] = k
    end
    DACACHE[:data]
end
da_row(d, i) = d[:index][findfirst(==(i), d[:index].id), :]
function da_sel(d, i, v = nothing)
    q = da_row(d, i).kind == "curve" ? d[:curves] : d[:tables]
    q[(q.id .== i) .& (v === nothing ? trues(nrow(q)) : q.variant .== v), :]
end
function da_dists(d, i, v)
    ds = unique(da_sel(d, i, v).dist)
    da_row(d, i).kind == "table" && length(ds) > 1 ? vcat(DA_ALL, ds) : ds
end

da_num(x) = !isfinite(x) ? "" : x == 0 ? "0" : abs(x) >= 1000 ? fmt(x; digits = 0) : abs(x) >= 10 ? fmt(x; digits = 2) : @sprintf("%.5g", x)
da_js(v) = [isfinite(x) ? x : nothing for x in v]
da_color(i) = PALETTE[mod1(i, length(PALETTE))]
da_rgba(h, a) = string("rgba(", join((parse(Int, h[k:k+1]; base = 16) for k in (2, 4, 6)), ","), ",", a, ")")

"columns and rows (strings) of a wide table in the order of appearance; `names1` heading of the first column"
function da_wide(r, c, v, name1)
    rr = unique(r); cc = unique(c); P = Dict(zip(zip(r, c), v))
    vcat(string(name1), string.(cc)), [vcat(x isa Number ? da_num(x) : string(x), [da_num(get(P, (x, y), NaN)) for y in cc]) for x in rr]
end

"(traces, layout, columns, rows) of one analysis"
function da_view(d, i, v, dist, col)
    x = da_row(d, i); q = da_sel(d, i, v)
    dist == DA_ALL || (q = q[q.dist .== dist, :])
    tr = D[]
    lay = plot_layout(string(x.title, " - ", v, dist in (DA_ALL, "All scenarios", v) ? "" : ", " * dist); ytitle = x.kind == "table" ? col : x.ylab, height = 440)
    if x.kind == "curve"
        ss = unique(q.series)
        for (j, s) in enumerate(ss)
            g = q[q.series .== s, :]
            if length(ss) <= 2 && any(isfinite, g.lb)
                push!(tr, D("x" => vcat(g.x, reverse(g.x)), "y" => da_js(vcat(g.ub, reverse(g.lb))), "type" => "scatter", "mode" => "lines", "fill" => "toself",
                    "fillcolor" => da_rgba(da_color(j), 0.18), "line" => D("width" => 0), "name" => "95% confidence interval", "hoverinfo" => "skip"))
            end
            push!(tr, D("x" => g.x, "y" => da_js(g.y), "type" => "scatter", "mode" => "lines", "name" => s, "line" => D("color" => da_color(j), "width" => 2.2)))
        end
        string(x.ref45) == "1" && push!(tr, D("x" => [0, 1], "y" => [0, 1], "type" => "scatter", "mode" => "lines", "name" => "45 degrees",
            "line" => D("color" => "#999999", "dash" => "dot", "width" => 1)))
        lay["xaxis"] = D("title" => D("text" => x.xlab), "automargin" => true)
        cols, rows = da_wide(q.x, q.series, q.y, x.xlab)
        if length(ss) == 1 && any(isfinite, q.lb)
            append!(cols, ["LB", "UB"])
            for (k, r) in enumerate(rows)
                append!(r, [da_num(q.lb[k]), da_num(q.ub[k])])
            end
        end
        return tr, lay, cols, rows
    elseif x.kind == "surface"
        rr = unique(q.row); cc = unique(q.col); P = Dict(zip(zip(q.row, q.col), q.value))
        m = maximum(abs, filter(isfinite, q.value); init = 1e-12)
        push!(tr, D("type" => "heatmap", "x" => parse.(Float64, cc), "y" => parse.(Float64, rr), "z" => [da_js([get(P, (r, c), NaN) for c in cc]) for r in rr],
            "zmin" => -m, "zmax" => m, "colorscale" => [[0, "#1F4E78"], [0.5, "#f7f7f7"], [1, "#C05000"]]))
        lay["xaxis"] = D("title" => D("text" => x.xlab), "automargin" => true)
        return tr, lay, da_wide(q.row, q.col, q.value, string(x.ylab, " (rows), ", lowercase(x.xlab), " (columns)"))...
    end
    rr = unique(q.row); ds = unique(q.dist)
    for (j, s) in enumerate(ds)
        g = q[q.dist .== s, :]
        pk(k) = (P = Dict(zip(g.row[g.col .== k], g.value[g.col .== k])); [get(P, r, NaN) for r in rr])
        y = pk(col)
        t = D("x" => rr, "y" => da_js(y), "type" => "bar", "name" => s, "marker" => D("color" => da_color(j)))
        if col == "Estimate" && "LB" in g.col && "UB" in g.col
            t["error_y"] = D("type" => "data", "symmetric" => false, "array" => da_js(pk("UB") .- y), "arrayminus" => da_js(y .- pk("LB")), "color" => "#555555", "thickness" => 1.2)
        end
        push!(tr, t)
    end
    lay["barmode"] = "group"; lay["showlegend"] = length(ds) > 1; lay["xaxis"] = D("type" => "category", "automargin" => true)
    if dist == DA_ALL
        g = q[q.col .== col, :]
        return tr, lay, da_wide(g.row, g.dist, g.value, col)...
    end
    tr, lay, da_wide(q.row, q.col, q.value, "")...
end

function da_notes(d, i, v, dist)
    x = da_row(d, i); n = d[:notes]
    n = n[(n.id .== i) .& in.(n.variant, Ref(("", v))) .& (in.(n.dist, Ref(("", dist))) .| (dist == DA_ALL)), :]
    unique(vcat("DASP: " * x.command, isempty(x.note) ? String[] : [x.note], string.(n.text)))
end

# ------------------------------------------------------------------ page state
function init_dasp!(m)
    c = current_country()
    opts = run_options(c); ids = [string(o["value"]) for o in opts]
    quiet(m) do
        m.da_run_opts[] = [D("label" => o["label"] * (S.has_dasp(c, string(o["value"])) ? "" : "  - not analysed"), "value" => o["value"]) for o in opts]
        if !(m.da_run[] in ids)
            w = [i for i in ids if S.has_dasp(c, i)]
            m.da_run[] = !isempty(w) ? w[1] : isempty(ids) ? "" : ids[1]
        end
    end
    load_da!(m)
end

function load_da!(m)
    c = current_country(); rid = m.da_run[]
    d = safe(() -> da_data(c, rid), nothing)
    can = !isempty(rid) && S.can_dasp(c, rid)
    quiet(m) do
        m.da_has[] = d !== nothing; m.da_can[] = can; m.da_report_url[] = ""; m.da_warn[] = ""
        ys = can ? Int.(JSON3.read(read(joinpath(cdir(c), "results", rid, "microsim", "dasp_meta.json"), String)).years) : Int[]
        m.da_year_opts[] = ys
        isempty(ys) || m.da_year[] in ys || (m.da_year[] = ys[end])
        if d === nothing
            m.da_status[] = isempty(rid) ? "No simulation run yet: run the simulations first (Run page)." :
                can ? "Run $rid has no distributive analysis yet - press RUN THE ANALYSIS." :
                "Run the microsimulation of run $rid first (Microsimulation page); the analysis follows automatically."
            return
        end
        i = d[:info]
        m.da_status[] = string(i["survey"], "; ", i["households"], " households (", i["tier"], "). Reference year ", i["reference_year"], ", analysis year ", i["year"],
            "; scenarios: ", join(i["scenarios"], ", "), ". Poverty line ", fmt(Float64(i["poverty_line"]); digits = 2), " (", i["welfare_unit"], ").")
        m.da_warn[] = join(filter(!isempty, ["Standard errors: sampling of the households with their weights, without survey clusters and without the uncertainty of the model.",
            i["tier"] == "synthetic" ? "Synthetic households: results are illustrative." : "", isempty(i["failed"]) ? "" : "Failed: " * join(i["failed"], "; ")]), " ")
        haskey(i, "report") && (m.da_report_url[] = "/msfiles/$(HTTP.escapeuri(c))/$(rid)/$(basename(i["report"]))")
        o = i["options"]
        m.da_year[] = Int(i["year"]); m.da_line[] = Float64(o["line_factor"]); m.da_rel[] = Float64(o["relative_line"]); m.da_part[] = Float64(o["partition"])
        m.da_trans[] = Float64(o["transfer_pct"]); m.da_k[] = Float64(o["cutoff_k"])
    end
    d === nothing || da_cascade!(m, 1)
end

"Fills the lists of the selectors k..5 (1 module, 2 analysis, 3 measure, 4 scenario / year, 5 chart column) and draws the analysis."
function da_cascade!(m, k)
    d = safe(() -> da_data(current_country(), m.da_run[]), nothing)
    d === nothing && return
    pick(x, l, pref = nothing) = x in l ? x : pref in l ? pref : l[1]
    quiet(m) do
        try
            X = d[:index]
            if k <= 1
                l = unique(X.module); m.da_module_opts[] = l; m.da_module[] = pick(m.da_module[], l)
            end
            if k <= 2
                s = X[X.module .== m.da_module[], :]
                m.da_id_opts[] = [D("label" => t, "value" => i) for (i, t) in zip(s.id, s.title)]; m.da_id[] = pick(m.da_id[], s.id)
            end
            x = da_row(d, m.da_id[])
            if k <= 3
                l = unique(da_sel(d, x.id).variant); m.da_variant_opts[] = l; m.da_variant[] = pick(m.da_variant[], l)
            end
            if k <= 4
                l = da_dists(d, x.id, m.da_variant[]); m.da_dist_opts[] = l; m.da_dist[] = pick(m.da_dist[], l)
            end
            if k <= 5
                l = x.kind == "table" ? unique(da_sel(d, x.id, m.da_variant[]).col) : String[]
                m.da_col_opts[] = l; m.da_col[] = isempty(l) ? "" : pick(m.da_col[], l, x.chart)
            end
            tr, lay, cols, rows = da_view(d, x.id, m.da_variant[], m.da_dist[], m.da_col[])
            m.da_traces[] = tr; m.da_layout[] = lay; m.da_cols[] = cols; m.da_rows[] = rows
            m.da_notes[] = da_notes(d, x.id, m.da_variant[], m.da_dist[])
        catch e
            @error "DASP page" exception = (e, catch_backtrace())
            flash!(m, "Error: " * sprint(showerror, e), "error")
        end
    end
    nothing
end

function on_dasp!(m)
    c = current_country(); rid = m.da_run[]
    (isempty(rid) || !S.can_dasp(c, rid)) && return flash!(m, "Run the microsimulation of this run first.", "warn")
    o = D("year" => Int(m.da_year[]), "line_factor" => m.da_line[], "relative_line" => m.da_rel[], "partition" => clamp(round(Int, m.da_part[]), 2, 20),
        "transfer_pct" => m.da_trans[], "cutoff_k" => m.da_k[])
    msg = start_job("dasp", c; run_id = rid, msopts = (options = o,))
    isempty(msg) ? flash!(m, "Distributive analysis of run $rid started", "info") : flash!(m, msg, "warn")
end

# ------------------------------------------------------------------ view
function view_dasp()
    num(v, l) = """<q-input dense outlined v-model.number="$v" type="number" step="any" label="$l" style="width:165px"></q-input>"""
    sel(v, o, l, w; extra = "") = """<q-select dense outlined v-model="$v" :options="$o" label="$l" style="min-width:$(w)px" id="$(replace(v, "_" => "-"))" $extra></q-select>"""
    body = """
    <div class="card"><h3>Distributive analysis of the microsimulated households</h3>
      <div class="row-flex items-center q-mb-sm">$(sel("da_run", "da_run_opts", "Simulation run", 420; extra = "emit-value map-options"))
        <a v-if="da_report_url" :href="da_report_url" download id="da-report">Excel report</a></div>
      <div :class="da_has ? 'okbox' : 'warnbox'" id="da-status">{{ da_status }}</div>
      <div class="hint q-mb-sm">{{ da_warn }}</div>
      <div class="row-flex items-center">
        $(sel("da_year", "da_year_opts", "Analysis year", 130))
        $(num("da_line", "Poverty line x")) $(num("da_rel", "Relative line (x median)")) $(num("da_part", "Quantile groups"))
        $(num("da_trans", "Transfer (% of line)")) $(num("da_k", "Poverty cut-off k"))
        <q-btn no-caps unelevated class="act-orange" label="RUN THE ANALYSIS" icon="insights" @click="btn_da_run = true" :disable="run_running || !da_can" id="btn-da-run"></q-btn>
      </div>
      <div class="q-mt-sm" v-if="run_running"><div class="pbar"><div class="pfill" :style="'width:' + Math.round(run_frac*100) + '%'"></div><span>{{ Math.round(run_frac*100) }}%</span></div>
        <div class="hint">{{ run_msg }}</div></div>
    </div>
    <div class="card" v-if="da_has">
      <div class="row-flex items-center q-mb-sm">
        $(sel("da_module", "da_module_opts", "Module", 240)) $(sel("da_id", "da_id_opts", "Analysis", 480; extra = "emit-value map-options"))</div>
      <div class="row-flex items-center q-mb-sm">
        $(sel("da_variant", "da_variant_opts", "Measure", 330)) $(sel("da_dist", "da_dist_opts", "Scenario / year", 330))
        $(sel("da_col", "da_col_opts", "Chart shows", 170; extra = "v-if=\"da_col_opts.length\""))</div>
      $(plotly("da_traces", "da_layout"))
      <p v-for="(n,i) in da_notes" :key="i" class="hint" style="margin:4px 0">{{ n }}</p>
      $(tbl("da_cols", "da_rows"; id = "da-table"))
    </div>"""
    shell("dasp", "Distribution (DASP)", "Inequality, poverty, dominance, polarization, pro-poor growth, targeting, progressivity and multidimensional measures with standard errors", body)
end
