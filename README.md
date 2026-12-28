# Design and Implementation of a Mini 2D GPU Architecture Using Verilog HDL

## 1. Architecture
A host sends one drawing command (opcode, up to 3 vertices, RGB888 colour). The GPU turns it into pixels, stores them in a framebuffer, and a VGA controller reads the framebuffer continuously and shows it on a monitor.

There are two independent paths that meet only in the dual-port framebuffer:
- **Draw path (write):** command_controller → drawing engine → pixel_generator → framebuffer
- **Display path (read):** vga_controller → address → framebuffer → RGB registers

## 2. Block diagram
```
 cmd_valid/ready, opcode, x0..y2, color
                |
      +---------v----------+   start_rect/line/tri
      | command_controller |-------------+----------------+
      |       (FSM)        |<--- done ---|                |
      +---------+----------+             |                |
                |             +----------v--+  +----------v--+  +-------------+
                |             | rectangle_  |  | line_drawer |  | triangle_   |
                |             | drawer      |  | (Bresenham) |  | rasterizer  |
                |             | [ALU x4]    |  | [ALU x2]    |  | (edge fn)   |
                |             +------+------+  +------+------+  +------+------+
                |   color            | pix_valid, x, y|                |
                |             +------v----------------v----------------v------+
                +------------>| pixel_generator: mux, clip, addr = y*W + x    |
                              +----------------------+------------------------+
                                                     | we, waddr, wdata[23:0]
                              +----------------------v------------------------+
                              | framebuffer (dual-port block RAM)             |
                              +----------^-----------------------+------------+
                                   raddr |                       | rdata
                              +----------+--------+     +--------v-----------+
                              | vga_controller    |---->| output registers   |--> HSYNC VSYNC R G B
                              | 800 x 525 counters|     +--------------------+
                              +-------------------+
```

## 3. Folder structure
```
mini_gpu/
  rtl/          graphics_alu.v  framebuffer.v  rectangle_drawer.v  line_drawer.v
                triangle_rasterizer.v  pixel_generator.v  command_controller.v
                vga_controller.v  gpu_top.v  fpga_top.v
  tb/           one <module>_tb.v per module, plus gpu_tb.v
  constraints/  nexys_a7_100t.xdc
  scripts/      create_project.tcl
  docs/         INTERVIEW_QA.md
  README.md
```
Hierarchy: `fpga_top → gpu_top → {command_controller, rectangle_drawer → graphics_alu, line_drawer → graphics_alu, triangle_rasterizer, pixel_generator, framebuffer, vga_controller}`

`fpga_top` is an extra module. `gpu_top` has about 130 port bits, too many to wire to board pins, so the wrapper feeds it a fixed demo scene.

## 4. Specifications
**Clock and reset.** One clock, `clk` = 100 MHz. The pixel rate is made with a clock *enable* every 4th cycle, not a divided clock. 25.000 MHz is used instead of the nominal 25.175 MHz, giving a 31.25 kHz line rate and 59.52 Hz frame rate, which monitors normally accept. `rst_n` is active low and synchronous; `fpga_top` synchronises the button with two flip-flops.

**Resolution and memory.** VGA output is always 640x480. A full 640x480 RGB888 framebuffer needs 7.4 Mbit, more than an Artix-7 35T (1.8 Mbit) or 100T (4.86 Mbit) has. So `SCALE_SHIFT` selects the framebuffer size:

| SCALE_SHIFT | Framebuffer | Data | Suits |
|---|---|---|---|
| 0 | 640x480 | 7.4 Mbit | XC7A200T |
| 1 (default) | 320x240, pixels doubled | 1.84 Mbit | XC7A100T |
| 2 | 160x120, pixels x4 | 0.46 Mbit | XC7A35T |

Command coordinates are **framebuffer** coordinates (0..319, 0..239 by default). gpu_tb is written for the default.

**Commands.** Accepted on a clock edge where `cmd_valid && cmd_ready`.

| Opcode | Command | Uses |
|---|---|---|
| 0 | NOP | nothing |
| 1 | CLEAR | color |
| 2 | RECT (filled) | (x0,y0), (x1,y1), color |
| 3 | LINE | (x0,y0), (x1,y1), color |
| 4 | TRIANGLE (filled) | three vertices, color |
| 5-7 | illegal | raises cmd_error |

`cmd_done` pulses for one clock at the end of every command.

## 5. Add the files to Vivado
**Quick way:** open Vivado, then in the Tcl Console:
```
cd C:/your/path/mini_gpu
source scripts/create_project.tcl
```
**GUI way:**
1. Create Project → RTL Project → part `xc7a100tcsg324-1`.
2. Add Sources → *Add or create design sources* → all files in `rtl/`.
3. Add Sources → *Add or create simulation sources* → all files in `tb/`.
4. Add Sources → *Add or create constraints* → the `.xdc` file.
5. Set `fpga_top` as design top and `gpu_tb` as simulation top (right-click → Set as Top).

To paste by hand instead: Add Sources → Create File, use the exact file name, choose Verilog, skip the port dialog, delete the template and paste. ALL_CODE.md has every file.

## 6. Behavioural simulation
1. Right-click the testbench under Simulation Sources → Set as Top.
2. Flow Navigator → Run Simulation → Run Behavioral Simulation.
3. Press **Run All** (F3). The default run of 1000 ns is too short.
4. Read PASS/FAIL in the Tcl Console.

`gpu_tb` simulates about 35 ms and can take a few minutes. It writes `gpu_frame.ppm` in `vivado_project/mini_gpu.sim/sim_1/behav/xsim/` (open with GIMP or IrfanView). Expected picture: dark blue background, red rectangle top left, green triangle right of centre, white diagonal line, small cyan block bottom right.

## 7. Tests and expected output
Each testbench ends with `<name>: PASS`. The numbers below come from running them in Icarus Verilog.

| Testbench | What is tested | Expected |
|---|---|---|
| graphics_alu_tb | 8 operations, signed values, zero/negative flags | 9 "ok" lines |
| framebuffer_tb | write/read all 16 words, 1-clock latency, we=0 does not write | PASS |
| rectangle_drawer_tb | normal, swapped corners, 1 pixel, origin, max coordinates, raster order | 8, 8, 1, 200, 8 pixels |
| line_drawer_tb | 8 octants, horizontal, vertical, diagonal, point, longest, 100 random; no gaps, within half a pixel of ideal | pixels = max(dx,dy)+1 |
| triangle_rasterizer_tb | both windings, point, collinear, 30 random, against a multiply-based reference model | counts match; first case is 15 |
| pixel_generator_tb | address maths, clipping in X and Y, idle | (5,2) → 645; (319,239) → 76799; (320,0) → we=0 |
| command_controller_tb | every opcode, start pulse, waiting for done, CLEAR coordinates, illegal opcode | error=1 only for opcode 7 |
| vga_controller_tb | one full frame | 307200 active, 525 hsync, 50400 hsync-low, 1600 vsync-low clocks |
| review_tb | reset handshake, back-to-back commands, reset mid-draw, top-level sync timing, blanking | 10 "ok" lines |
| fpga_top_tb | demo scene at power-up and after pressing reset | PASS |
| gpu_tb | 5 commands, 10 pixel checks, all 307200 VGA pixels against the framebuffer | command times 76803, 8003, 19487, 323, 36384 clocks |

Where command times come from: pixels scanned + 3 (+6 for triangles, which have a setup stage). The triangle scans its whole bounding box, 161 x 121 = 19481.

## 8. Waveforms
In the Scope window pick `dut` or a sub-instance, drag signals into the wave window, then restart and Run All. Set coordinate radix to Unsigned Decimal, edge values (e0,e1,e2) to Signed Decimal, colours to Hex.

| Look at | Expected behaviour |
|---|---|
| `u_ctrl/state` | 0 IDLE → 1 DECODE → 2 WAIT → 3 DONE → 0 |
| `u_ctrl/start_rect` | one-clock pulse in the first WAIT cycle |
| `u_rect/cx, cy` | cx sweeps left to right, then cy increments |
| `u_line/x, y, err` | major axis steps every clock, minor axis sometimes |
| `u_tri/state` | 1, 2, 3 (setup), then 4 while scanning; pix_valid high only inside |
| `fb_we` | follows pix_valid one clock later; low for clipped pixels |
| `vga_pix_en` | high 1 clock in 4 |
| `vga_hsync` | low 3.84 us, period 32 us |
| `vga_vsync` | low 64 us, period 16.8 ms |

`X` (red) on RGB before CLEAR is normal: RAM contents are unknown until written.

## 9. Synthesis and implementation
1. Check that `fpga_top` is the design top.
2. Run Synthesis → Open Synthesized Design → Report Utilization and Report Timing Summary.
3. Check the Messages tab: there should be no "inferring latch" or "multiple driven" messages. Unused-bit warnings (upper address bits) are expected.
4. Run Implementation → Generate Bitstream → Hardware Manager → Program Device.
5. On the board, the demo scene appears on a VGA monitor and LED0 lights.

## 10. Resource utilisation
Estimate from **Yosys** (not Vivado) for `fpga_top`, default settings. Vivado's numbers will differ.

| Resource | Estimate | XC7A100T has |
|---|---|---|
| LUTs | about 1100 | 63400 |
| Flip-flops | about 560 | 126800 |
| DSP48E1 | 8 | 240 |
| BRAM36 | 57 | 135 |

Block RAM dominates. Storing 8-bit RGB332 and expanding to RGB888 at the output would cut it to about a third, at the cost of colour depth. The triangle engine uses 6 multipliers; sharing one over 6 setup cycles would save DSPs.

## 11. Timing analysis
The constraint is a 10 ns clock. **Timing has not been verified in Vivado**, so read your own report: WNS (worst negative slack) and WHS must both be >= 0. Fmax is roughly 1000 / (10 - WNS) MHz.

Paths to watch:
- `pixel_generator`: engine register → mux → y*FB_W + x → register. If it fails, add a pipeline register after the mux (then delay the colour and done path to match).
- `line_drawer`: err → compare → add/subtract → err.
- Framebuffer read data through the BRAM output multiplexer to the RGB registers.

Already done for timing: triangle setup is split into 3 stages, scanning uses only adders, and the video read address is registered.

## 12. Common errors and debugging
| Module | Symptom | Cause and fix |
|---|---|---|
| graphics_alu | negative numbers compare as large | an operand is not declared signed; a part-select is always unsigned |
| framebuffer | Vivado uses LUT RAM or flip-flops | adding reset to the array or an asynchronous read breaks BRAM inference |
| rectangle_drawer | one row or column missing | `<` used where the end is inclusive |
| line_drawer | loop never ends | err too narrow or unsigned; check `u_line/err` |
| triangle_rasterizer | nothing drawn | edge values lost their sign; view as Signed Decimal |
| pixel_generator | shapes wrap to the next line | clipping removed, or FB_W differs from the framebuffer |
| command_controller | second command ignored | valid dropped before ready was high |
| vga_controller | monitor says "out of range" | board clock is not 100 MHz (pixel divider is fixed at 4) |
| gpu_top | picture shifted by a pixel | syncs and colour not delayed equally |
| fpga_top | all black on board | reset held, wrong XDC pins, or monitor on the wrong input |
| Testbenches | simulation "stops" early | press Run All |

## 13. Limitations and possible extensions
Single framebuffer (drawing while displaying can tear); no negative coordinates; pixels on an edge shared by two triangles are drawn twice (no top-left rule); no blending, depth buffer or textures. Good next steps: double buffering swapped at vsync, a command FIFO, a UART command interface, circle drawing.

## 14. Verification status
Checked with Icarus Verilog and Verilator (11 testbenches; see docs/REVIEW_REPORT.md), Yosys synthesis for Xilinx 7-series (no latches, 0 problems from `check`). **Not run in Vivado, XSim or on a board.** If Vivado reports an error or a warning you do not understand, copy the exact message.
