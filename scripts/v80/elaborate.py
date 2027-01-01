"""Statically elaborate the simulation hierarchy and check the SoC configuration."""

import pyslang
from pyslang.driver import Driver


def main():
    if pyslang.__version__ != "12.3.0":
        raise SystemExit("Use pyslang 12.3.0 for the V80 baseline")
    driver = Driver()
    driver.addStandardArgs()
    if not (driver.parseCommandLine("slang --top soc_tb --timescale 1ns/1ps -f runs/v80/soc.f")
            and driver.processOptions() and driver.parseAllSources()):
        raise SystemExit("Cannot parse the SoC simulation sources")
    compilation = driver.createCompilation()
    driver.reportCompilation(compilation, False)
    driver.runAnalysis(compilation)
    if not driver.reportDiagnostics(False):
        raise SystemExit(1)

    root = compilation.getRoot()
    base = "soc_tb.i_dut.i_core."
    for instance, module in (("i_cva6_core", "cva6"), ("xif", "core_v_xif"),
                             ("i_matrix_accelerator", "matrix_accelerator")):
        symbol = root.lookupName(base + instance)
        if symbol is None or symbol.definition.name != module:
            raise SystemExit(f"Expected {module} at {base}{instance}")
    # Read the packed parameter on the actual CPU, not the package defaults.
    config = root.lookupName(base + "i_cva6_core.CVA6Cfg")
    for name, value in (("XLEN", 64), ("CvxifEn", 1)):
        field = config.type.canonicalType.find(name)
        lo = field.bitOffset
        bits = config.value.value.slice(lo + field.type.bitWidth - 1, lo)
        if bits.hasUnknown or int(bits) != value:
            raise SystemExit(f"Expected CVA6Cfg.{name} = {value}, got {bits}")
    expected = {
        "xif.X_RFR_WIDTH": 64,
        "core_axi.AXI_DATA_WIDTH": 256,
        "i_matrix_accelerator.PRF_LOG_P": 1,
        "i_matrix_accelerator.PRF_LOG_Q": 2,
        "i_matrix_accelerator.PRF_LOG_N": 10,
        "i_matrix_accelerator.PRF_LOG_M": 10,
    }
    for name, value in expected.items():
        symbol = root.lookupName(base + name)
        if symbol is None or int(symbol.value.value) != value:
            raise SystemExit(f"Expected {base}{name} = {value}")
    print("Verified RV64 CVA6, enabled 64-bit XIF, 256-bit AXI and 1024x1024 PRF with 2x4 banks")


if __name__ == "__main__":
    main()
