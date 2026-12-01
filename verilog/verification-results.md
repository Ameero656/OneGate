# FPGA port verification — November 30, 2026

Source: Digital single-cycle branch at `c1cc9bee271abee7170e1e70f2ebddcd17ff5d22`. The port builds on the existing local RTL draft recovered from the November 19 setup. No assembler or stored-function implementation was replaced.

## Observed results

| Check | Result |
| --- | --- |
| Python model/input tests | 5 tests passed |
| Icarus RTL vs independent Python model | 61 program scenarios passed; 5,310 checked edges |
| Actual Digital engine vs model | Same 61 scenarios and 5,310 edges passed |
| Interface testbench | ALU truth table, file boot, program upload/write protection, reset and RAM retention passed |
| Vivado XSim RTL | Supplied `test_01` and `test_02` passed |
| Vivado synthesized-netlist functional simulation | `test_01`, `test_02`, `add8_01`, `windows_15`, `random_02` passed |
| Vivado synthesis, placement and routing | Completed for `xc7a12ticsg325-1L` |
| Routed timing at 20 ns / 50 MHz | Setup slack **+5.308 ns**, hold slack **+0.115 ns** |
| Routed utilization | 578 LUTs (434 logic, 144 memory); 304 registers; zero block RAMs |
| Timing checks | No unclocked registers, unconstrained internal endpoints, missing I/O delays, or combinational/latch loops reported |

Tools used locally: Icarus Verilog 13.0, Python 3.12, Digital v0.31, Temurin JDK 21.0.13, Vivado 2025.2. Commands and interfaces are in [README.md](README.md).

`test_01` executes 20 instructions and stops at PC `0x0b`; `0x35` is inverted to `0xca`. `test_02` executes 182 instructions and stops at `0x26`; its two full-adder calls produce sum vector `0x96` at byte bases `0x28` and `0x60` and carry vector `0xe8` at `0x30`. It tests independent one-bit full adders. Separate generated workloads test 24 eight-bit additions with ripple carry, including overflow and carry-in.

The RTL checker compares all 256 data bits, PC, LINK, all argument windows, write ports and HALT each edge. Digital independently checks RAM, PC and LINK against that reference. Synthesized-netlist checks use observable PC/HALT/write ports and reconstructed memory; they do not claim access to every internal synthesized register. A deliberately looping workload checks PC wraparound for four edges; all other program scenarios halt and are clocked three more times to check stability.

## Timing limits and warnings

An initial 10 ns (100 MHz) routing trial missed setup by **0.952 ns**; hold slack was positive. This was retained as a failed timing trial, not reported as passing. The final 20 ns run passed. These two trials do not establish maximum operating frequency or a speedup against the older four-cycle design.

The target is an installed Artix-7 device used for a board-independent out-of-context build. Host I/O budgets are provisionally 20% of the requested clock period. They are not measurements of a physical board interface. Routing DRC reported two warnings: unspecified configuration voltage (`CFGBVS-1`), which needs the eventual board specification, and output-only nets with no internal routable loads (`RTSTAT-10`), consistent with the OOC boundary. No DRC errors were reported. No bitstream was generated.

The initial recovered draft held PC on reserved opcodes; Digital advances it. The port now matches Digital for these words. The source schematics remain intact. The runner creates portable test-specific Digital copies, selecting absolute paths to generated program images rather than relying on a developer-specific path or Digital's limited relative-path handling.

The FPGA reset behavior is explicitly documented: reset inhibits data writes and clears control, preserving RAM. This is an intentional difference from Digital's PC-only button. It is tested separately, not silently counted as exact reset equivalence.

## Evidence locations

Generated evidence is ignored by Git and remains available locally:

- `build/verification/summary.txt`, scenario logs, expected vectors and Digital traces.
- `build/xsim/test_01.log` and `test_02.log`.
- `build/netlist_sim/` for the five synthesized-netlist test logs.
- `build/vivado/xc7a12ticsg325-1L/20ns/` for timing, utilization, DRC, checkpoints and the synthesized functional netlist.
- `build/vivado/xc7a12ticsg325-1L/10ns/` for the initial failed timing trial.

## Remaining work

- Select the actual FPGA board and its clock; add reset synchronization, any serial/host bridge, pin locations and I/O voltages, then program and test it physically.
- Run the committed GitHub Actions workflow after publishing; hosted CI is unverified until then. Local cross-checks passed.
- Confirm the club's current process, interfaces, area/pin budgets and deadline. Keep restricted foundry material outside this public repository.
- An ASIC version needs an approved power-up/reset/memory implementation and its own synthesis, gate-level verification, physical design and signoff. FPGA initialization and FPGA netlist simulation do not complete those steps.

The public FPGA-port implementation is ready for review. Physical hardware operation and ASIC tapeout readiness remain unverified.
