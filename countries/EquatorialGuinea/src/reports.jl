# Report tables (macro, meso, gov, sdg, education, poverty, labour, solve) computed from the solution levels.
# Monetary values in base-year US$ million (SAM units; the GAMS scaling factor scaling0('sam') is removed),
# people in the units of the population data (thousands), rates in %, prices and quantities as indices (base = 100).

const _IND = Dict(
    :macro => [("gdp_real", "Real GDP (market prices)", "base-year US\$ mn", "GDP"),
        ("gdp_growth", "Real GDP growth", "%", "GDP"),
        ("gdp_growth_target", "GDP growth target (gdpgrw)", "%", "GDP"),
        ("gdp_fc_real", "Real GDP at factor cost", "base-year US\$ mn", "GDP"),
        ("gdp_per_capita", "Real GDP per capita", "base-year US\$", "GDP"),
        ("gdp_nominal", "Nominal GDP", "US\$ mn", "GDP"),
        ("cons_real", "Household consumption", "base-year US\$ mn", "Demand"),
        ("gov_cons", "Government consumption", "base-year US\$ mn", "Demand"),
        ("inv_real", "Fixed investment", "base-year US\$ mn", "Demand"),
        ("absorption", "Absorption", "base-year US\$ mn", "Demand"),
        ("exports", "Exports", "base-year US\$ mn", "Trade"), ("imports", "Imports", "base-year US\$ mn", "Trade"),
        ("exr", "Exchange rate", "index", "Prices"), ("exr_real", "Real exchange rate (EXR/DPI)", "index", "Prices"),
        ("cpi", "Consumer price index", "index", "Prices"), ("dpi", "Domestic producer price index", "index", "Prices"),
        ("tfp_avg", "Average TFP (VA-weighted)", "index", "Productivity"),
        ("unemployment", "Unemployment rate (labour)", "%", "Labour"), ("labour_supply", "Labour supply", "'000", "Labour"),
        ("population", "Population", "'000", "Population"),
        ("gov_rev_gdp", "Government revenue", "% of GDP", "Government"),
        ("gov_spend_gdp", "Government spending (current + investment)", "% of GDP", "Government"),
        ("gov_deficit_gdp", "Government deficit", "% of GDP", "Government"),
        ("gov_borrowing_gdp", "Government net borrowing (domestic + foreign)", "% of GDP", "Government"),
        ("inv_gdp", "Fixed investment", "% of GDP", "Demand"),
        ("foreign_savings_gdp", "Foreign savings", "% of GDP", "Trade")],
    :meso => [("output", "Output", "base-year US\$ mn", "activity"), ("va", "Value added", "base-year US\$ mn", "activity"),
        ("employment", "Labour employment", "'000", "activity"), ("price", "Price", "index", "activity"),
        ("tfp", "TFP", "index", "activity"),
        ("exports", "Exports", "base-year US\$ mn", "commodity"), ("imports", "Imports", "base-year US\$ mn", "commodity"),
        ("consumption", "Household consumption", "base-year US\$ mn", "commodity"),
        ("gov_consumption", "Government consumption", "base-year US\$ mn", "commodity"),
        ("wage", "Wage", "index", "factor"), ("income", "Income", "US\$ mn", "factor/household/institution"),
        ("consumption_pc", "Consumption per capita", "base-year US\$", "household"), ("population", "Population", "'000", "household")],
    :gov => [("revenue_gdp", "Revenue", "% of GDP", "Government"), ("spending_gdp", "Spending", "% of GDP", "Government"),
        ("deficit_gdp", "Deficit", "% of GDP", "Government"), ("borrowing_gdp", "Net borrowing", "% of GDP", "Government"),
        ("consumption", "Consumption", "base-year US\$ mn", "Government"), ("investment", "Investment", "base-year US\$ mn", "Government"),
        ("tdomscal", "Domestic tax scaling (TDOMSCAL)", "", "Government")],
    :sdg => [("u5mr", "Under-five mortality", "per 1000 live births", "SDG 3"), ("matmr", "Maternal mortality", "per 100000 live births", "SDG 3"),
        ("watar", "Access to safe water", "% of population", "SDG 6"), ("sanar", "Access to basic sanitation", "% of population", "SDG 6"),
        ("p0", "Poverty headcount", "%", "SDG 1")],
    :education => [("enrolment", "Enrolment", "'000", "SDG 4"), ("gross_enrolment", "Gross enrolment rate", "%", "SDG 4"),
        ("entry_rate", "Net intake rate (grade 1)", "%", "SDG 4"), ("promotion_rate", "Promotion rate", "%", "SDG 4"),
        ("repetition_rate", "Repetition rate", "%", "SDG 4"), ("dropout_rate", "Dropout rate", "%", "SDG 4"),
        ("continuation_rate", "Continuation from previous cycle", "%", "SDG 4"), ("completion_rate", "Cohort completion rate", "%", "SDG 4"),
        ("graduates", "Graduates", "'000", "SDG 4"), ("quality", "Educational quality", "index", "SDG 4")],
    :poverty => [("p0", "Poverty headcount", "%", "Poverty"), ("p1", "Poverty gap", "%", "Poverty"),
        ("gini", "Gini coefficient", "index", "Inequality"), ("consumption_pc", "Real consumption per capita", "base-year US\$", "Poverty")],
    :labour => [("labour_supply", "Labour supply", "'000", "Labour"), ("employment", "Employment", "'000", "Labour"),
        ("unemployment_rate", "Unemployment rate", "%", "Labour"), ("wage", "Wage", "index", "Labour")],
    :solve => [("status", "Solve status", "", "Solve"), ("iterations", "Iterations", "", "Solve"), ("residual", "Max residual", "", "Solve"),
        ("seconds", "Solve time", "s", "Solve")])

"""
    indicators(table) -> DataFrame

Catalogue of the indicators of a result table: indicator id, label, unit, group.
"""
function indicators(table)
    v = get(_IND, Symbol(table), Tuple{String,String,String,String}[])
    DataFrame(indicator = first.(v), label = getindex.(v, 2), unit = getindex.(v, 3), group = getindex.(v, 4))
end

const _AGEGRP = Dict("cedup1" => "agep", "cedus" => "ages", "cedut" => "aget")

"Compute all report tables for one scenario run. Returns Dict(table => DataFrame)."
function report_tables(scen::String, R::Run, years, infos, PC; gdptarget = false)
    C = R.C; L = R.L
    l(n, k...) = lev(L, n, k)
    ssam = C.scaling0["sam"]; slab = C.scaling0["qlab"]
    mac = DataFrame(scenario = String[], year = Int[], indicator = String[], value = Float64[])
    mes = DataFrame(scenario = String[], year = Int[], group = String[], item = String[], indicator = String[], value = Float64[])
    gov = DataFrame(scenario = String[], year = Int[], indicator = String[], value = Float64[])
    sdg = DataFrame(scenario = String[], year = Int[], indicator = String[], value = Float64[])
    edu = DataFrame(scenario = String[], year = Int[], cycle = String[], indicator = String[], value = Float64[])
    pov = DataFrame(scenario = String[], year = Int[], household = String[], indicator = String[], value = Float64[])
    lab = DataFrame(scenario = String[], year = Int[], factor = String[], indicator = String[], value = Float64[])
    sol = DataFrame(scenario = String[], year = Int[], status = String[], iterations = Int[], residual = Float64[], seconds = Float64[])
    lnk = DataFrame(scenario = String[], year = Int[], var = String[], item = String[], value = Float64[])
    labf =[ff for ff in C.flab if ff in C.fvafn]
    va00 = ssum(aa -> C.pva00[aa] * C.qva00[aa], C.a)
    prevgdp = NaN
    for t in years
        y = parse(Int, t)
        m(ind, v) = push!(mac, (scen, y, ind, v))
        gdp = l(:GDPREAL, t) / ssam
        m("gdp_real", gdp)
        m("gdp_growth", isnan(prevgdp) ? 0.0 : 100 * (gdp / prevgdp - 1))
        gdptarget && m("gdp_growth_target", t == C.tmin ? 0.0 : 100 * C.gdpgrw[t])
        prevgdp = gdp
        m("gdp_fc_real", l(:GDPREALFC, t) / ssam)
        gdpn = l(:GDPNOM, t)
        m("gdp_nominal", gdpn / ssam)
        cons = ssum(cc -> ssum(h -> C.pq00[cc] * l(:QH, cc, h, t), C.h), C.c) / ssam
        gcons = ssum(cc -> C.pq00[cc] * l(:QG, cc, t), C.c) / ssam
        inv = ssum(cc -> ssum(iv -> C.pq00[cc] * l(:QINV, cc, iv, t), C.inv), C.c) / ssam
        dst = ssum(cc -> C.pq00[cc] * (R.P.qdstg[cc, t] + l(:NGOVPAYSCAL, "dstkngov", t) * R.P.qdstdng[cc, t]), C.c) / ssam
        ex = ssum(cc -> C.pwe00[cc] * l(:QE, cc, t), C.c) * C.exr00 / ssam
        im = ssum(cc -> C.pwm00[cc] * l(:QM, cc, t), C.c) * C.exr00 / ssam
        m("cons_real", cons); m("gov_cons", gcons); m("inv_real", inv); m("absorption", cons + gcons + inv + dst)
        m("exports", ex); m("imports", im)
        m("exr", 100 * l(:EXR, t)); m("cpi", 100 * l(:CPI, t)); m("dpi", 100 * l(:DPI, t) / C.dpi00)
        m("exr_real", 100 * l(:EXR, t) / (l(:DPI, t) / C.dpi00))
        m("tfp_avg", 100 * ssum(aa -> C.alphava00[aa] == 0 ? 0.0 : C.pva00[aa] * C.qva00[aa] * l(:ALPHAVA, aa, t) / C.alphava00[aa], C.a) / va00)
        lsup = ssum(ff -> ssum(i -> l(:QFINS, i, ff, t), C.ins), labf)
        unemp = ssum(ff -> l(:UERAT, ff, t) * ssum(i -> l(:QFINS, i, ff, t), C.ins), labf)
        m("unemployment", lsup == 0 ? 0.0 : 100 * unemp / lsup)
        m("labour_supply", lsup / slab)
        popt = l(:POP, "total", t) / slab
        m("population", popt)
        m("gdp_per_capita", gdp / popt * 1000)
        govinv = ssum(ff -> ssum(g -> l(:PK, ff, t) * l(:DKINS, g, ff, t), C.insgov), C.fcap)
        m("gov_rev_gdp", 100 * l(:YG, t) / gdpn)
        m("gov_spend_gdp", 100 * (l(:EG, t) + govinv) / gdpn)
        m("gov_deficit_gdp", 100 * (l(:EG, t) + govinv - l(:YG, t)) / gdpn)
        borrow = l(:NDFG, t) + l(:NFFG, t) * l(:EXR, t)
        m("gov_borrowing_gdp", 100 * borrow / gdpn)
        invn = ssum(cc -> ssum(iv -> l(:PQ, cc, t) * l(:QINV, cc, iv, t), C.inv), C.c)
        m("inv_gdp", 100 * invn / gdpn)
        m("foreign_savings_gdp", 100 * l(:FSAV, t) * l(:EXR, t) / gdpn)
        # government
        g(ind, v) = push!(gov, (scen, y, ind, v))
        g("revenue_gdp", 100 * l(:YG, t) / gdpn); g("spending_gdp", 100 * (l(:EG, t) + govinv) / gdpn)
        g("deficit_gdp", 100 * (l(:EG, t) + govinv - l(:YG, t)) / gdpn); g("borrowing_gdp", 100 * borrow / gdpn)
        g("consumption", gcons)
        g("investment", ssum(ff -> ssum(g_ -> C.pk00[ff] * l(:DKINS, g_, ff, t), C.insgov), C.fcap) / ssam)
        g("tdomscal", l(:TDOMSCAL, t))
        for x in C.acgovrec
            C.govrec00[x] != 0 && g("rec_" * x * "_gdp", 100 * l(:GOVREC, x, t) / gdpn)
        end
        for x in C.acgovspnd
            C.govspnd00[x] != 0 && g("spnd_" * x * "_gdp", 100 * l(:GOVSPND, x, t) / gdpn)
        end
        # meso
        me(gr, it, ind, v) = push!(mes, (scen, y, gr, it, ind, v))
        for aa in C.a
            me("activity", aa, "output", C.pa00[aa] * l(:QA, aa, t) / ssam)
            me("activity", aa, "va", C.pva00[aa] * l(:QVA, aa, t) / ssam)
            me("activity", aa, "employment", ssum(ff -> l(:QF, ff, aa, t), labf) / slab)
            me("activity", aa, "price", 100 * l(:PA, aa, t))
            C.alphava00[aa] != 0 && me("activity", aa, "tfp", 100 * l(:ALPHAVA, aa, t) / C.alphava00[aa])
        end
        for cc in C.c
            cc in C.ce && me("commodity", cc, "exports", C.pwe00[cc] * l(:QE, cc, t) * C.exr00 / ssam)
            cc in C.cm && me("commodity", cc, "imports", C.pwm00[cc] * l(:QM, cc, t) * C.exr00 / ssam)
            C.pq00[cc] != 0 && me("commodity", cc, "price", 100 * l(:PQ, cc, t) / C.pq00[cc])
            me("commodity", cc, "consumption", ssum(h -> C.pq00[cc] * l(:QH, cc, h, t), C.h) / ssam)
            C.qg00[cc] != 0 && me("commodity", cc, "gov_consumption", C.pq00[cc] * l(:QG, cc, t) / ssam)
        end
        for ff in C.f
            ff in C.fvafn || continue
            me("factor", ff, "wage", 100 * l(:WF, ff, t) / C.wf00[ff])
            me("factor", ff, "employment", ssum(aa -> l(:QF, ff, aa, t), C.a) / (ff in C.flab ? slab : ssam))
            me("factor", ff, "income", l(:YF, ff, t) / ssam)
        end
        for h in C.h
            me("household", h, "income", l(:YI, h, t) / ssam)
            me("household", h, "consumption", l(:EH, h, t) / l(:CPI, t) / ssam)
            me("household", h, "consumption_pc", (l(:EH, h, t) / l(:CPI, t) / ssam) / (l(:POP, h, t) / slab) * 1000)
            me("household", h, "population", l(:POP, h, t) / slab)
        end
        me("institution", "gov", "income", l(:YG, t) / ssam)
        # SDG
        for s in C.sdgstd
            push!(sdg, (scen, y, s, l(:SDGVAL, s, t)))
        end
        # education
        if C.sdgmodel
            for cc in C.cedu
                cyc = cc in C.cedup1 ? "primary" : cc in C.cedus ? "secondary" : cc in C.cedut ? "tertiary" : cc
                e(ind, v) = push!(edu, (scen, y, cyc, ind, v))
                grs = [gx for gx in C.grd if (cc, gx) in C.mcedugrd]
                enr = ssum(gx -> l(:QENR, cc, gx, t), grs)
                e("enrolment", enr / slab)
                agk = cc in C.cedup1 ? "cedup1" : cc in C.cedus ? "cedus" : "cedut"
                pa = lev(R.L0, :POP, (_AGEGRP[agk], t))
                pa == 0 && (pa = C.pop0[_AGEGRP[agk], t])
                pa != 0 && e("gross_enrolment", 100 * enr / pa)
                cc in C.cedup1 && e("entry_rate", 100 * l(:SHREDU, "neting1", cc, t))
                e("promotion_rate", 100 * l(:SHREDU, "prom", cc, t))
                e("repetition_rate", 100 * l(:SHREDU, "rep", cc, t))
                e("dropout_rate", 100 * l(:SHREDU, "dropout", cc, t))
                C.shredu00["grdcont", cc] != 0 && e("continuation_rate", 100 * l(:SHREDU, "grdcont", cc, t))
                e("completion_rate", 100 * l(:SHREDU, "prom", cc, t)^C.yrcyc[cc] * (cc in C.cedup1 ? l(:SHREDU, "neting1", cc, t) : 1.0))
                gmax = [gx for gx in grs if (cc, gx) in C.mcedugrdmax]
                e("graduates", ssum(gx -> l(:SHREDU, "prom", cc, t) * l(:QENR, cc, gx, t), gmax) / slab)
                e("quality", 100 * l(:EDUQUAL, cc, t))
            end
        end
        # labour
        for ff in labf
            ls = ssum(i -> l(:QFINS, i, ff, t), C.ins)
            push!(lab, (scen, y, ff, "labour_supply", ls / slab))
            push!(lab, (scen, y, ff, "employment", ssum(aa -> l(:QF, ff, aa, t), C.a) / slab))
            push!(lab, (scen, y, ff, "unemployment_rate", 100 * l(:UERAT, ff, t)))
            push!(lab, (scen, y, ff, "wage", 100 * l(:WF, ff, t) / C.wf00[ff]))
        end
        push!(lab, (scen, y, "total", "labour_supply", lsup / slab))
        push!(lab, (scen, y, "total", "unemployment_rate", lsup == 0 ? 0.0 : 100 * unemp / lsup))
        microlink_rows!(lnk, C, L, scen, t, labf)
    end
    # poverty
    for (h, y, ind, v) in poverty_indicators(C, L, PC, years)
        push!(pov, (scen, y, h, ind, v))
        (h == "total" && ind == "p0") && push!(sdg, (scen, y, "p0", v))
    end
    sort!(sdg, [:year])
    for i in infos
        push!(sol, (scen, parse(Int, i.year), i.status, i.iterations, i.residual, i.seconds))
    end
    Dict(:macro => mac, :meso => mes, :gov => gov, :sdg => sdg, :education => edu, :poverty => pov, :labour => lab, :solve => sol,
        :microlink => lnk)
end

"""
CGE variables used by the microsimulation (cgelink.py of the Excel version), levels in model units:
pop/h, yi/h, ylab/h (labour factor income), cons_pc/h (real per-capita consumption), wage/f (average wage incl.
WFDIST), emp_ag/f, emp_nag/f (employment in agricultural / other activities), va_farm and va_se (nominal value added
per worker in agriculture and in informal non-farm activities), pq/c, qh/c|h, cpi.
"""
function microlink_rows!(lnk, C, L, scen, t, labf)
    y = parse(Int, t)
    l(n, k...) = lev(L, n, k)
    p(v, it, x) = push!(lnk, (scen, y, v, it, x))
    agr = [aa for aa in C.a if aa in C.aagr]
    inf = informal_activities(C)
    for h in C.h
        p("pop", h, l(:POP, h, t)); p("yi", h, l(:YI, h, t))
        p("ylab", h, ssum(ff -> l(:YIF, h, ff, t), labf))
        p("cons_pc", h, l(:EH, h, t) / l(:CPI, t) / l(:POP, h, t))
    end
    for ff in labf
        q = ssum(aa -> l(:QF, ff, aa, t), C.a)
        p("wage", ff, q == 0 ? 0.0 : ssum(aa -> l(:WF, ff, t) * l(:WFDIST, ff, aa, t) * l(:QF, ff, aa, t), C.a) / q)
        p("emp_ag", ff, ssum(aa -> l(:QF, ff, aa, t), agr))
        p("emp_nag", ff, q - ssum(aa -> l(:QF, ff, aa, t), agr))
    end
    vapw(as) = (n = ssum(aa -> ssum(ff -> l(:QF, ff, aa, t), labf), as); n == 0 ? NaN : ssum(aa -> l(:PVA, aa, t) * l(:QVA, aa, t), as) / n)
    p("va_farm", "", vapw(agr)); p("va_se", "", vapw(inf))
    for cc in C.c
        p("pq", cc, l(:PQ, cc, t))
        for h in C.h
            q = l(:QH, cc, h, t)
            q != 0 && p("qh", cc * "|" * h, q)
        end
    end
    p("cpi", "", l(:CPI, t))
    nothing
end

const _INFORMAL = Set(["food", "text", "wood", "omnf", "cons", "trad", "hotl", "tran", "osrv", "furn", "prfd", "prgr",
    "prfi", "meat", "bvtb", "oman", "csrv"])
"Informal non-farm activities (small-scale manufacturing, construction, trade, hotels, transport, other services)."
informal_activities(C) = [aa for aa in C.a if replace(aa, r"^a-" => "") in _INFORMAL]
