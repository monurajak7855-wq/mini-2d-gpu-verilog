# Interview Questions and Answers (Mini 2D GPU)

## Architecture
**1. Describe your project in one minute.**
A 2D GPU in Verilog-2001 that accepts clear, rectangle, line and triangle commands, rasterises them into a block-RAM framebuffer and shows it on a 640x480 VGA monitor. An FSM controls three drawing engines that produce one pixel per clock.

**2. Is this a real GPU?**
It is a fixed-function 2D rasteriser. It has no programmable shader cores, parallel threads or 3D pipeline.

**3. What is rasterisation?**
Converting geometry (vertices) into the set of pixels that represent it.

**4. Why modular design?**
Each block can be designed, verified and replaced alone. All engines share the same start/done/pix_valid interface, so adding a circle engine needs little change.

**5. What is the throughput?**
One pixel per clock, 100 Mpixel/s peak at 100 MHz. A 320x240 clear takes 76803 clocks, about 0.77 ms. Triangles are slower per visible pixel because the whole bounding box is scanned.

## RTL and Verilog
**6. Blocking vs non-blocking assignment?**
`=` updates immediately and is used in combinational blocks. `<=` updates at the end of the time step and is used in clocked blocks, which avoids race conditions.

**7. How is a latch inferred, and how did you avoid it?**
A combinational block that does not assign a signal on every path. I assign defaults first and give every `case` a `default`.

**8. What causes a multiple-driver error?**
The same signal assigned from two always blocks or two outputs. In this design each signal has one driver.

**9. Which FSM style did you use?**
State registered in one clocked block, mostly registered outputs, a few decoded from state with `assign`.

**10. Moore or Mealy?**
The controller's busy and done depend only on state (and a stored flag), so they are Moore. cmd_ready is also gated by rst_n.

**11. Synchronous or asynchronous reset?**
Synchronous active-low. It is timed like any other signal and maps well to Xilinx flip-flops. It needs a running clock.

**12. Why synchronise the reset button?**
It is asynchronous to the clock. Releasing it near an edge can cause metastability or different flops leaving reset in different cycles. Two flip-flops reduce that risk.

**13. Why a clock enable instead of a divided clock?**
A clock made in logic uses general routing, adds skew and creates a second domain. An enable keeps one clock tree and simple timing.

**14. What does `signed` change?**
Comparisons, arithmetic shift and sign extension. If any operand in an expression is unsigned, the whole expression is unsigned.

**15. What is `$signed({2'b00, x0})` style zero extension for?**
It turns an unsigned coordinate into a positive signed number so differences can be negative.

## Algorithms
**16. Explain Bresenham's algorithm.**
It steps along a line keeping an integer error term that tracks distance from the ideal line. The sign and size of `2*err` decide whether to step in x, y or both. It needs only add, subtract, compare and shift.

**17. How do you handle all octants?**
Use absolute dx and dy and store the step direction separately.

**18. How many pixels does a line have?**
max(|dx|, |dy|) + 1.

**19. How does the triangle rasteriser work?**
For each edge, E = (bx-ax)(py-ay) - (by-ay)(px-ax). The sign tells which side of the edge P is on. P is inside if all three signs agree.

**20. Why no multipliers while scanning?**
E is linear. One step in x subtracts (by-ay); one step in y adds (bx-ax). So only setup needs multiplication.

**21. How wide must the edge value be?**
Differences of 10-bit coordinates need 11 bits signed, products 22, and their difference 23. I use 24.

**22. How would you make triangle drawing faster?**
Stop a row once you leave the triangle, test tiles instead of pixels, or evaluate several pixels in parallel with a wider memory.

## Memory and video
**23. How much memory does 640x480 RGB888 need?**
640 x 480 x 24 = 7,372,800 bits.

**24. How does Vivado infer block RAM?**
A memory array with synchronous read and write and no reset of the contents. `ram_style = "block"` states the intent.

**25. Why dual-port?**
Drawing writes while the display reads, without arbitration.

**26. What if both ports use the same address in one cycle?**
The read data can be old or undefined depending on the RAM mode. Here the worst case is one wrong pixel for one frame.

**27. What is screen tearing and how do you fix it?**
The display shows a partly updated frame. Use two buffers and swap during vertical blanking.

**28. Give the 640x480 timing.**
Horizontal: 640 visible, 16 front porch, 96 sync, 48 back porch = 800. Vertical: 480, 10, 2, 33 = 525. Both syncs are negative polarity.

**29. Calculate the refresh rate.**
25 MHz / (800 x 525) = 59.52 Hz.

**30. Why register RGB and sync together?**
The RAM read takes time. Delaying both by the same amount keeps the picture aligned and gives glitch-free outputs.

## Timing and FPGA
**31. What are setup and hold time?**
Data must be stable for the setup time before the clock edge and the hold time after it.

**32. What is slack?**
Required time minus arrival time. Negative slack means a timing violation.

**33. How do you fix a setup violation?**
Pipeline, reduce logic levels, use dedicated DSP or carry resources, or lower the clock frequency.

**34. Does lowering the frequency fix hold violations?**
No. Hold is checked at the same clock edge and depends on path delay and skew.

**35. Latency vs throughput in pipelining?**
A pipeline register adds a cycle of latency but can raise clock frequency and so throughput.

**36. What are LUT, FF, DSP48 and BRAM?**
LUT: small truth table for logic. FF: one stored bit. DSP48: hard multiplier-adder. BRAM: dedicated RAM block.

**37. FPGA vs ASIC: what would change?**
BRAM becomes a generated SRAM macro, multipliers are synthesised standard cells, and you add scan insertion, clock tree synthesis and physical design.

## Verification
**38. How did you verify the design?**
Self-checking testbenches per module, a reference model for triangles, geometric properties for lines (no gaps, within half a pixel), random tests and a full-frame VGA comparison.

**39. Why drive inputs on the negative edge?**
It avoids a race with flip-flops that sample on the positive edge.

**40. What would you add to verification?**
Code and functional coverage, assertions, random back-to-back commands, reset during drawing and large-coordinate triangles.

*Tip: run each testbench, look at the waveforms and change something yourself before the interview. Interviewers quickly ask "why" about your own code.*
