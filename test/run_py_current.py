"""Runs the CURRENT Python builder of SDGSIM-Africa (imported read-only, nothing is written there) into another folder:
    python -I test/run_py_current.py <outdir> <gtap,codes> [--robust] [--short]
Each country goes to <outdir>/<Country>/ (no .inc files). Requires the Python environment of SDGSIM-Africa (pandas,
openpyxl, numpy) and GAMS gdxdump (read by workbooks.gdx_labels). Used by test/validate_builder.jl --pyref <outdir>."""
import os
import sys
B = r"F:\CGE-MAMS\SDGSIM\SDGSIM-Africa\builder"
sys.dont_write_bytecode = True
sys.path.insert(0, B)
import build_country as BC  # noqa: E402
OUT = os.path.abspath(sys.argv[1])
_init = BC.Ctx.__init__


def init(self, g):
    _init(self, g)
    self.out = os.path.join(OUT, self.name)


BC.Ctx.__init__ = init
BC.write_inc = lambda ctx: None
for g in sys.argv[2].split(","):
    BC.build(g, robust="--robust" in sys.argv, short="--short" in sys.argv)
