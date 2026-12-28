# RTL Verification Review: Mini GPU

Tools: Icarus Verilog (simulation), Verilator (second simulator and lint), Yosys (Xilinx 7-series synthesis). **Vivado, XSim and hardware were not used.**

## Defects found and fixed
| # | Severity | Defect | Evidence | Fix (file) |
|---|---|---|---|---|
| D1 | Functional bug | `cmd_ready` was high during reset, so a host could think a command was accepted while it was thrown away | review_tb R1 failed | gate with `rst_n` (command_controller.v) |
| D2 | Latent bug | `CLK_DIV` was a parameter, but 2 shows wrong pixels and values above 4 overflow the 2-bit counter | CLK_DIV=2: gpu_tb failed with 2212 errors | divider fixed at 4 (gpu_top.v) |
| D3 | Simulation | fpga_top stayed unknown (X) if reset was never pressed | index=xxxx after 1000 clocks | initial value on reset synchroniser (fpga_top.v) |
| D4 | Compatibility | testbenches used `cross` and `inside`, reserved in SystemVerilog | Verilator syntax errors | renamed (line and triangle testbenches) |
| D5 | Lint | implicit width extension, 19-bit address into a smaller RAM, blocking assignments in functions | Verilator warnings | explicit widths, computed ADDR_W, functions replaced (gpu_top, framebuffer, pixel_generator, rectangle_drawer, triangle_rasterizer). No behaviour change |
| D6 | Implementation warning | XDC had no configuration voltage | by inspection | CFGBVS and CONFIG_VOLTAGE added |
| D7 | Weak verification | four deliberately planted bugs passed the old testbenches | mutation test | testbenches strengthened |

The Tcl script also now works from any current directory (not tested in Vivado).

## The 12 checks
| Check | Method | Result |
|---|---|---|
| 1 Syntax | compile in Icarus and Verilator; RTL linted as IEEE 1364-2001 | RTL clean; D4 in testbenches |
| 2 Missing modules | `hierarchy -check`, elaboration of every top | none |
| 3 Port connections | Verilator -Wall (missing pins), elaboration | none wrong; unused outputs are deliberately left open |
| 4 Widths | Verilator -Wall; numeric range analysis | D5 fixed; unused upper bits remain (waived) |
| 5 Multiple drivers | Yosys `check -assert` | 0 problems |
| 6 Latches | Yosys synthesis, search for latch cells | 0 latches for SCALE_SHIFT 0, 1, 2 |
| 7 Blocking / non-blocking | script over all 16 always blocks | 0 violations |
| 8 FSMs | code walk plus tests of every opcode, illegal opcode, reset mid-draw, default branches | D1 |
| 9 Memory | full write/read, we=0, clipping, corners, full-frame compare | correct; see limitations |
| 10 VGA timing | exact porch and sync position per pixel; period and width in 100 MHz clocks at gpu_top | correct; D2 |
| 11 Synthesis | Yosys synth_xilinx | builds; BRAM inferred (225 / 57 / 15 RAMB36 for SHIFT 0 / 1 / 2) |
| 12 Vivado simulation | Verilog-2001 constructs only, no SystemVerilog | expected to work, **not confirmed in XSim** |

Range analysis: line error term stays within 13 bits signed (dx, dy <= 1023). Triangle edge values are at most about 2.1 million in magnitude, inside 24 bits signed (8.3 million).

## Test cases
| ID | Testbench | Stimulus | Pass criterion |
|---|---|---|---|
| R1 | review_tb | command offered during reset | cmd_ready = 0 |
| R2 | review_tb | CLEAR then RECT with cmd_valid held | 2 done pulses, exactly 50 rectangle pixels |
| R3 | review_tb | reset 500 clocks into CLEAR | writes stop, controller idle, next CLEAR fills 19200 |
| R4 | review_tb | two full frames | hsync 3200 period / 384 low; vsync 1680000 / 6400 |
| R5 | review_tb | same frames | RGB black in blanking, never X |
| T1 | triangle_rasterizer_tb | three 1024x1024 bounding boxes | every scanned pixel matches the reference |
| L1 | line_drawer_tb | 50 extra random lines, full range | no gaps, correct length, within half a pixel |
| P1 | pixel_generator_tb | different coordinates on each engine input | correct engine selected |
| V1 | vga_controller_tb | one frame | sync and active match exact positions |
| C1 | command_controller_tb | reset, all six coordinates | ready low in reset, coordinates not swapped |
| F1 | fpga_top_tb | no button press, then press | demo scene drawn both times |

## Planted-bug results (new testbenches)
| Planted bug | Caught by |
|---|---|
| line pixels use rectangle X | pixel_generator_tb |
| hsync front porch moved | vga_controller_tb |
| x2/y2 swapped | command_controller_tb |
| triangle edge values cut to 20 bits | triangle_rasterizer_tb |
| D1 put back | review_tb |

## Not covered / known limitations
- No Vivado run, so no timing (WNS) result and no XSim confirmation.
- No code-coverage measurement or formal proof.
- Read and write of the same address in one clock can give one wrong pixel for one frame.
- No double buffering (tearing). Reset during drawing leaves a partial picture.
- The command inputs must be synchronous to `clk`; an external host needs synchronisers or an async FIFO.

## How to run
In Vivado, re-create the project with `source scripts/create_project.tcl`, set a testbench as simulation top, Run All, and expect `<name>: PASS`. review_tb simulates about 34 ms and gpu_tb about 35 ms. In Linux or WSL with Icarus: `sh scripts/run_regression.sh`.
