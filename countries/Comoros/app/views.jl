# Views of SDGSIM Studio (web). Plain Quasar / Vue templates; reactive fields of SDGModel are referenced by name.

const CSS = """
<style>
  body { margin:0; font-family: 'Segoe UI', Calibri, Arial, sans-serif; background:#f4f6f9; color:#222; }
  ._genie footer, footer._genie { display:none; }
  #Main_SDGApp_SDGModel.container, .container { padding:0 !important; margin:0 !important; max-width:none !important; width:100% !important; }
  .app-shell { display:flex; min-height:100vh; }
  .js-plotly-plot, .plot-container, .svg-container { max-width:100% !important; }
  .card { overflow:hidden; }
  .pbar { position:relative; height:22px; background:#e7e9ee; border-radius:3px; overflow:hidden; }
  .pbar .pfill { height:100%; background:#C05000; transition:width .4s; }
  .pbar span { position:absolute; left:0; right:0; top:2px; text-align:center; font-size:12px; font-weight:700; color:#222; }
  .sidenav { width:232px; min-width:232px; background:#1F4E78; color:#fff; padding:0 0 20px 0; position:sticky; top:0; height:100vh; overflow-y:auto; }
  .sidenav .brand { background:#163a5a; padding:14px 14px 10px 14px; font-weight:600; font-size:17px; letter-spacing:.3px; }
  .sidenav .brand small { display:block; font-weight:400; font-size:11px; color:#bcd3e8; margin-top:2px; }
  .sidenav .ctry { padding:10px 12px 6px 12px; background:#1a4468; }
  .sidenav .grp { font-size:11px; text-transform:uppercase; color:#9fc3e0; padding:14px 14px 4px 14px; letter-spacing:.8px; }
  .sidenav a.nav { display:block; color:#fff; text-decoration:none; padding:6px 14px 6px 22px; font-size:13.5px; border-left:4px solid transparent; }
  .sidenav a.nav:hover { background:#2a5f8e; }
  .sidenav a.nav.active { background:#009696; border-left-color:#C05000; font-weight:600; }
  .sidenav a.sub { padding-left:36px; font-size:12.5px; color:#dbe8f3; }
  .main { flex:1; min-width:0; }
  .banner { background:#1F4E78; color:#fff; padding:12px 22px; font-size:20px; font-weight:600; }
  .subbanner { background:#009696; color:#fff; padding:5px 22px; font-size:12.5px; font-style:italic; }
  .content { padding:16px 22px 40px 22px; }
  .card { background:#fff; border:1px solid #d9dee5; border-radius:4px; padding:14px 16px; margin-bottom:16px; }
  .card h3 { margin:0 0 10px 0; font-size:15px; color:#1F4E78; font-weight:600; text-transform:uppercase; letter-spacing:.4px; }
  .row-flex { display:flex; gap:16px; flex-wrap:wrap; align-items:flex-start; }
  .col-flex { flex:1; min-width:320px; }
  .status-table { border-collapse:collapse; width:100%; max-width:980px; font-size:13px; }
  .status-table td { border:1px solid #c9d3de; padding:4px 8px; }
  .status-table td.lbl { background:#DDEBF7; font-weight:600; width:220px; color:#1F4E78; }
  .st-ok { background:#E2EFDA; } .st-warn { background:#FCE4D6; } .st-bad { background:#F8CBAD; } .st-info { background:#fff; }
  .wf-grid { display:grid; grid-template-columns:repeat(auto-fill, minmax(210px, 1fr)); gap:14px; margin-top:8px; }
  .wf-col .wf-head { background:#DDEBF7; color:#1F4E78; text-align:center; font-weight:700; font-size:12.5px; padding:6px; border:1px solid #1F4E78; margin-bottom:8px; letter-spacing:.5px; }
  .wf-btn { display:block; width:100%; margin-bottom:7px; text-align:left; border-radius:4px; color:#fff !important; text-decoration:none; padding:8px 12px; font-size:13px; font-weight:600; cursor:pointer; border:0; }
  .bg-navy { background:#1F4E78 !important; } .bg-teal2 { background:#009696 !important; } .bg-orange2 { background:#C05000 !important; }
  .bg-grey2 { background:#595959 !important; } .bg-green2 { background:#548235 !important; } .bg-red2 { background:#C00000 !important; }
  .sdg-table { font-size:12px; }
  .sdg-table thead th { background:#1F4E78 !important; color:#fff !important; font-size:12px !important; opacity:1 !important; font-weight:600; position:sticky; top:0; z-index:1; white-space:nowrap; }
  .sdg-table tbody td { white-space:nowrap; text-align:right; padding:2px 8px !important; height:22px !important; }
  .sdg-table tbody td:first-child { text-align:left; font-weight:600; color:#1F4E78; background:#f3f7fb; position:sticky; left:0; }
  .sdg-table tbody tr.tot td { background:#DDEBF7; font-weight:700; }
  .mat-edit tbody td.mat-cell { padding:0 !important; }
  .mat-edit input { width:64px; border:0; padding:2px 4px; text-align:right; font-size:12px; background:#FFF9E6; }
  .mat-edit input.mat-on { background:#FFE699; font-weight:600; }
  .mat-edit input:focus { outline:2px solid #ED7D31; background:#fff; }
  .sdg-table tbody tr.sel td { background:#FFF2CC !important; }
  .sdg-table tbody tr.clickable { cursor:pointer; }
  .sdg-table tbody tr.clickable:hover td { background:#eef5fb; }
  .left td { text-align:left !important; }
  .tbl-wrap { max-height:560px; overflow:auto; border:1px solid #d9dee5; }
  .tbl-wrap.tall { max-height:72vh; }
  .yellow-in .q-field__control { background:#FFFFCC; }
  .q-btn.act-orange { background:#C05000; color:#fff; } .q-btn.act-teal { background:#009696; color:#fff; }
  .q-btn.act-navy { background:#1F4E78; color:#fff; } .q-btn.act-grey { background:#595959; color:#fff; } .q-btn.act-red { background:#C00000; color:#fff; }
  .kpi { background:#fff; border:1px solid #d9dee5; border-top:5px solid #1F4E78; border-radius:4px; padding:10px 12px; min-width:190px; flex:1; }
  .kpi .k-lbl { font-size:12px; color:#595959; text-transform:uppercase; letter-spacing:.4px; }
  .kpi .k-val { font-size:24px; font-weight:700; color:#1F4E78; }
  .kpi .k-base { font-size:12px; color:#595959; }
  .kpi .k-d.pos { color:#548235; font-weight:700; } .kpi .k-d.neg { color:#C00000; font-weight:700; }
  .log { background:#0f2236; color:#d6f5f5; font-family: Consolas, monospace; font-size:12px; padding:10px; height:330px; overflow-y:auto; white-space:pre-wrap; border-radius:4px; }
  .hint { color:#595959; font-size:12px; }
  .warnbox { background:#FCE4D6; border:1px solid #C05000; color:#7a3300; padding:8px 12px; border-radius:4px; margin-bottom:12px; font-size:13px; }
  .okbox { background:#E2EFDA; border:1px solid #548235; color:#2f4d1d; padding:8px 12px; border-radius:4px; margin-bottom:12px; font-size:13px; }
  .flash { position:fixed; right:18px; bottom:18px; z-index:9999; max-width:520px; }
  .pre { white-space:pre-wrap; font-family:Consolas, monospace; font-size:12px; background:#fafafa; border:1px solid #e3e3e3; padding:10px; max-height:420px; overflow:auto; }
  .help h4 { color:#1F4E78; margin:14px 0 4px 0; } .help p, .help li { font-size:13.5px; line-height:1.5; }
  .chip-mock { background:#C05000; color:#fff; font-size:10.5px; padding:1px 6px; border-radius:3px; margin-left:6px; }
</style>
"""

const NAV = [
    ("APPLICATION", [("home", "/", "Home"), ("help", "/help", "Help")]),
    ("DATA", [("data", "/data", "Datasets / data"), ("years", "/years", "Simulation years")]),
    ("SCENARIOS", [("scenarios", "/scenarios", "Scenario manager"), ("designer", "/designer", "Shock designer")]),
    ("RUN", [("run", "/run", "Run &amp; monitor"), ("calibration", "/calibration", "Calibration report")]),
    ("RESULTS", [("results", "/results", "Results"), ("microsim", "/microsim", "Microsimulation"), ("dasp", "/dasp", "Distribution (DASP)")]),
]
const RESULT_TABS = [("macro", "Macro report"), ("meso", "Meso report"), ("poverty", "Poverty &amp; SDG"),
                     ("dashboard", "Dashboard"), ("compare", "Compare scenarios"), ("downloads", "Downloads")]
const DATA_TABS = [("info", "Country info"), ("sam", "SAM viewer"), ("browser", "Data browser"), ("assumptions", "Assumptions")]

function sidenav(active::String)
    io = IOBuffer()
    print(io, """<div class="sidenav">
      <div class="brand">SDGSIM Studio<span v-if="single"> &ndash; {{ country_name }}</span><small>Julia / Genie edition<span v-if="mock" class="chip-mock">MOCK MODEL</span></small></div>
      <div class="ctry" v-if="single" id="country-fixed" style="font-weight:600">{{ country_name }}</div>
      <div class="ctry" v-if="!single"><q-select dark dense filled v-model="country" :options="countries" label="Country" options-dense
           behavior="menu" popup-content-style="max-height:420px" id="country-select"></q-select></div>""")
    for (g, items) in NAV
        print(io, """<div class="grp">$g</div>""")
        for (id, href, label) in items
            print(io, """<a class="nav$(id == active ? " active" : "")" href="$href" id="nav-$id">$label</a>""")
            if id == "results"
                for (t, l) in RESULT_TABS
                    print(io, """<a class="nav sub" href="/results?tab=$t">$l</a>""")
                end
            elseif id == "data"
                for (t, l) in DATA_TABS
                    print(io, """<a class="nav sub" href="/data?tab=$t">$l</a>""")
                end
            end
        end
    end
    print(io, "</div>")
    String(take!(io))
end

const FLASH = """
<div class="flash" v-if="flash_msg">
  <q-banner rounded dense :class="flash_type=='error' ? 'bg-red2 text-white' : flash_type=='warn' ? 'bg-orange2 text-white' : 'bg-teal2 text-white'">
    {{ flash_msg }}
    <template v-slot:action><q-btn flat dense color="white" label="OK" @click="flash_msg = ''"></q-btn></template>
  </q-banner>
</div>"""

function shell(active, title, subtitle, body)
    """
    <div class="app-shell" id="page-$active">
      $(sidenav(active))
      <div class="main">
        <div class="banner">$title <span style="font-weight:400;font-size:15px;"> &ndash; {{ country_name }}</span></div>
        <div class="subbanner">$subtitle</div>
        <div class="content">
          $body
        </div>
      </div>
      $FLASH
    </div>
    """
end

"""Markup table bound to a header field and a rows field (Vector{Vector{String}})."""
function tbl(cols, rows; cls = "", wrap = "tbl-wrap", rowclass = "", rowclick = "", id = "")
    rc = isempty(rowclass) ? "" : " :class=\"$rowclass\""
    ck = isempty(rowclick) ? "" : " @click=\"$rowclick\""
    """
    <div class="$wrap" $(isempty(id) ? "" : "id=\"$id\"")>
    <div class="q-markup-table q-table__container q-table__card q-table--cell-separator q-table--flat q-table--dense q-table--bordered"><table class="q-table sdg-table $cls">
      <thead><tr><th v-for="(h,j) in $cols" :key="'h'+j">{{ h }}</th></tr></thead>
      <tbody><tr v-for="(r,i) in $rows" :key="'r'+i"$rc$ck><td v-for="(v,j) in r" :key="'c'+j">{{ v }}</td></tr></tbody>
    </table></div></div>"""
end

btn(label, field; cls = "act-teal", icon = "", extra = "") =
    """<q-btn no-caps unelevated class="$cls q-mr-sm q-mb-sm" label="$label" $(isempty(icon) ? "" : "icon=\"$icon\"") @click="$field = true" $extra></q-btn>"""

plotly(data, layout) = """<plotly :data="$data" :layout="$layout" :config="{displaylogo:false, responsive:true}" style="width:100%;"></plotly>"""

# ------------------------------------------------------------------ Home
function view_home()
    wf(head, items) = """<div class="wf-col"><div class="wf-head">$head</div>""" * join(items) * "</div>"
    link(label, href, bg) = """<a class="wf-btn $bg" href="$href">$label</a>"""
    act(label, field, bg) = """<button class="wf-btn $bg" @click="$field = true">$label</button>"""
    body = """
    <div class="card"><h3>Status</h3>
      <table class="status-table" id="status-table">
        <tr v-for="(r,i) in status_rows" :key="i"><td class="lbl">{{ r[0] }}</td><td :class="'st-' + r[2]">{{ r[1] }}</td></tr>
      </table>
      <div class="q-mt-sm" v-if="run_running">
        <div class="pbar q-mt-xs"><div class="pfill" :style="'width:' + Math.round(run_frac*100) + '%'"></div><span>{{ Math.round(run_frac*100) }}%</span></div>
        <div class="hint">{{ run_msg }}</div>
      </div>
    </div>
    <div class="card"><h3>Workflow</h3>
      <div class="wf-grid">
        $(wf("1 &nbsp;DATA", [link("Country info", "/data?tab=info", "bg-navy"), link("SAM viewer &amp; balance check", "/data?tab=sam", "bg-navy"),
              link("Data browser", "/data?tab=browser", "bg-navy"), link("Assumptions (build log)", "/data?tab=assumptions", "bg-green2"),
              link("Simulation years", "/years", "bg-orange2")]))
        $(wf("2 &nbsp;SCENARIOS", [link("Scenario manager", "/scenarios", "bg-navy"), link("SHOCK DESIGNER", "/designer", "bg-orange2"),
              link("Shock matrix", "/designer#matrix", "bg-navy"), link("Help: shock modes", "/help#modes", "bg-grey2")]))
        $(wf("3 &nbsp;RUN", [act("CALIBRATE MODEL", "btn_calib", "bg-orange2"), act("Run simulations", "btn_run", "bg-teal2"),
              link("Run monitor", "/run", "bg-navy"), act("Stop", "btn_stop", "bg-red2"), link("Calibration report", "/calibration", "bg-orange2")]))
        $(wf("4 &nbsp;RESULTS", [link("MACRO REPORT", "/results?tab=macro", "bg-orange2"), link("MESO REPORT", "/results?tab=meso", "bg-orange2"),
              link("Poverty &amp; SDG report", "/results?tab=poverty", "bg-navy"), link("Dashboard", "/results?tab=dashboard", "bg-navy"),
              link("Compare scenarios", "/results?tab=compare", "bg-navy"), link("Downloads / Excel export", "/results?tab=downloads", "bg-grey2"),
              link("MICROSIMULATION", "/microsim", "bg-teal2")]))
        $(wf("HELP", [link("Help &amp; shock modes", "/help", "bg-grey2"), link("Workflow guide", "/help#workflow", "bg-grey2")]))
      </div>
    </div>"""
    shell("home", "SDGSIM Studio &nbsp;-&nbsp; SDGSIM Integrated Simulation Interface",
          "Julia / Genie rebuild of SDGSIM Studio: data, scenarios, model runs and reports for 39 African countries", body)
end

# ------------------------------------------------------------------ Data
function view_data()
    body = """
    <q-tabs v-model="data_tab" dense align="left" active-color="white" active-bg-color="teal-8" class="bg-white text-primary q-mb-md" indicator-color="orange-9" no-caps>
      <q-tab name="info" label="Country info"></q-tab><q-tab name="sam" label="SAM viewer"></q-tab>
      <q-tab name="browser" label="Data browser"></q-tab><q-tab name="assumptions" label="Assumptions"></q-tab>
    </q-tabs>
    <div v-if="data_tab=='info'" id="tab-info">
      <div class="card"><h3>Country and dataset</h3>
        <table class="status-table"><tr v-for="(r,i) in info_rows" :key="i"><td class="lbl">{{ r[0] }}</td><td>{{ r[1] }}</td></tr></table>
      </div>
      <div class="card"><h3>Input workbooks</h3>$(tbl("files_cols", "files_rows"; cls = "left", wrap = ""))</div>
    </div>
    <div v-if="data_tab=='sam'" id="tab-sam">
      <div class="card"><h3>Social accounting matrix</h3>
        <div class="row-flex items-center">
          <q-select dense outlined multiple use-chips v-model="sam_groups" :options="sam_group_opts" label="Row account groups" style="min-width:330px"></q-select>
          <q-select dense outlined multiple use-chips v-model="sam_cgroups" :options="sam_group_opts" label="Column account groups" style="min-width:330px"></q-select>
          <q-toggle v-model="sam_hide_zero" label="Hide empty rows/columns"></q-toggle>
        </div>
        <div :class="sam_balanced ? 'okbox q-mt-sm' : 'warnbox q-mt-sm'" id="sam-balance">{{ sam_balance_msg }}</div>
        <div class="hint q-mb-xs">{{ sam_unit_msg }}</div>
        $(tbl("sam_cols", "sam_rows"; wrap = "tbl-wrap tall", rowclass = "i == sam_rows.length-1 ? 'tot' : ''", id = "sam-table"))
      </div>
      <div class="card"><h3>Balance check (row total - column total)</h3>$(tbl("bal_cols", "bal_rows"))</div>
    </div>
    <div v-if="data_tab=='browser'" id="tab-browser">
      <div class="card"><h3>Data browser</h3>
        <div class="row-flex items-center">
          <q-select dense outlined v-model="sym_sel" :options="sym_opts" emit-value map-options label="Symbol" style="min-width:420px" options-dense></q-select>
          <q-input dense outlined v-model="sym_search" label="Filter rows (text)" debounce="300" style="width:220px"></q-input>
        </div>
        <div class="q-mt-sm"><b style="color:#1F4E78">{{ sym_title }}</b> &nbsp; {{ sym_desc }}</div>
        <div class="hint q-mb-sm">{{ sym_source }}</div>
        $(tbl("sym_cols", "sym_rows"; wrap = "tbl-wrap tall", id = "sym-table"))
      </div>
      <div class="card"><h3>All symbols of the input workbooks</h3>$(tbl("symlist_cols", "symlist_rows"; cls = "left", rowclick = "sym_sel = r[0]", rowclass = "'clickable'"))</div>
    </div>
    <div v-if="data_tab=='assumptions'" id="tab-assumptions">
      <div class="card"><h3>Assumptions of the dataset (from the build log)</h3>
        <ol><li v-for="(a,i) in assumptions" :key="i" style="font-size:13px;margin-bottom:4px">{{ a }}</li></ol>
        <div v-if="assumptions.length==0" class="hint">No ASSUMPTIONS section in the build log.</div>
      </div>
      <div class="card"><h3>Build log</h3><div class="pre">{{ buildlog }}</div></div>
    </div>"""
    shell("data", "Datasets / Data", "Country dataset: info, social accounting matrix, input workbooks and assumptions", body)
end

# ------------------------------------------------------------------ Years
function view_years()
    body = """
    <div class="warnbox" v-if="years_warning" id="years-warning">{{ years_warning }}</div>
    <div class="okbox" v-if="!years_warning && years_ok">{{ years_ok }}</div>
    <div class="card" style="max-width:860px"><h3>Simulation and report years</h3>
      <table class="status-table" style="max-width:820px">
        <tr><td class="lbl">Base year (fixed)</td><td><b>{{ base_year }}</b> <span class="hint">&nbsp;year of the SAM</span></td></tr>
        <tr><td class="lbl">Final simulation year</td><td><q-select class="yellow-in" dense outlined v-model="final_year" :options="final_year_opts" style="width:160px" id="final-year"></q-select>
            <span class="hint">years solved: base year .. final year</span></td></tr>
        <tr><td class="lbl">First report year</td><td><q-select class="yellow-in" dense outlined v-model="rep_first" :options="rep_year_opts" style="width:160px"></q-select>
            <span class="hint">summary tables and charts (also the TFP calibration period)</span></td></tr>
        <tr><td class="lbl">Last report year</td><td><q-select class="yellow-in" dense outlined v-model="rep_last" :options="rep_year_opts" style="width:160px"></q-select></td></tr>
        <tr><td class="lbl">Poverty report years</td><td><q-select class="yellow-in" dense outlined multiple use-chips v-model="pov_years" :options="rep_year_opts" style="min-width:420px"></q-select></td></tr>
        <tr><td class="lbl">Inequality report years</td><td><q-select class="yellow-in" dense outlined multiple use-chips v-model="ineq_years" :options="rep_year_opts" style="min-width:420px"></q-select></td></tr>
      </table>
      <div class="q-mt-md">
        $(btn("APPLY YEARS (save settings.json)", "btn_years_save"; cls = "act-orange", icon = "save"))
        $(btn("Dataset values", "btn_years_reset"; cls = "act-teal"))
        <q-btn no-caps unelevated class="act-teal q-mr-sm q-mb-sm" label="Calibrate model" @click="btn_calib = true"></q-btn>
        <q-btn no-caps unelevated class="act-grey q-mr-sm q-mb-sm" label="Calibration report" type="a" href="/calibration"></q-btn>
      </div>
      <div class="hint">Changes take effect at the next calibration. The values are kept in settings.json in the country folder.</div>
    </div>"""
    shell("years", "Simulation Years", "Choose the last year the model solves and the years shown in the reports. Changes take effect at the next calibration.", body)
end

# ------------------------------------------------------------------ Scenarios
function view_scenarios()
    body = """
    <div class="card"><h3>Scenarios ({{ scen_rows.length }})</h3>
      <div class="q-mb-sm">
        $(btn("All active", "btn_all_active"; cls = "act-teal"))
        $(btn("Only base", "btn_only_base"; cls = "act-grey"))
        $(btn("Activate / deactivate selected", "btn_scen_toggle"; cls = "act-navy"))
        $(btn("Copy selected", "btn_scen_copy"; cls = "act-navy", icon = "content_copy"))
        $(btn("Delete selected", "btn_scen_delete"; cls = "act-red", icon = "delete"))
        <q-btn no-caps unelevated class="act-orange q-mr-sm q-mb-sm" label="Shock designer" icon="tune" :href="'/designer?scenario=' + encodeURIComponent(scen_sel)" type="a"></q-btn>
      </div>
      <div class="q-markup-table q-table__container q-table__card q-table--cell-separator q-table--flat q-table--dense q-table--bordered"><table class="q-table sdg-table left" id="scen-table">
        <thead><tr><th>Active</th><th>Name</th><th>Description</th><th>Shocks</th><th>Shock summary</th></tr></thead>
        <tbody>
          <tr v-for="(r,i) in scen_rows" :key="r.name" class="clickable" :class="r.name == scen_sel ? 'sel' : ''" @click="scen_sel = r.name">
            <td style="text-align:center"><q-icon :name="r.active ? 'check_box' : 'check_box_outline_blank'" size="20px" :color="r.active ? 'teal' : 'grey'"></q-icon> {{ r.active ? 'Y' : 'N' }}</td>
            <td>{{ r.name }}</td><td style="white-space:normal">{{ r.description }}</td><td style="text-align:center">{{ r.nshocks }}</td>
            <td style="white-space:normal;font-weight:400;font-size:11.5px">{{ r.summary }}</td>
          </tr>
        </tbody>
      </table></div>
      <div class="hint q-mt-xs">Click a row to select it. 'base' always exists, has no shocks and cannot be deleted or renamed.</div>
    </div>
    <div class="row-flex">
      <div class="card col-flex"><h3>New scenario</h3>
        <q-input dense outlined v-model="new_name" label="Name (letters, digits, + - _)" class="q-mb-sm yellow-in"></q-input>
        <q-input dense outlined v-model="new_desc" label="Description" class="q-mb-sm yellow-in"></q-input>
        $(btn("Create scenario", "btn_scen_new"; cls = "act-orange", icon = "add"))
      </div>
      <div class="card col-flex"><h3>Selected scenario: {{ scen_sel }}</h3>
        <q-input dense outlined v-model="edit_name" label="Name" class="q-mb-sm yellow-in" :disable="scen_sel=='base'"></q-input>
        <q-input dense outlined v-model="edit_desc" label="Description" class="q-mb-sm yellow-in"></q-input>
        $(btn("Rename / save description", "btn_scen_rename"; cls = "act-navy", icon = "edit"))
      </div>
    </div>"""
    shell("scenarios", "Scenario Manager", "List of simulations: create, copy, rename, delete and (de)activate scenarios. Saved to scenarios.json.", body)
end

# ------------------------------------------------------------------ Designer
function view_designer()
    body = """
    <div class="warnbox" v-if="des_dirty">Unsaved changes in scenario '{{ des_scen }}' - press SAVE to write scenarios.json.</div>
    <div class="q-mb-sm">
      $(btn("Add shock to list", "btn_add"; cls = "act-teal", icon = "add"))
      $(btn("Update selected shock", "btn_update"; cls = "act-navy", icon = "edit"))
      $(btn("Remove selected shock", "btn_remove"; cls = "act-red", icon = "delete"))
      $(btn("SAVE scenario shocks", "btn_save"; cls = "act-orange", icon = "save"))
      $(btn("Revert", "btn_revert"; cls = "act-grey"))
      <q-btn no-caps unelevated class="act-teal q-mr-sm q-mb-sm" label="Run simulations" icon="play_arrow" type="a" href="/run"></q-btn>
    </div>
    <div class="row-flex">
      <div class="card" style="flex:0 0 470px"><h3>Shock definition</h3>
        <q-select dense outlined class="q-mb-sm yellow-in" v-model="des_scen" :options="des_scen_opts" label="1  Scenario" id="des-scen"></q-select>
        <q-select dense outlined class="q-mb-sm yellow-in" v-model="des_param" :options="catalog_opts" emit-value map-options label="2  Shock parameter" id="des-param"></q-select>
        <q-select dense outlined class="q-mb-sm yellow-in" v-model="des_items" :options="des_item_opts" multiple use-chips label="3  Items" :disable="des_item_opts.length==0"
            :hint="des_item_opts.length==0 ? 'economy-wide parameter (no items)' : des_item_opts.length + ' items in the domain'"></q-select>
        <div class="q-mb-sm"><q-btn dense flat no-caps color="primary" label="All items" @click="btn_items_all = true"></q-btn>
             <q-btn dense flat no-caps color="primary" label="None" @click="des_items = []"></q-btn></div>
        <q-select dense outlined class="q-mb-sm yellow-in" v-model="des_mode" :options="des_mode_opts" label="4  How (mode)"></q-select>
        <q-input dense outlined class="q-mb-sm yellow-in" v-model.number="des_value" type="number" label="5  Size (value)"></q-input>
        <div class="row-flex">
          <q-select dense outlined class="yellow-in" v-model="des_from" :options="des_year_opts" label="6  Start year" style="width:140px"></q-select>
          <q-select dense outlined class="yellow-in" v-model="des_to" :options="des_year_opts" label="7  End year" style="width:140px"></q-select>
        </div>
      </div>
      <div class="card col-flex"><h3>About the selected shock</h3>
        <div style="font-size:13.5px"><b>{{ des_param_label }}</b></div>
        <div style="font-size:13px" class="q-mb-sm">{{ des_param_desc }}</div>
        <div class="hint">Unit: {{ des_param_unit }} &nbsp; | &nbsp; domain: {{ des_param_domain }}</div>
        <div class="hint q-mt-sm">{{ des_mode_help }}</div>
        <div class="hint q-mt-md">Examples: +20% world import price of petroleum from 2025 (pwm, pct 20); TFP +1 point in agriculture 2025-2030 (tfp, add 1);
          government health spending +50% (govspnd_gdp, pct 50).</div>
      </div>
    </div>
    <div class="card"><h3>Shocks of scenario {{ des_scen }} ({{ des_rows.length }})</h3>
      <div class="q-markup-table q-table__container q-table__card q-table--cell-separator q-table--flat q-table--dense q-table--bordered"><table class="q-table sdg-table left" id="shock-table">
        <thead><tr><th>#</th><th>Parameter</th><th>Items</th><th>Mode</th><th>Value</th><th>From</th><th>To</th></tr></thead>
        <tbody><tr v-for="(r,i) in des_rows" :key="i" class="clickable" :class="i == des_idx ? 'sel' : ''" @click="des_idx = i">
          <td>{{ i+1 }}</td><td v-for="(v,j) in r" :key="j" style="white-space:normal">{{ v }}</td></tr></tbody>
      </table></div>
      <div class="hint q-mt-xs">Click a shock to load it into the form, change it and press 'Update selected shock'.</div>
    </div>
    <div class="card" id="matrix"><h3>Shock matrix: items x years (editable)</h3>
      <div class="hint q-mb-sm">Load the shocks of one parameter of scenario <b>{{ des_scen }}</b> as an items x years grid, type or change the sizes year by year
        (empty cell = no shock), then press SAVE MATRIX. Saving replaces the scenario's shocks of this parameter and mode and writes scenarios.json.
        Parameters marked * already have shocks in this scenario.</div>
      <div class="row-flex q-mb-sm" style="align-items:center">
        <q-select dense outlined class="yellow-in" v-model="mat_param" :options="mat_param_opts" emit-value map-options label="Parameter" style="width:420px" id="mat-param"></q-select>
        <q-select dense outlined class="yellow-in" v-model="mat_mode" :options="mat_mode_opts" label="Mode" style="width:120px" id="mat-mode"></q-select>
        <span class="hint">unit: {{ mat_unit }}</span>
      </div>
      <div class="row-flex q-mb-sm" style="align-items:center">
        <q-input dense outlined v-model="mat_fill_v" label="Fill value" style="width:110px" id="mat-fill-v"></q-input>
        <q-select dense outlined v-model="mat_fill_from" :options="mat_years" label="from" style="width:100px"></q-select>
        <q-select dense outlined v-model="mat_fill_to" :options="mat_years" label="to" style="width:100px"></q-select>
        <q-btn dense no-caps unelevated class="act-navy" label="Fill all rows" id="mat-fill"
          @click="mat_vals = mat_vals.map(r => r.map((v,j) => (mat_years[j] >= mat_fill_from && mat_years[j] <= mat_fill_to) ? String(mat_fill_v) : v))"></q-btn>
        <q-btn dense no-caps unelevated class="act-grey" label="Copy first row to all" @click="mat_vals = mat_vals.length ? mat_vals.map(r => mat_vals[0].slice()) : mat_vals"></q-btn>
        <q-btn dense no-caps unelevated class="act-grey" label="Clear" @click="mat_vals = mat_vals.map(r => r.map(v => ''))"></q-btn>
        <q-btn dense no-caps unelevated class="act-grey" label="Reload" icon="refresh" @click="btn_mat_reload = true"></q-btn>
        <q-btn dense no-caps unelevated class="act-orange" label="SAVE MATRIX" icon="save" id="mat-save"
          @click="mat_payload = JSON.stringify({n: Date.now(), vals: mat_vals})"></q-btn>
      </div>
      <div class="warnbox" v-if="mat_note">{{ mat_note }}</div>
      <div class="tbl-wrap" id="matrix-table" style="max-height:520px">
      <div class="q-markup-table q-table__container q-table__card q-table--cell-separator q-table--flat q-table--dense q-table--bordered"><table class="q-table sdg-table mat-edit">
        <thead><tr><th class="mat-item">Item</th><th v-for="(y,j) in mat_years" :key="'y'+j">{{ y }}</th></tr></thead>
        <tbody><tr v-for="(r,i) in mat_vals" :key="'m'+i"><td class="mat-item">
            {{ mat_items[i] }} <q-btn flat dense round size="xs" icon="east" title="Copy the first filled value of this row to the right"
              @click="mat_vals[i] = (function(r){ let x = ''; return r.map(v => { if (v !== '') x = v; return x; }); })(mat_vals[i])"></q-btn></td>
          <td v-for="(v,j) in r" :key="'c'+j" class="mat-cell"><input v-model="r[j]" :class="r[j] !== '' ? 'mat-on' : ''"></td></tr></tbody>
      </table></div></div>
      <div class="hint q-mt-xs">pct: % change from the base path in that year; add: + points to the base value; abs: absolute value;
        growth: growth rate in % per year, applied cumulatively from the year before the first filled year.
        Years left empty keep the base path. The row arrow copies values forward along the row.</div>
    </div>"""
    shell("designer", "Shock Designer", "Scenario design: choose scenario and shock parameter, mark the items, set how / how much / when, add to the list, then SAVE.", body)
end

# ------------------------------------------------------------------ Run
function view_run()
    body = """
    <div class="row-flex">
      <div class="card col-flex"><h3>Run the model</h3>
        <div class="q-mb-sm" style="font-size:13px">Active scenarios: <b>{{ active_list }}</b></div>
        <div class="q-mb-sm" style="font-size:13px">Years: {{ run_years }}</div>
        <q-btn no-caps unelevated class="act-orange q-mr-sm q-mb-sm" label="CALIBRATE MODEL" icon="settings" @click="btn_calib = true" :disable="run_running" id="btn-calib"></q-btn>
        <q-btn no-caps unelevated class="act-teal q-mr-sm q-mb-sm" label="RUN SIMULATIONS" icon="play_arrow" @click="btn_run = true" :disable="run_running" id="btn-run"></q-btn>
        <q-btn no-caps unelevated class="act-red q-mr-sm q-mb-sm" label="STOP" icon="stop" @click="btn_stop = true" :disable="!run_running"></q-btn>
        <q-btn no-caps unelevated class="act-navy q-mr-sm q-mb-sm" label="Scenario manager" type="a" href="/scenarios"></q-btn>
        <div class="hint">Calibration: base run that reproduces the SAM and the GDP growth targets (writes results/calib).
          Run simulations: base + all active scenarios (writes results/[run_id]). Stop takes effect at the next progress message.</div>
      </div>
      <div class="card col-flex"><h3>Run monitor</h3>
        <table class="status-table">
          <tr><td class="lbl">Job</td><td>{{ run_kind }} {{ run_country }}</td></tr>
          <tr><td class="lbl">State</td><td :class="run_state=='DONE' ? 'st-ok' : run_state=='FAILED' || run_state=='STOPPED' ? 'st-bad' : run_state=='RUNNING' ? 'st-warn' : 'st-info'" id="run-state">{{ run_state }}</td></tr>
          <tr><td class="lbl">Elapsed</td><td>{{ run_elapsed }}</td></tr>
          <tr><td class="lbl">Result</td><td>{{ run_result }} <a v-if="run_result && run_result!='calib'" :href="'/results?tab=macro&run=' + run_result">open results</a>
                <a v-if="run_result=='calib'" href="/calibration">calibration report</a></td></tr>
        </table>
        <div class="pbar q-mt-md" id="run-progress"><div class="pfill" :style="'width:' + Math.round(run_frac*100) + '%'"></div><span>{{ Math.round(run_frac*100) }}%</span></div>
        <div class="q-mt-xs" style="font-size:13px">{{ run_msg }}</div>
      </div>
    </div>
    <div class="card"><h3>Log</h3><div class="log" id="run-log">{{ run_log }}</div></div>"""
    shell("run", "Run Model", "Calibrate the model and run the active scenarios. Jobs run in the background; the monitor refreshes every second.", body)
end

# ------------------------------------------------------------------ Results
function view_results()
    sel_run = """<q-select dense outlined v-model="res_run" :options="run_opts" emit-value map-options label="Run" style="min-width:420px" id="res-run"></q-select>"""
    mode_sel = """<q-btn-toggle v-model="res_mode" no-caps unelevated toggle-color="orange-9" color="white" text-color="primary" class="q-ml-sm"
        :options="[{label:'Levels',value:'level'},{label:'% dev. from base',value:'pct'},{label:'Diff. from base',value:'diff'}]"></q-btn-toggle>"""
    body = """
    <div class="warnbox" v-if="run_opts.length==0">No simulation results for {{ country_name }} yet. Calibrate the model and run simulations first (Run page).</div>
    <q-tabs v-model="res_tab" dense align="left" active-color="white" active-bg-color="teal-8" class="bg-white text-primary q-mb-md" indicator-color="orange-9" no-caps>
      $(join(["<q-tab name=\"$t\" label=\"$(replace(l, "&amp;" => "&"))\"></q-tab>" for (t, l) in RESULT_TABS]))
    </q-tabs>
    <div class="card"><div class="row-flex items-center">$sel_run
       <q-select v-if="res_tab=='macro' || res_tab=='poverty'" dense outlined multiple use-chips v-model="res_scens" :options="scen_opts" label="Scenarios" style="min-width:300px"></q-select>
       <q-toggle v-if="res_tab=='macro' || res_tab=='meso'" v-model="res_allyears" label="All years in table"></q-toggle>
       <span class="hint">{{ run_info }}</span></div></div>

    <div v-if="res_tab=='macro'" id="tab-macro">
      <div class="card"><h3>Macro report</h3>
        <div class="row-flex items-center q-mb-sm">
          <q-select dense outlined v-model="mac_ind" :options="mac_ind_opts" emit-value map-options label="Indicator" style="min-width:340px" id="mac-ind"></q-select>
          $mode_sel
        </div>
        $(plotly("mac_traces", "mac_layout"))
        $(tbl("mac_cols", "mac_rows"; id = "mac-table"))
      </div>
      <div class="card"><h3>All macro indicators - {{ mac_scen_all }}</h3>
        <q-select dense outlined v-model="mac_scen_all" :options="scen_opts" label="Scenario" style="max-width:300px" class="q-mb-sm"></q-select>
        $(tbl("macall_cols", "macall_rows"))
      </div>
    </div>

    <div v-if="res_tab=='meso'" id="tab-meso">
      <div class="card"><h3>Meso report (sectors, factors, households)</h3>
        <div class="row-flex items-center q-mb-sm">
          <q-select dense outlined v-model="meso_group" :options="meso_group_opts" label="Group" style="min-width:160px"></q-select>
          <q-select dense outlined v-model="meso_ind" :options="meso_ind_opts" emit-value map-options label="Indicator" style="min-width:240px"></q-select>
          <q-select dense outlined v-model="meso_scen" :options="scen_opts" label="Scenario" style="min-width:160px"></q-select>
          $mode_sel
        </div>
        <q-select dense outlined multiple use-chips v-model="meso_items" :options="meso_item_opts" label="Items in the chart" class="q-mb-sm"></q-select>
        $(plotly("meso_traces", "meso_layout"))
        $(tbl("meso_cols", "meso_rows"; rowclass = "r[0]=='Total' ? 'tot' : ''", id = "meso-table"))
      </div>
    </div>

    <div v-if="res_tab=='poverty'" id="tab-poverty">
      <div class="card"><h3>SDG indicators</h3>
        <div class="row-flex items-center q-mb-sm">
          <q-select dense outlined v-model="sdg_ind" :options="sdg_ind_opts" emit-value map-options label="Indicator" style="min-width:320px"></q-select>
        </div>
        $(plotly("sdg_traces", "sdg_layout"))
        $(tbl("sdg_cols", "sdg_rows"; id = "sdg-table"))
      </div>
      <div class="card"><h3>Poverty and inequality by household (poverty / inequality report years)</h3>$(tbl("pov_cols", "pov_rows"; id = "pov-table"))</div>
      <div class="card"><h3>Education</h3>$(tbl("edu_cols", "edu_rows"))</div>
    </div>

    <div v-if="res_tab=='dashboard'" id="tab-dashboard">
      <div class="card"><div class="row-flex items-center">
        <q-select dense outlined v-model="dash_scen" :options="scen_opts" label="Scenario (compared with base)" style="min-width:260px"></q-select>
        <span class="hint">Values in the final year {{ dash_year }}; growth = average over the report years.</span></div></div>
      <div class="row-flex q-mb-md" id="kpi-cards">
        <div class="kpi" v-for="(k,i) in dash_cards" :key="i" :style="'border-top-color:' + k.color">
          <div class="k-lbl">{{ k.label }}</div><div class="k-val">{{ k.value }}</div>
          <div class="k-base">base: {{ k.base }} &nbsp; <span :class="'k-d ' + k.sign">{{ k.delta }}</span></div></div>
      </div>
      <div class="row-flex">
        <div class="card col-flex">$(plotly("dash_t1", "dash_l1"))</div><div class="card col-flex">$(plotly("dash_t2", "dash_l2"))</div>
      </div>
      <div class="row-flex">
        <div class="card col-flex">$(plotly("dash_t3", "dash_l3"))</div><div class="card col-flex">$(plotly("dash_t4", "dash_l4"))</div>
      </div>
    </div>

    <div v-if="res_tab=='compare'" id="tab-compare">
      <div class="card"><h3>Compare two scenarios</h3>
        <div class="row-flex items-center q-mb-sm">
          <q-select dense outlined v-model="cmp_a" :options="scen_opts" label="Scenario A" style="min-width:180px"></q-select>
          <q-select dense outlined v-model="cmp_b" :options="scen_opts" label="Scenario B" style="min-width:180px"></q-select>
          <q-select dense outlined v-model="cmp_year" :options="cmp_year_opts" label="Year" style="min-width:120px"></q-select>
        </div>
        $(tbl("cmp_cols", "cmp_rows"; id = "cmp-table"))
      </div>
      <div class="card">$(plotly("cmp_traces", "cmp_layout"))</div>
    </div>

    <div v-if="res_tab=='downloads'" id="tab-downloads">
      <div class="card"><h3>Result files of run {{ res_run }}</h3>
        <div class="q-markup-table q-table__container q-table__card q-table--cell-separator q-table--flat q-table--dense q-table--bordered" style="max-width:700px"><table class="q-table sdg-table left"><thead><tr><th>File</th><th>Size</th><th></th></tr></thead>
          <tbody><tr v-for="(f,i) in dl_files" :key="i"><td>{{ f.name }}</td><td>{{ f.size }}</td>
            <td><a :href="f.url" download>download</a></td></tr></tbody></table></div>
      </div>
      <div class="card"><h3>Excel export</h3>
        <div class="hint q-mb-sm">Writes a formatted workbook (macro indicators by scenario and year in the chosen mode, deviations from base, SDG, poverty, government)
          for the selected run and scenarios with XLSX.jl.</div>
        $(btn("Export report to Excel", "btn_export"; cls = "act-orange", icon = "file_download"))
        <div v-if="export_url" class="q-mt-sm okbox">Workbook ready: <a :href="export_url" download id="export-link">{{ export_url }}</a></div>
      </div>
    </div>"""
    shell("results", "Results", "Reports of a simulation run inside the app: macro, meso, poverty and SDG, dashboard, comparison and downloads.", body)
end

# ------------------------------------------------------------------ Calibration report
function view_calibration()
    body = """
    <div class="warnbox" v-if="!calib_exists">The model has not been calibrated for {{ country_name }} yet (no results/calib). Use Run &gt; Calibrate model.</div>
    <div class="warnbox" v-if="years_warning">{{ years_warning }}</div>
    <div class="card"><h3>Calibration run</h3>
      <table class="status-table"><tr v-for="(r,i) in calib_rows" :key="i"><td class="lbl">{{ r[0] }}</td><td :class="'st-' + r[2]">{{ r[1] }}</td></tr></table>
      <div class="q-mt-sm"><q-btn no-caps unelevated class="act-orange" label="Calibrate model" @click="btn_calib = true" :disable="run_running"></q-btn>
        <q-btn no-caps unelevated class="act-navy q-ml-sm" label="Run monitor" type="a" href="/run"></q-btn></div>
    </div>
    <div class="row-flex">
      <div class="card col-flex"><h3>GDP growth: target vs calibrated path</h3>$(plotly("calib_traces", "calib_layout"))
        $(tbl("calgdp_cols", "calgdp_rows"; id = "calib-gdp-table"))</div>
      <div class="card col-flex"><h3>Solve status by year</h3>$(tbl("solve_cols", "solve_rows"; id = "solve-table"))</div>
    </div>"""
    shell("calibration", "Calibration Report", "Solve status of the base run, GDP growth targets against the calibrated path.", body)
end

# ------------------------------------------------------------------ Help
function view_help()
    body = """
    <div class="card help" id="workflow"><h3>Workflow</h3>
      <ol>
        <li><b>Choose the country</b> in the selector at the top of the left navigation (all folders under <code>countries/</code>);
            in a self-contained country folder the app is fixed to that country.</li>
        <li><b>Data</b>: check the country info, the social accounting matrix (balance check), the input workbooks (data browser) and the assumptions of the dataset.</li>
        <li><b>Simulation years</b>: choose the final simulation year and the report years (saved to <code>settings.json</code>). Changing them requires a new calibration.</li>
        <li><b>Calibrate model</b> (Run page): base run that reproduces the base-year SAM and the GDP growth targets. Check the <b>Calibration report</b>.</li>
        <li><b>Scenario manager</b>: create, copy, rename, delete and (de)activate scenarios. <b>Shock designer</b>: define the shocks of each scenario and SAVE (<code>scenarios.json</code>).</li>
        <li><b>Run simulations</b>: runs base + all active scenarios in the background. Follow the run monitor; Stop interrupts the job at the next progress message.</li>
        <li><b>Results</b>: macro and meso reports (levels or deviations from base), poverty and SDG report, dashboard, scenario comparison, CSV downloads and Excel export.</li>
        <li><b>Microsimulation</b>: poverty, inequality, deciles, growth-incidence curves and labour-market effects from household survey microdata,
            linked to the CGE results of a run (runs automatically after every simulation run unless switched off).</li>
      </ol>
    </div>
    <div class="card help" id="microsim"><h3>Microsimulation</h3>
      <p>Top-down with behaviour (TDB) microsimulation, ported from the SDGSIM Excel version (TDBmicrosim toolkit). The CGE results of a run
         (population, wages and employment by labour type, value added per worker in agriculture and informal activities, non-labour income,
         commodity prices, real per-capita consumption of rural and urban households) are passed to a household survey as ratios to the survey year.</p>
      <ul>
        <li><b>Persons tier</b> (EHCVM countries, Uganda, Sierra Leone): reweighting, occupational choice (multinomial logit + job queuing so that
            employment of each labour type matches the CGE), wages, farm / self-employment / other income, household price indices, macro consistency.</li>
        <li><b>Households tier</b> (Malawi, Tanzania, Nigeria, Ethiopia): survey consumption and budget shares; income follows the CGE per-capita income
            of rural / urban households.</li>
        <li><b>Synthetic tier</b> (other countries): no survey microdata on disk; lognormal households calibrated to the poverty data of the model
            (close to the poverty module).</li>
      </ul>
      <p>Switches: occupational choice, wage re-calibration, price effects and macro consistency; switching them off one at a time shows the
         contribution of each channel. Results: <code>results/[run_id]/microsim/</code> (CSV tables and the Excel report).</p>
    </div>
    <div class="card help" id="dasp"><h3>Distribution (DASP)</h3>
      <p>Distributive analysis of the simulated households, made after every microsimulation: 47 analyses in 12 modules (inequality, poverty,
         Lorenz / FGT / quantile / density curves, decompositions, dominance, polarization, pro-poor growth, targeting, elasticities, progressivity and
         incidence, multidimensional poverty and inequality) with standard errors. Method: DASP (Araar and Duclos), translated from the R package daspr.
         Choose module, analysis, measure and scenario; other options (year, poverty line, groups ...) need a new run of the analysis.</p>
    </div>
    <div class="card help" id="modes"><h3>Shock modes</h3>
      <ul>
        <li><b>abs</b> &ndash; set the parameter to the value in the years from .. to (e.g. a tax rate of 10).</li>
        <li><b>pct</b> &ndash; % change from the base path (e.g. +50 = government health spending 50% above base).</li>
        <li><b>add</b> &ndash; add the value to the base value (e.g. +1 percentage point of TFP growth).</li>
        <li><b>growth</b> &ndash; annual growth rate (%) applied from the start year (compounded).</li>
      </ul>
      <p>The end year is optional (blank / 'last' = until the final simulation year). After the end year the parameter returns to its base path.
         Each scenario may have any number of shocks; 'base' has no shocks.</p>
      <p><b>Shock matrix</b> (Shock Designer, bottom): an editable items x years grid per parameter and mode, as in the Excel version.
         Choose the parameter and mode, type the size of the shock in each cell (empty = base path in that year), use Fill / Copy first row / the row arrow
         to fill quickly, then SAVE MATRIX. Rows with the same values are stored as one shock; values that change over the years are stored as a
         by-year profile in scenarios.json (<code>"profile": {"2025": 10, "2026": 15, ...}</code>). With mode growth each cell is that year's growth rate,
         compounded from the year before the first filled year.</p>
    </div>
    <div class="card help"><h3>Shock parameters</h3>$(tbl("cat_cols", "cat_rows"; cls = "left", wrap = ""))</div>
    <div class="card help"><h3>Files</h3>
      <p>Country folder: <code>datasets/</code> input workbooks and build log &middot; <code>scenarios.json</code> scenario definitions &middot;
         <code>settings.json</code> simulation and report years &middot; <code>results/calib</code> calibration &middot; <code>results/[run_id]</code>
         results of a run (run.json, macro.csv, meso.csv, gov.csv, sdg.csv, education.csv, poverty.csv, labour.csv, solve.csv, microlink.csv;
         microsim/ with the microsimulation tables and Excel report) &middot; <code>microsim/</code> micro database of the country.</p>
      <p>Model engine: <b>{{ engine }}</b></p>
    </div>"""
    shell("help", "Help", "Short guide to the workflow and the shock modes.", body)
end

# ------------------------------------------------------------------ Microsimulation
function view_microsim()
    body = """
    <div class="warnbox" v-if="ms_avail_msg">{{ ms_avail_msg }}</div>
    <div class="row-flex">
      <div class="card col-flex"><h3>Micro database</h3>
        <table class="status-table" id="ms-info"><tr v-for="(r,i) in ms_info_rows" :key="i"><td class="lbl">{{ r[0] }}</td><td>{{ r[1] }}</td></tr></table>
        <ul class="q-mt-sm" style="margin-bottom:0"><li v-for="(n,i) in ms_notes" :key="i" class="hint" style="margin-bottom:3px">{{ n }}</li></ul>
      </div>
      <div class="card col-flex"><h3>Run the microsimulation</h3>
        <q-select dense outlined v-model="ms_run" :options="ms_run_opts" emit-value map-options label="Simulation run" style="min-width:380px" class="q-mb-sm" id="ms-run"></q-select>
        <div :class="ms_has ? 'okbox' : 'warnbox'" id="ms-status">{{ ms_status }}</div>
        <div class="row-flex items-center">
          <q-toggle v-model="ms_occ" label="Occupational choice" :disable="ms_tier!='persons'"></q-toggle>
          <q-toggle v-model="ms_wage" label="Wage re-calibration" :disable="ms_tier!='persons'"></q-toggle>
          <q-toggle v-model="ms_price" label="Price effects"></q-toggle>
          <q-toggle v-model="ms_cons" label="Macro consistency"></q-toggle>
        </div>
        <div class="row-flex items-center q-mt-xs">
          <q-input dense outlined v-model.number="ms_iter" type="number" label="Iterations (draws)" style="width:150px" :disable="ms_tier!='persons'"></q-input>
          <q-select dense outlined v-model="ms_years" :options="[{label:'Survey year, every 5th year, last year',value:'default'},{label:'All years',value:'all'}]"
              emit-value map-options label="Years" style="min-width:280px"></q-select>
          <q-toggle v-model="ms_auto" label="Run after every simulation run"></q-toggle>
        </div>
        <div class="q-mt-sm">
          <q-btn no-caps unelevated class="act-orange q-mr-sm q-mb-sm" label="RUN MICROSIMULATION" icon="groups" @click="btn_ms_run = true" :disable="run_running || !ms_can" id="btn-ms-run"></q-btn>
          $(btn("Save options", "btn_ms_save"; cls = "act-navy", icon = "save"))
          <q-btn no-caps unelevated class="act-grey q-mr-sm q-mb-sm" label="Run monitor" type="a" href="/run"></q-btn>
          <a v-if="ms_report_url" :href="ms_report_url" download id="ms-report">Excel report</a>
        </div>
        <div class="q-mt-xs" v-if="run_running"><div class="pbar"><div class="pfill" :style="'width:' + Math.round(run_frac*100) + '%'"></div><span>{{ Math.round(run_frac*100) }}%</span></div>
          <div class="hint">{{ run_msg }}</div></div>
      </div>
    </div>
    <div v-if="ms_has">
      <div class="card"><h3>Poverty and inequality</h3>
        <div class="row-flex items-center q-mb-sm">
          <q-select dense outlined v-model="ms_metric" :options="ms_metric_opts" emit-value map-options label="Indicator" style="min-width:280px" id="ms-metric"></q-select>
          <q-select dense outlined v-model="ms_group" :options="ms_group_opts" label="Population group" style="min-width:200px"></q-select>
          <q-select dense outlined multiple use-chips v-model="ms_scens" :options="ms_scen_opts" label="Scenarios" style="min-width:300px"></q-select>
          <span class="hint">{{ ms_unit }}</span>
        </div>
        $(plotly("ms_traces", "ms_layout"))
        $(tbl("ms_cols", "ms_rows"; id = "ms-table"))
      </div>
      <div class="row-flex">
        <div class="card col-flex"><h3>Growth of mean welfare by decile</h3>$(plotly("ms_dec_traces", "ms_dec_layout"))</div>
        <div class="card col-flex"><h3>Growth-incidence curves</h3>
          <q-btn-toggle v-model="ms_gic_mode" no-caps unelevated toggle-color="orange-9" color="white" text-color="primary" class="q-mb-sm"
            :options="[{label:'Reference year to final year',value:'growth'},{label:'Scenario vs base (final year)',value:'vs_base'}]"></q-btn-toggle>
          $(plotly("ms_gic_traces", "ms_gic_layout"))</div>
      </div>
      <div class="row-flex">
        <div class="card col-flex" v-if="ms_tier=='persons'"><h3>Labour market: working-age persons by occupation ('000)</h3>$(tbl("ms_lab_cols", "ms_lab_rows"; id = "ms-lab"))</div>
        <div class="card col-flex"><h3>Income sources and price index by decile (final year)</h3>
          <q-select dense outlined v-model="ms_inc_scen" :options="ms_scen_opts" label="Scenario" style="max-width:240px" class="q-mb-sm"></q-select>
          $(tbl("ms_inc_cols", "ms_inc_rows"; id = "ms-inc"))</div>
      </div>
      <div class="card"><h3>CGE shocks passed to the micro model (ratio to the reference year)</h3>$(tbl("ms_shk_cols", "ms_shk_rows"; id = "ms-shocks"))</div>
    </div>"""
    shell("microsim", "Microsimulation", "Top-down microsimulation with behaviour: CGE results of a run applied to household survey microdata", body)
end
