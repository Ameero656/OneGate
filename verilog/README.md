# OneGate FPGA port

This port follows the Digital single-cycle hierarchy at `c1cc9be`. It uses SystemVerilog (`.sv`) supported by Icarus and Vivado. The working files are `onegate_alu.sv`, `onegate_core.sv`, and `onegate_fpga.sv`.

## Signal flow and clock behavior

```text
PC -> program_memory[PC] -> decode and translate a, b, dst
                                  |
             +--------------------+--------------------+
             v                    v                    v
         data_bits[a]         data_bits[b]       translated dst
             +--------- NAND ------+                    |
                         +------------------------------+
                         v
              data_bits[dst] written on rising edge
              PC / LINK / argument rows updated on same edge
```

The program memory and two data reads are combinational. All writes and control updates happen on the rising edge. A source equal to the destination reads the old bit and writes the result once. There is no shared tri-state bus. Replacing these reads with synchronous block RAM would change the timing contract and require a new control design.

The instruction fields are `[7:0] a`, `[15:8] b`, `[23:16] dst/target`, and `[26:24] opcode`.

| Opcode | Memory write | Control update |
| --- | --- | --- |
| `000 HALT` | None | Hold PC |
| `001 NAND` | `RAM[dst] = ~(RAM[a] & RAM[b])` | PC + 1 |
| `010 NAND_RET` | Same NAND write | PC = LINK |
| `011 CALL` | None | LINK = PC + 1; PC = target; load argument slots 0–3 |
| `100 ARGS` | None | PC + 1; load slots 4–7 |
| `101`–`111` reserved | None | PC + 1, matching Digital; do not generate these in programs |

PC arithmetic wraps at 256. The eight argument slots each store a four-bit row number. CALL/ARGS load four consecutive nibbles from `[15:0]`, low nibble first. Logical addresses `0x00`–`0xBF` pass through. At `0xC0`–`0xFF`, bits `[5:3]` select the argument slot and `[2:0]` select the bit within that row. The physical address is `{0, row[3:0], bit[2:0]}`. Both reads and the write use this translation. There is one LINK register; nested calls overwrite it and are unsupported by the current assembler.

## Power-up, reset and loading

Data memory is initialized to zero at FPGA configuration, matching Digital's fresh-start memory. The program normally establishes `RAM[1] = 1` with a NAND of `RAM[0]` with itself. Constant addresses are software conventions, not protected hardware cells.

Assert synchronous active-high `reset` for at least one rising edge before execution. It clears PC, LINK and all argument slots and inhibits data writes. It preserves data memory and program memory. This explicitly defined FPGA reset is stronger than the Digital button, which only clears the PC and does not inhibit data writes. Instruction-level comparisons cover execution after initialization; they do not claim identical reset behavior. Re-running programs that depend on zeroed scratch cells requires reconfiguration or a software clear routine.

`onegate_fpga` has a synchronous host-loading interface: hold reset high, present `program_address[7:0]`, `program_data[26:0]`, and `program_write`, and write each word on a rising edge. Writes with reset low are ignored. Deassert reset on a safe clock boundary to execute from PC zero. All inputs must already be synchronous; a physical reset button will need synchronization and usually debouncing in the board wrapper. There is no serial interface yet.

Program memory defaults to HALT in all 256 words. Alternatively set the `PROGRAM_FILE` parameter to a `$readmemh` image. Digital's `v2.0 raw` header is not a `$readmemh` header; convert it first:

```sh
python tools/hex_to_mem.py OneGatePython/test_01.hex build/program.mem
```

Create the output directory first. FPGA power-up initialization is not an ASIC reset implementation. A foundry-specific memory/reset/load interface remains a separate team decision.

## Run verification

From the repo root, with Python 3.10+ and Icarus (`iverilog`, `vvp`) on PATH:

```sh
python -m unittest discover -s tools/tests -v
python tools/run_tests.py
```

For a three-way comparison with the actual Digital simulator, also install a JDK and Digital v0.31:

```sh
python tools/run_tests.py --digital-jar /path/to/Digital.jar --java-home /path/to/jdk
```

Windows can supply `--iverilog-dir C:/path/to/Icarus/bin`. No packages outside Python's standard library are required. All generated files go under `build/verification/` and are ignored by Git. Each scenario has its program image, expected vectors, RTL log, and (when selected) Digital log/trace. A failed invocation returns a nonzero status and leaves its logs for inspection.

To view a tested circuit in Digital, open `build/verification/test_01/Digital/CPU.dig` or the corresponding `test_02` copy after the three-way run. These generated copies point to local program images. The original committed CU retains its developer-specific ROM path; it is not used by the runner. Simply changing that entry to a relative path containing a parent directory does not reliably resolve in Digital v0.31, so the runner resolves full paths in generated copies instead.

The suite contains 61 scenarios: Isaac's two images, source/destination overlap, reserved opcodes, PC wraparound, all argument slots/row values, deterministic randomized leaf calls, and 24 carry-propagating eight-bit additions. The addition programs are verification workloads; they do not implement or claim completion of the team's planned assembler `add8` macro. The RTL checker compares all RAM bits, PC, LINK, windows, writes and HALT at every edge. Digital checks RAM, PC and LINK against the same independent reference. Separate interface tests cover all four ALU inputs, program-file boot, host loading, write protection, and reset during execution.

The GitHub Actions workflow repeats the model, Digital and RTL checks on pushes and pull requests. Its first hosted execution occurs after publishing the branch; local execution does not establish a hosted CI result.

## Vivado

Supply an installed FPGA part. For example, the following uses the provisionally tested Artix-7 part and a 20 ns (50 MHz) period:

```sh
vivado -mode batch -source verilog/vivado/build.tcl -tclargs xc7a12ticsg325-1L 20 route
vivado -mode batch -source verilog/vivado/simulate.tcl -tclargs xc7a12ticsg325-1L
vivado -mode batch -source verilog/vivado/simulate_netlist.tcl -tclargs xc7a12ticsg325-1L build/vivado/xc7a12ticsg325-1L/20ns/synthesized.v
```

Run the Python suite first to generate simulation vectors. Paths in these scripts are resolved from the repo; generated projects/checkpoints and reports stay in `build/`. The build is out of context, without board pins or a bitstream. It applies provisional synchronous-host input/output budgets of 20% of the clock period. Its timing result applies to that device and those constraints, not to an unspecified board or external interface. A missed setup/hold target causes an error after reports are written.

The RTL XSim script runs both supplied images. The synthesized-netlist functional script runs those images plus carry, window and randomized-call cases. Netlist checks compare PC, HALT and every externally observable write; a shadow RAM reconstructs the write stream. Internal LINK/windows/RAM registers are checked directly in RTL/Digital, not by relying on names surviving synthesis. Functional netlist simulation has no routed delay annotation and is not ASIC gate-level signoff.

See `verification-results.md` for measured results and remaining board/tapeout work.
