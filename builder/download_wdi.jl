# Bulk download of World Bank WDI indicators for all countries of countries.jl (one API call per indicator).
# Port of download_wdi.py. Output: data/wdi/wdi_long.csv (iso3, indicator_code, year, value) and data/wdi/download_log.txt.
# The pipeline uses the cached file by default; download only with `pipeline.jl ... --download` or download_wdi().
# Indicator lists = those of the Sierra Leone downloader (SDGSIM-SierraLeone/data/online/download_sl_data.py: WDI dict,
# incl. the 5-year age groups POP_AGE) plus the fiscal/external items used for the SAM (EXTRA).

using HTTP, JSON3, Dates

const WDI_SL = [
    "Education" => "SE.PRE.ENRR SE.PRE.ENRR.FE SE.PRE.ENRR.MA SE.PRM.ENRR SE.PRM.ENRR.FE SE.PRM.ENRR.MA SE.PRM.NENR SE.PRM.NENR.FE SE.PRM.NENR.MA SE.PRM.TENR SE.PRM.TENR.FE SE.PRM.TENR.MA SE.SEC.ENRR SE.SEC.ENRR.FE SE.SEC.ENRR.MA SE.SEC.NENR SE.SEC.NENR.FE SE.SEC.NENR.MA SE.SEC.ENRR.LO SE.SEC.ENRR.UP SE.SEC.ENRL.LO SE.SEC.ENRL.UP SE.SEC.ENRL.GC SE.SEC.ENRL.VO SE.TER.ENRR SE.TER.ENRR.FE SE.TER.ENRR.MA SE.TER.ENRL SE.PRM.GINT.ZS SE.PRM.NINT.ZS SE.PRM.CMPT.ZS SE.PRM.CMPT.FE.ZS SE.PRM.CMPT.MA.ZS SE.SEC.CMPT.LO.ZS SE.SEC.CMPT.LO.FE.ZS SE.SEC.CMPT.LO.MA.ZS SE.PRM.PRSL.ZS SE.PRM.PRS5.ZS SE.PRM.REPT.ZS SE.SEC.REPT.ZS SE.SEC.PROG.ZS SE.PRM.ENRL SE.SEC.ENRL SE.TER.ENRL SE.PRE.ENRL SE.PRM.TCHR SE.SEC.TCHR SE.TER.TCHR SE.PRM.ENRL.TC.ZS SE.SEC.ENRL.TC.ZS SE.SEC.ENRL.LO.TC.ZS SE.SEC.ENRL.UP.TC.ZS SE.PRE.ENRL.TC.ZS SE.TER.ENRL.TC.ZS SE.PRM.UNER SE.PRM.UNER.ZS SE.SEC.UNER.LO.ZS SE.XPD.TOTL.GD.ZS SE.XPD.TOTL.GB.ZS SE.XPD.PRIM.PC.ZS SE.XPD.SECO.PC.ZS SE.XPD.TERT.PC.ZS SE.XPD.PRIM.ZS SE.XPD.SECO.ZS SE.XPD.TERT.ZS SE.XPD.CPRM.ZS SE.PRE.DURS SE.PRM.AGES SE.PRM.DURS SE.SEC.AGES SE.SEC.DURS SE.SEC.DURS.LO SE.SEC.DURS.UP SE.COM.DURS SE.ADT.LITR.ZS SE.ADT.LITR.FE.ZS SE.ADT.LITR.MA.ZS SE.ADT.1524.LT.ZS SE.ADT.1524.LT.FE.ZS SE.ADT.1524.LT.MA.ZS SE.PRM.PRIV.ZS SE.SEC.PRIV.ZS SE.LPV.PRIM",
    "Health" => "SP.DYN.IMRT.IN SH.DYN.MORT SH.DYN.NMRT SH.STA.MMRT SH.STA.MMRT.NE SH.STA.BRTC.ZS SH.STA.ANVC.ZS SH.IMM.IDPT SH.IMM.MEAS SH.IMM.HEPB SH.XPD.CHEX.GD.ZS SH.XPD.CHEX.PC.CD SH.XPD.GHED.CH.ZS SH.XPD.GHED.GE.ZS SH.XPD.GHED.GD.ZS SH.XPD.OOPC.CH.ZS SH.XPD.EHEX.CH.ZS SH.MED.PHYS.ZS SH.MED.NUMW.P3 SH.MED.BEDS.ZS SH.STA.STNT.ZS SH.STA.WAST.ZS SH.STA.MALN.ZS SP.DYN.LE00.IN SP.DYN.LE00.FE.IN SP.DYN.LE00.MA.IN SP.DYN.TFRT.IN SP.DYN.CBRT.IN SP.DYN.CDRT.IN SP.ADO.TFRT SH.HIV.INCD.ZS SH.DYN.AIDS.ZS SH.TBS.INCD SH.MLR.INCD.P3 SH.UHC.SRVS.CV.XD SH.STA.MALR SP.DYN.CONU.ZS",
    "WASH" => "SH.H2O.BASW.ZS SH.H2O.BASW.RU.ZS SH.H2O.BASW.UR.ZS SH.H2O.SMDW.ZS SH.H2O.SMDW.RU.ZS SH.H2O.SMDW.UR.ZS SH.STA.BASS.ZS SH.STA.BASS.RU.ZS SH.STA.BASS.UR.ZS SH.STA.SMSS.ZS SH.STA.SMSS.RU.ZS SH.STA.SMSS.UR.ZS SH.STA.ODFC.ZS SH.STA.ODFC.RU.ZS SH.STA.ODFC.UR.ZS SH.STA.HYGN.ZS SH.STA.HYGN.RU.ZS SH.STA.HYGN.UR.ZS",
    "Population" => "SP.POP.TOTL SP.POP.TOTL.FE.IN SP.POP.TOTL.MA.IN SP.RUR.TOTL SP.URB.TOTL SP.RUR.TOTL.ZS SP.URB.TOTL.IN.ZS SP.POP.GROW SP.URB.GROW SP.RUR.TOTL.ZG SP.POP.0014.TO.ZS SP.POP.1564.TO.ZS SP.POP.65UP.TO.ZS SP.POP.0014.TO SP.POP.1564.TO SP.POP.65UP.TO SP.POP.DPND SP.POP.DPND.YG SP.POP.DPND.OL SP.DYN.AMRT.FE SP.DYN.AMRT.MA",
    "Labour" => "SL.TLF.TOTL.IN SL.TLF.TOTL.FE.ZS SL.TLF.CACT.ZS SL.TLF.CACT.FE.ZS SL.TLF.CACT.MA.ZS SL.TLF.CACT.NE.ZS SL.UEM.TOTL.ZS SL.UEM.TOTL.NE.ZS SL.UEM.1524.ZS SL.EMP.TOTL.SP.ZS SL.AGR.EMPL.ZS SL.IND.EMPL.ZS SL.SRV.EMPL.ZS SL.EMP.VULN.ZS SL.EMP.WORK.ZS SL.EMP.SELF.ZS SL.TLF.BASC.ZS SL.TLF.INTM.ZS SL.TLF.ADVN.ZS SL.UEM.BASC.ZS SL.UEM.INTM.ZS SL.UEM.ADVN.ZS SL.GDP.PCAP.EM.KD",
    "Poverty-Macro" => "SI.POV.NAHC SI.POV.RUHC SI.POV.URHC SI.POV.DDAY SI.POV.LMIC SI.POV.UMIC SI.POV.GINI SI.DST.FRST.20 SI.DST.02ND.20 SI.DST.03RD.20 SI.DST.04TH.20 SI.DST.05TH.20 SI.DST.10TH.10 NY.GDP.MKTP.CN NY.GDP.MKTP.CD NY.GDP.MKTP.KN NY.GDP.MKTP.KD.ZG NY.GDP.PCAP.CD NY.GDP.PCAP.KD NY.GDP.DEFL.ZS NE.CON.PRVT.ZS NE.CON.GOVT.ZS NE.GDI.TOTL.ZS NE.GDI.FTOT.ZS NE.EXP.GNFS.ZS NE.IMP.GNFS.ZS NV.AGR.TOTL.ZS NV.IND.TOTL.ZS NV.IND.MANF.ZS NV.SRV.TOTL.ZS GC.TAX.TOTL.GD.ZS GC.REV.XGRT.GD.ZS GC.XPN.TOTL.GD.ZS GC.DOD.TOTL.GD.ZS PA.NUS.FCRF FP.CPI.TOTL.ZG BX.TRF.PWKR.DT.GD.ZS DT.ODA.ODAT.GN.ZS BX.KLT.DINV.WD.GD.ZS",
]
const POP_AGES = ["0004", "0509", "1014", "1519", "2024", "2529", "3034", "3539", "4044", "4549",
                  "5054", "5559", "6064", "6569", "7074", "7579", "80UP"]
const POP_AGE = vcat(["SP.POP.$a.$s" for a in POP_AGES for s in ("FE", "MA")],
                     ["SP.POP.$a.$s.5Y" for a in POP_AGES for s in ("FE", "MA")])
const WDI_EXTRA = """BX.TRF.PWKR.CD.DT BX.TRF.PWKR.DT.GD.ZS DT.ODA.ODAT.CD GC.TAX.TOTL.GD.ZS GC.TAX.YPKG.ZS GC.TAX.GSRV.RV.ZS GC.TAX.IMPT.ZS
  GC.REV.GOTR.ZS GC.REV.SOCL.ZS GC.REV.XGRT.GD.ZS GC.XPN.TOTL.GD.ZS GC.XPN.TRFT.ZS GC.XPN.INTP.ZS GC.NLD.TOTL.GD.ZS
  NE.CON.PRVT.CD NE.CON.GOVT.CD NE.GDI.FTOT.CD NE.GDI.FPRV.ZS PA.NUS.ATLS NY.GDP.MKTP.CD SL.AGR.EMPL.ZS
  SE.XPD.PRIM.ZS SE.XPD.SECO.ZS SE.XPD.TERT.ZS SH.XPD.GHED.GD.ZS SE.XPD.TOTL.GD.ZS DT.DOD.DECT.GN.ZS GC.DOD.TOTL.GD.ZS"""

function wdi_codes()
    codes = String[]
    for (k, v) in WDI_SL
        append!(codes, split(v))
        k == "Population" && append!(codes, POP_AGE)
    end
    append!(codes, split(WDI_EXTRA))
    return unique(codes)
end

function wdi_fetch(code, isos)
    url = "https://api.worldbank.org/v2/country/$isos/indicator/$code"
    for i in 1:4
        try
            r = HTTP.get(url; query=["format" => "json", "per_page" => "20000", "date" => "1990:2025"], readtimeout=120,
                         headers=["User-Agent" => "Mozilla/5.0 (data-download-script)"], status_exception=false)
            if r.status == 200
                j = JSON3.read(r.body)
                (length(j) < 2 || j[2] === nothing) && return Tuple{String,String,Int,Float64}[]
                return [(String(d.countryiso3code), code, parse(Int, d.date), Float64(d.value)) for d in j[2] if d.value !== nothing]
            end
        catch e
        end
        sleep(3i)
    end
    error("failed")
end

"""Downloads all indicators for all countries; writes data/wdi/wdi_long.csv (or `out`) and download_log.txt."""
function download_wdi(; out=joinpath(DATA, "wdi", "wdi_long.csv"))
    isos = join([iso for (g, (iso, name)) in COUNTRIES], ";")
    codes = wdi_codes()
    res = asyncmap(codes; ntasks=6) do c
        try
            (c, wdi_fetch(c, isos), nothing)
        catch e
            (c, Tuple{String,String,Int,Float64}[], sprint(showerror, e))
        end
    end
    rows = Tuple{String,String,Int,Float64}[]
    log = String[]
    for (c, rr, err) in res
        append!(rows, rr)
        push!(log, "$c: $(length(rr)) values" * (err === nothing ? "" : " ERROR $err"))
        println(log[end])
    end
    mkpath(dirname(out))
    df = DataFrame(iso3=getindex.(rows, 1), indicator_code=getindex.(rows, 2), year=getindex.(rows, 3), value=getindex.(rows, 4))
    CSV.write(out, df)
    write(joinpath(dirname(out), "download_log.txt"), Dates.format(now(), "yyyy-mm-dd HH:MM") * "\n" * join(log, "\n"))
    _WDI[] = nothing
    println("done $(nrow(df)) values, $(length(unique(df.iso3))) countries")
    return out
end
