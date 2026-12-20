# African countries that are separate regions in the GTAP 11b (2017) aggregation (port of countries.py)
# gtap code => (ISO3, folder name); order = order of countries.py
const COUNTRIES = [
    "egy" => ("EGY", "Egypt"), "mar" => ("MAR", "Morocco"), "tun" => ("TUN", "Tunisia"), "dza" => ("DZA", "Algeria"),
    "ben" => ("BEN", "Benin"), "bfa" => ("BFA", "BurkinaFaso"), "cmr" => ("CMR", "Cameroon"), "civ" => ("CIV", "CotedIvoire"),
    "gha" => ("GHA", "Ghana"), "gin" => ("GIN", "Guinea"), "mli" => ("MLI", "Mali"), "ner" => ("NER", "Niger"),
    "nga" => ("NGA", "Nigeria"), "sen" => ("SEN", "Senegal"), "tgo" => ("TGO", "Togo"),
    "caf" => ("CAF", "CentralAfricanRep"), "tcd" => ("TCD", "Chad"), "cog" => ("COG", "Congo"), "cod" => ("COD", "DRCongo"),
    "gnq" => ("GNQ", "EquatorialGuinea"), "gab" => ("GAB", "Gabon"),
    "com" => ("COM", "Comoros"), "eth" => ("ETH", "Ethiopia"), "ken" => ("KEN", "Kenya"), "uga" => ("UGA", "Uganda"),
    "rwa" => ("RWA", "Rwanda"), "mdg" => ("MDG", "Madagascar"), "mwi" => ("MWI", "Malawi"), "mus" => ("MUS", "Mauritius"),
    "moz" => ("MOZ", "Mozambique"), "sdn" => ("SDN", "Sudan"), "tza" => ("TZA", "Tanzania"), "zmb" => ("ZMB", "Zambia"),
    "zwe" => ("ZWE", "Zimbabwe"),
    "bwa" => ("BWA", "Botswana"), "swz" => ("SWZ", "Eswatini"), "nam" => ("NAM", "Namibia"), "zaf" => ("ZAF", "SouthAfrica"),
]
const COUNTRY = Dict(COUNTRIES)

# Build options with which the Python pipeline produced the published datasets (from the build logs: "Robust build" =
# --robust, "Simulation period" = --short). All other countries: default build.
#   robust: sectors below 0.3% of GDP dropped, long-run growth capped at 5%;  short: model solved 2017-2035
const BUILD_OPTIONS = Dict(
    "gin" => (robust=true, short=true),     # Guinea
    "mwi" => (robust=true, short=true),     # Malawi
    "caf" => (robust=false, short=true),    # CentralAfricanRep
    "cog" => (robust=false, short=true),    # Congo
)
build_options(g) = get(BUILD_OPTIONS, g, (robust=false, short=false))

"""gtap code for a gtap code, ISO3 or folder name (case-insensitive)"""
function gtapcode(x::AbstractString)
    lx = lowercase(x)
    for (g, (iso, name)) in COUNTRIES
        (lx == g || lx == lowercase(iso) || lx == lowercase(name)) && return g
    end
    error("unknown country $x")
end
