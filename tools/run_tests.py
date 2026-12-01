"""Run from any directory: python tools/run_tests.py [--digital-jar path --java-home path]."""
import argparse
import csv
import os
from pathlib import Path
import shutil
import subprocess
import sys
import xml.etree.ElementTree as ET

from onegate_model import read_hex, trace
from test_programs import additions, directed

ROOT = Path(__file__).resolve().parents[1]


def executable(name, directory=None):
    result = shutil.which(name, path=str(directory) if directory else None)
    if not result:
        raise RuntimeError(f"{name} not found; install it or provide its tools directory")
    return result


def run(command, log, cwd=ROOT):
    result = subprocess.run([str(x) for x in command], cwd=cwd, capture_output=True, text=True)
    log.write_text(result.stdout + result.stderr, encoding="utf-8")
    if result.returncode:
        raise RuntimeError(f"Command failed ({result.returncode}); see {log}\n{result.stdout}{result.stderr}")
    return result.stdout


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--iverilog-dir", type=Path)
    parser.add_argument("--digital-jar", type=Path)
    parser.add_argument("--java-home", type=Path)
    parser.add_argument("--build", type=Path, default=ROOT / "build" / "verification")
    args = parser.parse_args()
    if args.iverilog_dir:
        # Icarus child executables also need the runtime DLLs in its bin folder.
        args.iverilog_dir = args.iverilog_dir.resolve()
        os.environ["PATH"] = str(args.iverilog_dir) + os.pathsep + os.environ.get("PATH", "")
    build = args.build.resolve()
    build.mkdir(parents=True, exist_ok=True)
    # A failed new invocation must not leave an older success summary in view.
    (build / "summary.txt").write_text("Verification in progress; no result yet.\n", encoding="utf-8")
    compiler = executable("iverilog", args.iverilog_dir)
    simulator = executable("vvp", args.iverilog_dir)
    sources = sorted((ROOT / "verilog").glob("*.sv"))
    run([compiler, "-g2012", "-Wall", "-s", "trace_tb", "-o", build / "trace.vvp",
         *sources, ROOT / "verilog/tests/trace_tb.sv"], build / "compile.log")
    run([compiler, "-g2012", "-Wall", "-s", "interfaces_tb", "-o", build / "interfaces.vvp",
         *sources, ROOT / "verilog/tests/interfaces_tb.sv"], build / "interfaces_compile.log")
    output = run([simulator, build / "interfaces.vvp"], build / "interfaces.log")
    print(output.strip())
    java = None
    if args.digital_jar:
        java_bin = args.java_home / "bin" if args.java_home else None
        java = executable("java", java_bin)
        javac = executable("javac", java_bin)
        args.digital_jar = args.digital_jar.resolve()
        run([javac, "-cp", args.digital_jar, "-d", build, ROOT / "tools/DigitalCheck.java"], build / "javac.log")
    cases = [(f"test_{i:02d}", read_hex(ROOT / f"OneGatePython/test_{i:02d}.hex"), None) for i in (1, 2)]
    cases += list(directed())
    add_cases = list(additions())
    totals = {name: total for name, _, total in add_cases}
    cases += [(name, program, None) for name, program, _ in add_cases]
    total_edges = 0
    for name, program, bound in cases:
        folder = build / name
        folder.mkdir(exist_ok=True)
        machine, rows, retired = trace(program, limit=bound or 2000, bounded=bound is not None)
        if name == "test_01":
            assert machine.byte(0x10) == 0x35 and machine.byte(0x18) == 0xca
            assert retired == 20 and machine.pc == 0x0b
        if name == "test_02":
            assert machine.byte(0x28) == machine.byte(0x60) == (0xaa ^ 0xcc ^ 0xf0)
            assert machine.byte(0x30) == ((0xaa & 0xcc) | (0xaa & 0xf0) | (0xcc & 0xf0))
            assert retired == 182 and machine.pc == 0x26
        if name in totals:
            assert machine.byte(0x20) == totals[name] % 256
            assert (machine.ram >> 0x40 & 1) == totals[name] // 256
        image = folder / "program.mem"
        image.write_text("".join(f"{ins:07x}\n" for ins in program + [0] * (256 - len(program))), encoding="ascii")
        vectors = folder / "expected.vec"
        vectors.write_text("".join(" ".join(f"{value:x}" for value in row) + "\n" for row in rows), encoding="ascii")
        with (folder / "expected.csv").open("w", newline="", encoding="ascii") as stream:
            writer = csv.writer(stream)
            writer.writerow(("cycle", "pc", "link", "ram"))
            writer.writerows((i, f"{r[5]:02x}", f"{r[6]:02x}", f"{r[8]:064x}") for i, r in enumerate(rows))
        run([simulator, build / "trace.vvp", f"+image={image.as_posix()}",
             f"+vectors={vectors.as_posix()}"], folder / "rtl.log")
        if java:
            circuit = folder / "Digital"
            circuit.mkdir(exist_ok=True)
            for file in (ROOT / "Digital").glob("*.dig"):
                shutil.copyfile(file, circuit / file.name)
            hex_file = folder / "program.hex"
            hex_file.write_text("v2.0 raw\n" + "".join(f"{ins:07x}\n" for ins in program), encoding="ascii")
            cu = ET.parse(circuit / "CU.dig")
            entry = cu.find(".//visualElement[elementName='ROM']/elementAttributes/entry[string='lastDataFile']/file")
            if entry is None:
                raise RuntimeError("Cannot locate Digital ROM file path")
            entry.text = str(hex_file)
            cu.write(circuit / "CU.dig", encoding="utf-8", xml_declaration=True)
            run([java, "-Djava.awt.headless=true", "-cp", f"{build}{os.pathsep}{args.digital_jar}",
                 "DigitalCheck", circuit / "CPU.dig", vectors, folder / "digital.csv"], folder / "digital.log")
            if (folder / "digital.csv").read_text() != (folder / "expected.csv").read_text():
                raise RuntimeError(f"Digital trace mismatch: {name}")
        total_edges += len(rows)
        print(f"PASS {name}: {retired} instructions, {len(rows)} checked edges" + (", Digital agrees" if java else ""))
    result = (f"PASS: {len(cases)} program scenarios; {total_edges} clock edges checked per engine.\n"
              "RTL: all RAM bits, PC, LINK, windows, write ports and HALT checked each edge.\n"
              "ALU truth table, reset, program loading and execution-time write protection passed.\n"
              + ("Digital: all RAM bits, PC and LINK agree with reference at every edge.\n" if java
                 else "Digital: unverified in this invocation (no --digital-jar supplied).\n"))
    (build / "summary.txt").write_text(result, encoding="utf-8")
    print(result, end="")


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError, ValueError, AssertionError) as error:
        print(f"FAIL: {error}", file=sys.stderr)
        sys.exit(1)
