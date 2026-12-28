# All source files, in dependency order

## rtl/graphics_alu.v
```verilog
`timescale 1ns / 1ps
//------------------------------------------------------------------
// graphics_alu : combinational signed ALU for coordinate maths
//------------------------------------------------------------------
module graphics_alu #(
    parameter W = 12
)(
    input  wire signed [W-1:0] a,
    input  wire signed [W-1:0] b,
    input  wire        [2:0]   op,
    output reg  signed [W-1:0] result,
    output wire                zero,
    output wire                negative
);
    localparam OP_ADD     = 3'd0;
    localparam OP_SUB     = 3'd1;
    localparam OP_ABSDIFF = 3'd2;
    localparam OP_MIN     = 3'd3;
    localparam OP_MAX     = 3'd4;
    localparam OP_AND     = 3'd5;
    localparam OP_OR      = 3'd6;
    localparam OP_XOR     = 3'd7;

    always @(*) begin
        case (op)
            OP_ADD:     result = a + b;
            OP_SUB:     result = a - b;
            OP_ABSDIFF: result = (a > b) ? (a - b) : (b - a);
            OP_MIN:     result = (a < b) ? a : b;
            OP_MAX:     result = (a > b) ? a : b;
            OP_AND:     result = a & b;
            OP_OR:      result = a | b;
            OP_XOR:     result = a ^ b;
            default:    result = {W{1'b0}};
        endcase
    end

    assign zero     = (result == {W{1'b0}});
    assign negative = result[W-1];
endmodule
```

## rtl/framebuffer.v
```verilog
`timescale 1ns / 1ps
//------------------------------------------------------------------
// framebuffer : simple dual-port RAM (1 write port, 1 read port)
// Vivado infers Block RAM from this template.
// RAM contents are NOT reset. Issue a CLEAR command after reset.
//------------------------------------------------------------------
module framebuffer #(
    parameter DATA_W = 24,
    parameter ADDR_W = 17,
    parameter DEPTH  = 76800
)(
    input  wire              clk,
    input  wire              we,
    input  wire [ADDR_W-1:0] waddr,
    input  wire [DATA_W-1:0] wdata,
    input  wire [ADDR_W-1:0] raddr,
    output reg  [DATA_W-1:0] rdata
);
    (* ram_style = "block" *) reg [DATA_W-1:0] mem [0:DEPTH-1];

    always @(posedge clk) begin
        if (we)
            mem[waddr] <= wdata;
        rdata <= mem[raddr];
    end
endmodule
```

## rtl/rectangle_drawer.v
```verilog
`timescale 1ns / 1ps
//------------------------------------------------------------------
// rectangle_drawer : filled rectangle, both corners inclusive
// One pixel per clock. Corners may be given in any order.
//------------------------------------------------------------------
module rectangle_drawer (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       start,
    input  wire [9:0] x0,
    input  wire [9:0] y0,
    input  wire [9:0] x1,
    input  wire [9:0] y1,
    output wire       busy,
    output reg        done,
    output wire       pix_valid,
    output wire [9:0] pix_x,
    output wire [9:0] pix_y
);
    localparam S_IDLE = 1'b0;
    localparam S_DRAW = 1'b1;

    wire signed [10:0] xmin, xmax, ymin, ymax;

    // op 3 = MIN, op 4 = MAX
    graphics_alu #(.W(11)) u_xmin (.a({1'b0, x0}), .b({1'b0, x1}), .op(3'd3),
                                   .result(xmin), .zero(), .negative());
    graphics_alu #(.W(11)) u_xmax (.a({1'b0, x0}), .b({1'b0, x1}), .op(3'd4),
                                   .result(xmax), .zero(), .negative());
    graphics_alu #(.W(11)) u_ymin (.a({1'b0, y0}), .b({1'b0, y1}), .op(3'd3),
                                   .result(ymin), .zero(), .negative());
    graphics_alu #(.W(11)) u_ymax (.a({1'b0, y0}), .b({1'b0, y1}), .op(3'd4),
                                   .result(ymax), .zero(), .negative());

    reg       state;
    reg [9:0] cx, cy, left, right, bottom;

    always @(posedge clk) begin
        if (!rst_n) begin
            state  <= S_IDLE;
            done   <= 1'b0;
            cx     <= 10'd0;
            cy     <= 10'd0;
            left   <= 10'd0;
            right  <= 10'd0;
            bottom <= 10'd0;
        end else begin
            done <= 1'b0;
            case (state)
                S_IDLE: if (start) begin
                    cx     <= xmin[9:0];
                    cy     <= ymin[9:0];
                    left   <= xmin[9:0];
                    right  <= xmax[9:0];
                    bottom <= ymax[9:0];
                    state  <= S_DRAW;
                end
                S_DRAW: begin
                    if (cx == right) begin
                        if (cy == bottom) begin
                            done  <= 1'b1;
                            state <= S_IDLE;
                        end else begin
                            cx <= left;
                            cy <= cy + 10'd1;
                        end
                    end else begin
                        cx <= cx + 10'd1;
                    end
                end
                default: state <= S_IDLE;
            endcase
        end
    end

    assign busy      = (state == S_DRAW);
    assign pix_valid = (state == S_DRAW);
    assign pix_x     = cx;
    assign pix_y     = cy;
endmodule
```

## rtl/line_drawer.v
```verilog
`timescale 1ns / 1ps
//------------------------------------------------------------------
// line_drawer : Bresenham line algorithm, all 8 octants
// Only add / subtract / compare. One pixel per clock.
//------------------------------------------------------------------
module line_drawer (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       start,
    input  wire [9:0] x0,
    input  wire [9:0] y0,
    input  wire [9:0] x1,
    input  wire [9:0] y1,
    output wire       busy,
    output reg        done,
    output wire       pix_valid,
    output wire [9:0] pix_x,
    output wire [9:0] pix_y
);
    localparam S_IDLE = 1'b0;
    localparam S_DRAW = 1'b1;

    wire signed [12:0] abs_dx, abs_dy;

    // op 2 = ABSDIFF
    graphics_alu #(.W(13)) u_dx (.a({3'b000, x1}), .b({3'b000, x0}), .op(3'd2),
                                 .result(abs_dx), .zero(), .negative());
    graphics_alu #(.W(13)) u_dy (.a({3'b000, y1}), .b({3'b000, y0}), .op(3'd2),
                                 .result(abs_dy), .zero(), .negative());

    reg               state;
    reg        [9:0]  x, y, xe, ye;
    reg               x_dec, y_dec;          // step direction
    reg signed [12:0] dx, dy, err;

    wire signed [12:0] e2     = err <<< 1;
    wire               step_x = (e2 >= -dy);
    wire               step_y = (e2 <= dx);
    wire signed [12:0] sub_dy = step_x ? dy : 13'sd0;
    wire signed [12:0] add_dx = step_y ? dx : 13'sd0;
    wire signed [12:0] err_nx = err - sub_dy + add_dx;

    always @(posedge clk) begin
        if (!rst_n) begin
            state <= S_IDLE;
            done  <= 1'b0;
            x     <= 10'd0;
            y     <= 10'd0;
            xe    <= 10'd0;
            ye    <= 10'd0;
            x_dec <= 1'b0;
            y_dec <= 1'b0;
            dx    <= 13'sd0;
            dy    <= 13'sd0;
            err   <= 13'sd0;
        end else begin
            done <= 1'b0;
            case (state)
                S_IDLE: if (start) begin
                    x     <= x0;
                    y     <= y0;
                    xe    <= x1;
                    ye    <= y1;
                    x_dec <= (x1 < x0);
                    y_dec <= (y1 < y0);
                    dx    <= abs_dx;
                    dy    <= abs_dy;
                    err   <= abs_dx - abs_dy;
                    state <= S_DRAW;
                end
                S_DRAW: begin
                    if (x == xe && y == ye) begin
                        done  <= 1'b1;
                        state <= S_IDLE;
                    end else begin
                        err <= err_nx;
                        if (step_x) x <= x_dec ? x - 10'd1 : x + 10'd1;
                        if (step_y) y <= y_dec ? y - 10'd1 : y + 10'd1;
                    end
                end
                default: state <= S_IDLE;
            endcase
        end
    end

    assign busy      = (state == S_DRAW);
    assign pix_valid = (state == S_DRAW);
    assign pix_x     = x;
    assign pix_y     = y;
endmodule
```

## rtl/triangle_rasterizer.v
```verilog
`timescale 1ns / 1ps
//------------------------------------------------------------------
// triangle_rasterizer : filled triangle using edge functions
//   E(P) = (bx-ax)*(py-ay) - (by-ay)*(px-ax)
// A pixel is inside when all three E have the same sign (or zero),
// so both clockwise and anticlockwise vertex order work.
// Multipliers are used only during 3-cycle setup; while scanning,
// E is updated with additions only.
//------------------------------------------------------------------
module triangle_rasterizer (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       start,
    input  wire [9:0] x0,
    input  wire [9:0] y0,
    input  wire [9:0] x1,
    input  wire [9:0] y1,
    input  wire [9:0] x2,
    input  wire [9:0] y2,
    output wire       busy,
    output reg        done,
    output wire       pix_valid,
    output wire [9:0] pix_x,
    output wire [9:0] pix_y
);
    localparam S_IDLE = 3'd0;
    localparam S_DIFF = 3'd1;
    localparam S_MUL  = 3'd2;
    localparam S_SUM  = 3'd3;
    localparam S_DRAW = 3'd4;

    reg [2:0] state;
    reg [9:0] ax, ay, bx, by, qx, qy;              // latched vertices
    reg [9:0] minx, maxx, miny, maxy, cx, cy;      // bounding box / scan

    // Bounding box of the incoming vertices
    wire [9:0] lo_x01 = (x0 < x1) ? x0 : x1;
    wire [9:0] hi_x01 = (x0 > x1) ? x0 : x1;
    wire [9:0] lo_y01 = (y0 < y1) ? y0 : y1;
    wire [9:0] hi_y01 = (y0 > y1) ? y0 : y1;

    wire signed [11:0] sax = {2'b00, ax}, say = {2'b00, ay};
    wire signed [11:0] sbx = {2'b00, bx}, sby = {2'b00, by};
    wire signed [11:0] scx = {2'b00, qx}, scy = {2'b00, qy};
    wire signed [11:0] sminx = {2'b00, minx}, sminy = {2'b00, miny};

    reg signed [11:0] dx0, dy0, dx1, dy1, dx2, dy2;  // edge vectors
    reg signed [11:0] ox0, oy0, ox1, oy1, ox2, oy2;  // start offsets
    reg signed [23:0] p0, q0, p1, q1, p2, q2;        // products
    reg signed [23:0] row0, row1, row2;              // E at row start
    reg signed [23:0] e0, e1, e2;                    // E at current pixel

    // Explicit sign extension of the edge steps to 24 bits
    wire signed [23:0] wdx0 = {{12{dx0[11]}}, dx0};
    wire signed [23:0] wdx1 = {{12{dx1[11]}}, dx1};
    wire signed [23:0] wdx2 = {{12{dx2[11]}}, dx2};
    wire signed [23:0] wdy0 = {{12{dy0[11]}}, dy0};
    wire signed [23:0] wdy1 = {{12{dy1[11]}}, dy1};
    wire signed [23:0] wdy2 = {{12{dy2[11]}}, dy2};

    wire all_pos = (e0 >= 0) && (e1 >= 0) && (e2 >= 0);
    wire all_neg = (e0 <= 0) && (e1 <= 0) && (e2 <= 0);

    always @(posedge clk) begin
        if (!rst_n) begin
            state <= S_IDLE;
            done  <= 1'b0;
            ax <= 0; ay <= 0; bx <= 0; by <= 0; qx <= 0; qy <= 0;
            minx <= 0; maxx <= 0; miny <= 0; maxy <= 0; cx <= 0; cy <= 0;
        end else begin
            done <= 1'b0;
            case (state)
                S_IDLE: if (start) begin
                    ax <= x0; ay <= y0;
                    bx <= x1; by <= y1;
                    qx <= x2; qy <= y2;
                    minx <= (lo_x01 < x2) ? lo_x01 : x2;
                    maxx <= (hi_x01 > x2) ? hi_x01 : x2;
                    miny <= (lo_y01 < y2) ? lo_y01 : y2;
                    maxy <= (hi_y01 > y2) ? hi_y01 : y2;
                    state <= S_DIFF;
                end
                S_DIFF: state <= S_MUL;
                S_MUL:  state <= S_SUM;
                S_SUM: begin
                    cx    <= minx;
                    cy    <= miny;
                    state <= S_DRAW;
                end
                S_DRAW: begin
                    if (cx == maxx) begin
                        if (cy == maxy) begin
                            done  <= 1'b1;
                            state <= S_IDLE;
                        end else begin
                            cx <= minx;
                            cy <= cy + 10'd1;
                        end
                    end else begin
                        cx <= cx + 10'd1;
                    end
                end
                default: state <= S_IDLE;
            endcase
        end
    end

    // Datapath (no reset needed: always loaded before it is used)
    always @(posedge clk) begin
        if (state == S_DIFF) begin
            dx0 <= sbx - sax;  dy0 <= sby - say;    // edge A->B
            dx1 <= scx - sbx;  dy1 <= scy - sby;    // edge B->C
            dx2 <= sax - scx;  dy2 <= say - scy;    // edge C->A
            ox0 <= sminx - sax;  oy0 <= sminy - say;
            ox1 <= sminx - sbx;  oy1 <= sminy - sby;
            ox2 <= sminx - scx;  oy2 <= sminy - scy;
        end
        if (state == S_MUL) begin
            p0 <= dx0 * oy0;  q0 <= dy0 * ox0;
            p1 <= dx1 * oy1;  q1 <= dy1 * ox1;
            p2 <= dx2 * oy2;  q2 <= dy2 * ox2;
        end
        if (state == S_SUM) begin
            row0 <= p0 - q0;  e0 <= p0 - q0;
            row1 <= p1 - q1;  e1 <= p1 - q1;
            row2 <= p2 - q2;  e2 <= p2 - q2;
        end
        if (state == S_DRAW) begin
            if (cx == maxx) begin                   // next row
                row0 <= row0 + wdx0;  e0 <= row0 + wdx0;
                row1 <= row1 + wdx1;  e1 <= row1 + wdx1;
                row2 <= row2 + wdx2;  e2 <= row2 + wdx2;
            end else begin                          // next column
                e0 <= e0 - wdy0;
                e1 <= e1 - wdy1;
                e2 <= e2 - wdy2;
            end
        end
    end

    assign busy      = (state != S_IDLE);
    assign pix_valid = (state == S_DRAW) && (all_pos || all_neg);
    assign pix_x     = cx;
    assign pix_y     = cy;
endmodule
```

## rtl/pixel_generator.v
```verilog
`timescale 1ns / 1ps
//------------------------------------------------------------------
// pixel_generator : selects the active drawing engine, clips the
// pixel to the screen, attaches the RGB888 colour and produces the
// framebuffer write (1 clock latency).
//------------------------------------------------------------------
module pixel_generator #(
    parameter FB_W   = 320,
    parameter FB_H   = 240,
    parameter ADDR_W = 19
)(
    input  wire              clk,
    input  wire              rst_n,
    input  wire [23:0]       color,
    input  wire              rect_valid,
    input  wire [9:0]        rect_x,
    input  wire [9:0]        rect_y,
    input  wire              line_valid,
    input  wire [9:0]        line_x,
    input  wire [9:0]        line_y,
    input  wire              tri_valid,
    input  wire [9:0]        tri_x,
    input  wire [9:0]        tri_y,
    output reg               fb_we,
    output reg  [ADDR_W-1:0] fb_addr,
    output reg  [23:0]       fb_wdata
);
    reg       sel_valid;
    reg [9:0] sel_x, sel_y;

    // The controller runs only one engine at a time
    always @(*) begin
        sel_valid = 1'b0;
        sel_x     = 10'd0;
        sel_y     = 10'd0;
        if (rect_valid) begin
            sel_valid = 1'b1; sel_x = rect_x; sel_y = rect_y;
        end else if (line_valid) begin
            sel_valid = 1'b1; sel_x = line_x; sel_y = line_y;
        end else if (tri_valid) begin
            sel_valid = 1'b1; sel_x = tri_x;  sel_y = tri_y;
        end
    end

    wire        on_screen = ({22'd0, sel_x} < FB_W) && ({22'd0, sel_y} < FB_H);
    wire [31:0] address   = sel_y * FB_W + {22'd0, sel_x};

    always @(posedge clk) begin
        if (!rst_n) begin
            fb_we    <= 1'b0;
            fb_addr  <= {ADDR_W{1'b0}};
            fb_wdata <= 24'h000000;
        end else begin
            fb_we    <= sel_valid && on_screen;
            fb_addr  <= address[ADDR_W-1:0];
            fb_wdata <= color;
        end
    end
endmodule
```

## rtl/command_controller.v
```verilog
`timescale 1ns / 1ps
//------------------------------------------------------------------
// command_controller : FSM that accepts one command, starts the
// required drawing engine and waits for it to finish.
// Handshake: command is accepted when cmd_valid && cmd_ready.
// Opcodes: 0 NOP, 1 CLEAR, 2 RECT, 3 LINE, 4 TRIANGLE, 5-7 error
//------------------------------------------------------------------
module command_controller #(
    parameter FB_W = 320,
    parameter FB_H = 240
)(
    input  wire        clk,
    input  wire        rst_n,
    input  wire        cmd_valid,
    output wire        cmd_ready,
    input  wire [2:0]  cmd_opcode,
    input  wire [9:0]  cmd_x0,
    input  wire [9:0]  cmd_y0,
    input  wire [9:0]  cmd_x1,
    input  wire [9:0]  cmd_y1,
    input  wire [9:0]  cmd_x2,
    input  wire [9:0]  cmd_y2,
    input  wire [23:0] cmd_color,
    output reg         start_rect,
    output reg         start_line,
    output reg         start_tri,
    input  wire        rect_done,
    input  wire        line_done,
    input  wire        tri_done,
    output reg  [9:0]  x0,
    output reg  [9:0]  y0,
    output reg  [9:0]  x1,
    output reg  [9:0]  y1,
    output reg  [9:0]  x2,
    output reg  [9:0]  y2,
    output reg  [23:0] color,
    output wire        busy,
    output wire        cmd_done,
    output wire        cmd_error
);
    localparam OP_NOP   = 3'd0;
    localparam OP_CLEAR = 3'd1;
    localparam OP_RECT  = 3'd2;
    localparam OP_LINE  = 3'd3;
    localparam OP_TRI   = 3'd4;

    localparam S_IDLE   = 2'd0;
    localparam S_DECODE = 2'd1;
    localparam S_WAIT   = 2'd2;
    localparam S_DONE   = 2'd3;

    localparam [9:0] LAST_X = FB_W - 1;
    localparam [9:0] LAST_Y = FB_H - 1;

    reg [1:0] state;
    reg [2:0] opcode;
    reg       error_flag;

    always @(posedge clk) begin
        if (!rst_n) begin
            state      <= S_IDLE;
            opcode     <= OP_NOP;
            error_flag <= 1'b0;
            start_rect <= 1'b0;
            start_line <= 1'b0;
            start_tri  <= 1'b0;
            x0 <= 0; y0 <= 0; x1 <= 0; y1 <= 0; x2 <= 0; y2 <= 0;
            color      <= 24'h000000;
        end else begin
            start_rect <= 1'b0;
            start_line <= 1'b0;
            start_tri  <= 1'b0;
            case (state)
                S_IDLE: if (cmd_valid) begin
                    opcode     <= cmd_opcode;
                    error_flag <= 1'b0;
                    x0 <= cmd_x0; y0 <= cmd_y0;
                    x1 <= cmd_x1; y1 <= cmd_y1;
                    x2 <= cmd_x2; y2 <= cmd_y2;
                    color <= cmd_color;
                    state <= S_DECODE;
                end
                S_DECODE: begin
                    case (opcode)
                        OP_NOP: state <= S_DONE;
                        OP_CLEAR: begin          // full-screen rectangle
                            x0 <= 10'd0;  y0 <= 10'd0;
                            x1 <= LAST_X; y1 <= LAST_Y;
                            start_rect <= 1'b1;
                            state      <= S_WAIT;
                        end
                        OP_RECT: begin start_rect <= 1'b1; state <= S_WAIT; end
                        OP_LINE: begin start_line <= 1'b1; state <= S_WAIT; end
                        OP_TRI:  begin start_tri  <= 1'b1; state <= S_WAIT; end
                        default: begin error_flag <= 1'b1; state <= S_DONE; end
                    endcase
                end
                S_WAIT: if (rect_done || line_done || tri_done)
                    state <= S_DONE;
                S_DONE: state <= S_IDLE;
                default: state <= S_IDLE;
            endcase
        end
    end

    // Low during reset, so a command can never be "accepted" and lost
    assign cmd_ready = rst_n && (state == S_IDLE);
    assign busy      = (state != S_IDLE);
    assign cmd_done  = (state == S_DONE);
    assign cmd_error = (state == S_DONE) && error_flag;
endmodule
```

## rtl/vga_controller.v
```verilog
`timescale 1ns / 1ps
//------------------------------------------------------------------
// vga_controller : 640x480 @ 60 Hz timing (800 x 525 total)
// Counters advance only when pix_en = 1 (25 MHz pixel rate).
// HSYNC and VSYNC are active low.
//------------------------------------------------------------------
module vga_controller #(
    parameter H_ACTIVE = 640,
    parameter H_FRONT  = 16,
    parameter H_SYNC   = 96,
    parameter H_BACK   = 48,
    parameter V_ACTIVE = 480,
    parameter V_FRONT  = 10,
    parameter V_SYNC   = 2,
    parameter V_BACK   = 33
)(
    input  wire       clk,
    input  wire       rst_n,
    input  wire       pix_en,
    output wire       hsync,
    output wire       vsync,
    output wire       active,
    output wire [9:0] x,
    output wire [9:0] y
);
    localparam H_TOTAL = H_ACTIVE + H_FRONT + H_SYNC + H_BACK;
    localparam V_TOTAL = V_ACTIVE + V_FRONT + V_SYNC + V_BACK;

    reg [9:0] h_cnt, v_cnt;

    always @(posedge clk) begin
        if (!rst_n) begin
            h_cnt <= 10'd0;
            v_cnt <= 10'd0;
        end else if (pix_en) begin
            if (h_cnt == H_TOTAL - 1) begin
                h_cnt <= 10'd0;
                if (v_cnt == V_TOTAL - 1)
                    v_cnt <= 10'd0;
                else
                    v_cnt <= v_cnt + 10'd1;
            end else begin
                h_cnt <= h_cnt + 10'd1;
            end
        end
    end

    assign hsync  = ~((h_cnt >= H_ACTIVE + H_FRONT) &&
                      (h_cnt <  H_ACTIVE + H_FRONT + H_SYNC));
    assign vsync  = ~((v_cnt >= V_ACTIVE + V_FRONT) &&
                      (v_cnt <  V_ACTIVE + V_FRONT + V_SYNC));
    assign active = (h_cnt < H_ACTIVE) && (v_cnt < V_ACTIVE);
    assign x      = h_cnt;
    assign y      = v_cnt;
endmodule
```

## rtl/gpu_top.v
```verilog
`timescale 1ns / 1ps
//------------------------------------------------------------------
// gpu_top : Mini 2D GPU
// clk = 100 MHz. A clock ENABLE (not a divided clock) gives the
// 25 MHz pixel rate, so the whole design has one clock domain.
// SCALE_SHIFT: 0 = 640x480, 1 = 320x240 (default), 2 = 160x120
// framebuffer; the image is always shown at 640x480.
//------------------------------------------------------------------
module gpu_top #(
    parameter SCALE_SHIFT = 1
)(
    input  wire        clk,
    input  wire        rst_n,          // synchronous, active low
    // command interface
    input  wire        cmd_valid,
    output wire        cmd_ready,
    input  wire [2:0]  cmd_opcode,
    input  wire [9:0]  cmd_x0,
    input  wire [9:0]  cmd_y0,
    input  wire [9:0]  cmd_x1,
    input  wire [9:0]  cmd_y1,
    input  wire [9:0]  cmd_x2,
    input  wire [9:0]  cmd_y2,
    input  wire [23:0] cmd_color,
    output wire        busy,
    output wire        cmd_done,
    output wire        cmd_error,
    // video
    output wire        vga_pix_en,
    output reg         vga_hsync,
    output reg         vga_vsync,
    output reg         vga_active,
    output reg  [7:0]  vga_r,
    output reg  [7:0]  vga_g,
    output reg  [7:0]  vga_b
);
    localparam FB_W   = 640 >> SCALE_SHIFT;
    localparam FB_H   = 480 >> SCALE_SHIFT;
    localparam DEPTH  = FB_W * FB_H;
    localparam ADDR_W = clog2(DEPTH);
    // The pixel divider is fixed at 4 (100 MHz -> 25 MHz): other
    // values break the video timing or the RAM read alignment.

    function integer clog2;
        input integer value;
        integer v;
        begin
            v = value - 1;
            for (clog2 = 0; v > 0; clog2 = clog2 + 1)
                v = v >> 1;
        end
    endfunction

    //---------------- pixel clock enable ----------------
    reg [1:0] div_cnt;
    always @(posedge clk) begin
        if (!rst_n)
            div_cnt <= 2'd0;
        else if (div_cnt == 2'd3)
            div_cnt <= 2'd0;
        else
            div_cnt <= div_cnt + 2'd1;
    end
    assign vga_pix_en = (div_cnt == 2'd3);

    //---------------- command controller ----------------
    wire        start_rect, start_line, start_tri;
    wire        rect_done, line_done, tri_done;
    wire [9:0]  x0, y0, x1, y1, x2, y2;
    wire [23:0] color;

    command_controller #(.FB_W(FB_W), .FB_H(FB_H)) u_ctrl (
        .clk(clk), .rst_n(rst_n),
        .cmd_valid(cmd_valid), .cmd_ready(cmd_ready),
        .cmd_opcode(cmd_opcode),
        .cmd_x0(cmd_x0), .cmd_y0(cmd_y0),
        .cmd_x1(cmd_x1), .cmd_y1(cmd_y1),
        .cmd_x2(cmd_x2), .cmd_y2(cmd_y2),
        .cmd_color(cmd_color),
        .start_rect(start_rect), .start_line(start_line),
        .start_tri(start_tri),
        .rect_done(rect_done), .line_done(line_done), .tri_done(tri_done),
        .x0(x0), .y0(y0), .x1(x1), .y1(y1), .x2(x2), .y2(y2),
        .color(color),
        .busy(busy), .cmd_done(cmd_done), .cmd_error(cmd_error)
    );

    //---------------- drawing engines ----------------
    wire       rect_valid, line_valid, tri_valid;
    wire [9:0] rect_x, rect_y, line_x, line_y, tri_x, tri_y;

    rectangle_drawer u_rect (
        .clk(clk), .rst_n(rst_n), .start(start_rect),
        .x0(x0), .y0(y0), .x1(x1), .y1(y1),
        .busy(), .done(rect_done),
        .pix_valid(rect_valid), .pix_x(rect_x), .pix_y(rect_y)
    );

    line_drawer u_line (
        .clk(clk), .rst_n(rst_n), .start(start_line),
        .x0(x0), .y0(y0), .x1(x1), .y1(y1),
        .busy(), .done(line_done),
        .pix_valid(line_valid), .pix_x(line_x), .pix_y(line_y)
    );

    triangle_rasterizer u_tri (
        .clk(clk), .rst_n(rst_n), .start(start_tri),
        .x0(x0), .y0(y0), .x1(x1), .y1(y1), .x2(x2), .y2(y2),
        .busy(), .done(tri_done),
        .pix_valid(tri_valid), .pix_x(tri_x), .pix_y(tri_y)
    );

    //---------------- pixel generator ----------------
    wire              fb_we;
    wire [ADDR_W-1:0] fb_waddr;
    wire [23:0]       fb_wdata;

    pixel_generator #(.FB_W(FB_W), .FB_H(FB_H), .ADDR_W(ADDR_W)) u_pixgen (
        .clk(clk), .rst_n(rst_n), .color(color),
        .rect_valid(rect_valid), .rect_x(rect_x), .rect_y(rect_y),
        .line_valid(line_valid), .line_x(line_x), .line_y(line_y),
        .tri_valid(tri_valid),   .tri_x(tri_x),   .tri_y(tri_y),
        .fb_we(fb_we), .fb_addr(fb_waddr), .fb_wdata(fb_wdata)
    );

    //---------------- VGA timing ----------------
    wire       hs, vs, act;
    wire [9:0] vx, vy;

    vga_controller u_vga (
        .clk(clk), .rst_n(rst_n), .pix_en(vga_pix_en),
        .hsync(hs), .vsync(vs), .active(act), .x(vx), .y(vy)
    );

    //---------------- framebuffer ----------------
    wire [31:0]       scan_addr = ({22'd0, vy} >> SCALE_SHIFT) * FB_W
                                  + ({22'd0, vx} >> SCALE_SHIFT);
    // Registered read address: shortens the timing path. There are
    // CLK_DIV clocks per pixel, so the extra cycle is invisible.
    reg [ADDR_W-1:0] fb_raddr;
    always @(posedge clk) begin
        if (!rst_n)
            fb_raddr <= {ADDR_W{1'b0}};
        else
            fb_raddr <= act ? scan_addr[ADDR_W-1:0] : {ADDR_W{1'b0}};
    end
    wire [23:0]       fb_rdata;

    framebuffer #(.DATA_W(24), .ADDR_W(ADDR_W), .DEPTH(DEPTH)) u_fb (
        .clk(clk),
        .we(fb_we), .waddr(fb_waddr), .wdata(fb_wdata),
        .raddr(fb_raddr), .rdata(fb_rdata)
    );

    // Register colour and syncs together so they stay aligned
    // (all video outputs are delayed by exactly one pixel).
    always @(posedge clk) begin
        if (!rst_n) begin
            vga_hsync  <= 1'b1;
            vga_vsync  <= 1'b1;
            vga_active <= 1'b0;
            vga_r <= 8'h00; vga_g <= 8'h00; vga_b <= 8'h00;
        end else if (vga_pix_en) begin
            vga_hsync  <= hs;
            vga_vsync  <= vs;
            vga_active <= act;
            vga_r <= act ? fb_rdata[23:16] : 8'h00;
            vga_g <= act ? fb_rdata[15:8]  : 8'h00;
            vga_b <= act ? fb_rdata[7:0]   : 8'h00;
        end
    end
endmodule
```

## rtl/fpga_top.v
```verilog
`timescale 1ns / 1ps
//------------------------------------------------------------------
// fpga_top : board wrapper (Digilent Nexys A7-100T)
// gpu_top has too many ports for FPGA pins, so this wrapper feeds it
// a fixed demo scene and drives the 12-bit VGA connector.
// Demo coordinates are written for 640x480 and scaled down.
//------------------------------------------------------------------
module fpga_top #(
    parameter SCALE_SHIFT = 1
)(
    input  wire       clk,          // 100 MHz
    input  wire       cpu_resetn,   // active-low push button
    output wire       vga_hs,
    output wire       vga_vs,
    output wire [3:0] vga_r,
    output wire [3:0] vga_g,
    output wire [3:0] vga_b,
    output reg        led_done
);
    // Reset synchroniser (button is asynchronous to clk)
    (* ASYNC_REG = "TRUE" *) reg [1:0] rst_sync = 2'b00;    // start in reset
    always @(posedge clk)
        rst_sync <= {rst_sync[0], cpu_resetn};
    wire rst_n = rst_sync[1];

    localparam NUM_CMDS = 4'd7;

    reg [3:0]  index;
    reg [2:0]  op;
    reg [9:0]  ax, ay, bx, by, cx, cy;
    reg [23:0] rgb;

    always @(*) begin
        op = 3'd0; rgb = 24'h000000;
        ax = 0; ay = 0; bx = 0; by = 0; cx = 0; cy = 0;
        case (index)
            4'd0: begin op = 3'd1; rgb = 24'h000040; end          // clear
            4'd1: begin op = 3'd2; rgb = 24'hFF0000;              // rectangle
                        ax = 40;  ay = 40;  bx = 238; by = 198; end
            4'd2: begin op = 3'd4; rgb = 24'h00FF00;              // triangle
                        ax = 420; ay = 60;  bx = 580; by = 300;
                        cx = 260; cy = 300; end
            4'd3: begin op = 3'd3; rgb = 24'hFFFFFF;              // line
                        ax = 0;   ay = 0;   bx = 638; by = 478; end
            4'd4: begin op = 3'd3; rgb = 24'hFFFF00;              // line
                        ax = 0;   ay = 478; bx = 638; by = 0;   end
            4'd5: begin op = 3'd2; rgb = 24'h00FFFF;
                        ax = 100; ay = 360; bx = 538; by = 438; end
            4'd6: begin op = 3'd4; rgb = 24'hFF00FF;
                        ax = 60;  ay = 240; bx = 200; by = 320;
                        cx = 40;  cy = 340; end
            default: op = 3'd0;
        endcase
    end

    wire cmd_valid = (index < NUM_CMDS);
    wire cmd_ready;
    wire [7:0] r, g, b;

    always @(posedge clk) begin
        if (!rst_n) begin
            index    <= 4'd0;
            led_done <= 1'b0;
        end else begin
            if (cmd_valid && cmd_ready)
                index <= index + 4'd1;
            if (!cmd_valid && cmd_ready)
                led_done <= 1'b1;
        end
    end

    gpu_top #(.SCALE_SHIFT(SCALE_SHIFT)) u_gpu (
        .clk(clk), .rst_n(rst_n),
        .cmd_valid(cmd_valid), .cmd_ready(cmd_ready), .cmd_opcode(op),
        .cmd_x0(ax >> SCALE_SHIFT), .cmd_y0(ay >> SCALE_SHIFT),
        .cmd_x1(bx >> SCALE_SHIFT), .cmd_y1(by >> SCALE_SHIFT),
        .cmd_x2(cx >> SCALE_SHIFT), .cmd_y2(cy >> SCALE_SHIFT),
        .cmd_color(rgb),
        .busy(), .cmd_done(), .cmd_error(),
        .vga_pix_en(), .vga_hsync(vga_hs), .vga_vsync(vga_vs),
        .vga_active(), .vga_r(r), .vga_g(g), .vga_b(b)
    );

    assign vga_r = r[7:4];
    assign vga_g = g[7:4];
    assign vga_b = b[7:4];
endmodule
```

## tb/graphics_alu_tb.v
```verilog
`timescale 1ns / 1ps
module graphics_alu_tb;
    reg  signed [11:0] a, b;
    reg         [2:0]  op;
    wire signed [11:0] result;
    wire               zero, negative;
    integer errors;

    graphics_alu dut (.a(a), .b(b), .op(op), .result(result),
                      .zero(zero), .negative(negative));

    task check;
        input [2:0] t_op;
        input integer t_a, t_b, expected;
        begin
            op = t_op; a = t_a; b = t_b;
            #10;
            if ($signed(result) !== expected || zero !== (expected == 0)
                || negative !== (expected < 0)) begin
                errors = errors + 1;
                $display("FAIL op=%0d a=%0d b=%0d got=%0d exp=%0d",
                         t_op, t_a, t_b, $signed(result), expected);
            end else
                $display("ok   op=%0d a=%0d b=%0d result=%0d",
                         t_op, t_a, t_b, $signed(result));
        end
    endtask

    initial begin
        errors = 0;
        check(3'd0, 100, 23, 123);      // ADD
        check(3'd1, 10, 25, -15);       // SUB, negative flag
        check(3'd2, 10, 25, 15);        // ABSDIFF
        check(3'd2, 639, 0, 639);
        check(3'd3, -4, 7, -4);         // MIN is signed
        check(3'd4, -4, 7, 7);          // MAX is signed
        check(3'd5, 12, 10, 8);         // AND
        check(3'd6, 12, 10, 14);        // OR
        check(3'd7, 12, 12, 0);         // XOR, zero flag
        if (errors == 0) $display("graphics_alu_tb: PASS");
        else             $display("graphics_alu_tb: FAIL (%0d errors)", errors);
        $finish;
    end
endmodule
```

## tb/framebuffer_tb.v
```verilog
`timescale 1ns / 1ps
module framebuffer_tb;
    reg         clk = 1'b0;
    reg         we;
    reg  [3:0]  waddr, raddr;
    reg  [23:0] wdata;
    wire [23:0] rdata;
    integer i, errors;

    framebuffer #(.DATA_W(24), .ADDR_W(4), .DEPTH(16)) dut (
        .clk(clk), .we(we), .waddr(waddr), .wdata(wdata),
        .raddr(raddr), .rdata(rdata));

    always #5 clk = ~clk;

    initial begin
        errors = 0; we = 0; waddr = 0; raddr = 0; wdata = 0;
        for (i = 0; i < 16; i = i + 1) begin       // write all
            @(negedge clk);
            we = 1; waddr = i; wdata = 24'hA00000 + i;
        end
        @(negedge clk); we = 0;
        for (i = 0; i < 16; i = i + 1) begin       // read all
            raddr = i;
            @(negedge clk);                        // 1 clock latency
            if (rdata !== 24'hA00000 + i) begin
                errors = errors + 1;
                $display("FAIL addr %0d data %h", i, rdata);
            end
        end
        waddr = 3; wdata = 24'h123456; we = 0;     // no write when we=0
        raddr = 3;
        @(negedge clk); @(negedge clk);
        if (rdata !== 24'hA00003) errors = errors + 1;
        if (errors == 0) $display("framebuffer_tb: PASS");
        else             $display("framebuffer_tb: FAIL (%0d errors)", errors);
        $finish;
    end
endmodule
```

## tb/rectangle_drawer_tb.v
```verilog
`timescale 1ns / 1ps
module rectangle_drawer_tb;
    reg        clk = 1'b0, rst_n, start;
    reg  [9:0] x0, y0, x1, y1;
    wire       busy, done, pix_valid;
    wire [9:0] pix_x, pix_y;
    integer errors, count, lo_x, hi_x, lo_y, hi_y;

    rectangle_drawer dut (
        .clk(clk), .rst_n(rst_n), .start(start),
        .x0(x0), .y0(y0), .x1(x1), .y1(y1),
        .busy(busy), .done(done),
        .pix_valid(pix_valid), .pix_x(pix_x), .pix_y(pix_y));

    always #5 clk = ~clk;

    task run;
        input integer ax, ay, bx, by;
        integer expected;
        begin
            lo_x = (ax < bx) ? ax : bx;  hi_x = (ax < bx) ? bx : ax;
            lo_y = (ay < by) ? ay : by;  hi_y = (ay < by) ? by : ay;
            expected = (hi_x - lo_x + 1) * (hi_y - lo_y + 1);
            @(negedge clk);
            x0 = ax; y0 = ay; x1 = bx; y1 = by; start = 1;
            @(negedge clk); start = 0;
            count = 0;
            while (!done) begin
                if (pix_valid) begin
                    // raster order check
                    if (pix_x !== lo_x + count % (hi_x - lo_x + 1) ||
                        pix_y !== lo_y + count / (hi_x - lo_x + 1))
                        errors = errors + 1;
                    count = count + 1;
                end
                @(negedge clk);
            end
            if (count !== expected || busy) errors = errors + 1;
            $display("rect (%0d,%0d)-(%0d,%0d): %0d pixels, expected %0d",
                     ax, ay, bx, by, count, expected);
        end
    endtask

    initial begin
        errors = 0; start = 0; x0 = 0; y0 = 0; x1 = 0; y1 = 0; rst_n = 0;
        repeat (3) @(negedge clk);
        rst_n = 1;
        run(2, 3, 5, 4);            // normal        -> 8
        run(5, 4, 2, 3);            // swapped       -> 8
        run(7, 7, 7, 7);            // single pixel  -> 1
        run(0, 0, 19, 9);           // at origin     -> 200
        run(1020, 1022, 1023, 1023);// max values    -> 8
        if (errors == 0) $display("rectangle_drawer_tb: PASS");
        else $display("rectangle_drawer_tb: FAIL (%0d errors)", errors);
        $finish;
    end

    initial begin #100000; $display("TIMEOUT"); $finish; end
endmodule
```

## tb/line_drawer_tb.v
```verilog
`timescale 1ns / 1ps
module line_drawer_tb;
    reg        clk = 1'b0, rst_n, start;
    reg  [9:0] x0, y0, x1, y1;
    wire       busy, done, pix_valid;
    wire [9:0] pix_x, pix_y;
    integer errors, k;

    line_drawer dut (
        .clk(clk), .rst_n(rst_n), .start(start),
        .x0(x0), .y0(y0), .x1(x1), .y1(y1),
        .busy(busy), .done(done),
        .pix_valid(pix_valid), .pix_x(pix_x), .pix_y(pix_y));

    always #5 clk = ~clk;

    function integer iabs;
        input integer v;
        iabs = (v < 0) ? -v : v;
    endfunction

    task run;
        input integer ax, ay, bx, by;
        integer dx, dy, major, count, px, py, lx, ly, xprod;
        begin
            dx = bx - ax; dy = by - ay;
            major = (iabs(dx) > iabs(dy)) ? iabs(dx) : iabs(dy);
            @(negedge clk);
            x0 = ax; y0 = ay; x1 = bx; y1 = by; start = 1;
            @(negedge clk); start = 0;
            count = 0; lx = ax; ly = ay;
            while (!done) begin
                if (pix_valid) begin
                    px = pix_x; py = pix_y;
                    // first pixel is the start point
                    if (count == 0 && (px != ax || py != ay))
                        errors = errors + 1;
                    // no gaps
                    if (iabs(px - lx) > 1 || iabs(py - ly) > 1)
                        errors = errors + 1;
                    // within half a pixel of the ideal line
                    xprod = dx * (py - ay) - dy * (px - ax);
                    if (2 * iabs(xprod) > major)
                        errors = errors + 1;
                    lx = px; ly = py; count = count + 1;
                end
                @(negedge clk);
            end
            if (count != major + 1 || lx != bx || ly != by)
                errors = errors + 1;
            $display("line (%0d,%0d)->(%0d,%0d): %0d pixels, expected %0d",
                     ax, ay, bx, by, count, major + 1);
        end
    endtask

    initial begin
        errors = 0; start = 0; x0 = 0; y0 = 0; x1 = 0; y1 = 0; rst_n = 0;
        repeat (3) @(negedge clk);
        rst_n = 1;
        // all 8 octants from a centre point
        run(50, 50, 70, 57);  run(50, 50, 57, 70);
        run(50, 50, 43, 70);  run(50, 50, 30, 57);
        run(50, 50, 30, 43);  run(50, 50, 43, 30);
        run(50, 50, 57, 30);  run(50, 50, 70, 43);
        run(10, 10, 20, 10);        // horizontal
        run(10, 10, 10, 20);        // vertical
        run(0, 0, 15, 15);          // diagonal
        run(5, 5, 5, 5);            // single point
        run(0, 0, 1023, 1023);      // largest
        run(1023, 0, 0, 511);
        for (k = 0; k < 100; k = k + 1)
            run({$random} % 100, {$random} % 100,
                {$random} % 100, {$random} % 100);
        for (k = 0; k < 50; k = k + 1)          // full 10-bit range
            run({$random} % 1024, {$random} % 1024,
                {$random} % 1024, {$random} % 1024);
        if (errors == 0) $display("line_drawer_tb: PASS");
        else $display("line_drawer_tb: FAIL (%0d errors)", errors);
        $finish;
    end

    initial begin #5000000; $display("TIMEOUT"); $finish; end
endmodule
```

## tb/triangle_rasterizer_tb.v
```verilog
`timescale 1ns / 1ps
module triangle_rasterizer_tb;
    reg        clk = 1'b0, rst_n, start;
    reg  [9:0] x0, y0, x1, y1, x2, y2;
    wire       busy, done, pix_valid;
    wire [9:0] pix_x, pix_y;
    integer errors, k;

    triangle_rasterizer dut (
        .clk(clk), .rst_n(rst_n), .start(start),
        .x0(x0), .y0(y0), .x1(x1), .y1(y1), .x2(x2), .y2(y2),
        .busy(busy), .done(done),
        .pix_valid(pix_valid), .pix_x(pix_x), .pix_y(pix_y));

    always #5 clk = ~clk;

    // reference model: direct multiplication for every pixel
    function integer edge_fn;
        input integer ax, ay, bx, by, px, py;
        edge_fn = (bx - ax) * (py - ay) - (by - ay) * (px - ax);
    endfunction

    task run;
        input integer ax, ay, bx, by, cx, cy;
        integer count, expected, px, py, a, b, c;
        begin
            expected = 0;
            for (py = 0; py < 64; py = py + 1)
                for (px = 0; px < 64; px = px + 1) begin
                    a = edge_fn(ax, ay, bx, by, px, py);
                    b = edge_fn(bx, by, cx, cy, px, py);
                    c = edge_fn(cx, cy, ax, ay, px, py);
                    if (((a >= 0 && b >= 0 && c >= 0) ||
                         (a <= 0 && b <= 0 && c <= 0)) &&
                        (px >= ax || px >= bx || px >= cx) &&
                        (px <= ax || px <= bx || px <= cx) &&
                        (py >= ay || py >= by || py >= cy) &&
                        (py <= ay || py <= by || py <= cy))
                        expected = expected + 1;
                end
            @(negedge clk);
            x0 = ax; y0 = ay; x1 = bx; y1 = by; x2 = cx; y2 = cy; start = 1;
            @(negedge clk); start = 0;
            count = 0;
            while (!done) begin
                if (pix_valid) begin
                    px = pix_x; py = pix_y;
                    a = edge_fn(ax, ay, bx, by, px, py);
                    b = edge_fn(bx, by, cx, cy, px, py);
                    c = edge_fn(cx, cy, ax, ay, px, py);
                    if (!((a >= 0 && b >= 0 && c >= 0) ||
                          (a <= 0 && b <= 0 && c <= 0)))
                        errors = errors + 1;
                    count = count + 1;
                end
                @(negedge clk);
            end
            if (count != expected) errors = errors + 1;
            $display("tri (%0d,%0d)(%0d,%0d)(%0d,%0d): %0d pixels, expected %0d",
                     ax, ay, bx, by, cx, cy, count, expected);
        end
    endtask

    // large coordinates: check EVERY scanned pixel, is_in and outside
    task run_big;
        input integer ax, ay, bx, by, cx, cy;
        integer a, b, c, scanned, wrong;
        reg is_in;
        begin
            @(negedge clk);
            x0 = ax; y0 = ay; x1 = bx; y1 = by; x2 = cx; y2 = cy; start = 1;
            @(negedge clk); start = 0;
            scanned = 0; wrong = 0;
            while (!done) begin
                if (dut.state == 3'd4) begin
                    a = edge_fn(ax, ay, bx, by, pix_x, pix_y);
                    b = edge_fn(bx, by, cx, cy, pix_x, pix_y);
                    c = edge_fn(cx, cy, ax, ay, pix_x, pix_y);
                    is_in = (a >= 0 && b >= 0 && c >= 0) ||
                             (a <= 0 && b <= 0 && c <= 0);
                    if (pix_valid !== is_in) wrong = wrong + 1;
                    scanned = scanned + 1;
                end
                @(negedge clk);
            end
            if (wrong != 0 || scanned == 0) errors = errors + 1;
            $display("big triangle: %0d scanned, %0d wrong", scanned, wrong);
        end
    endtask

    initial begin
        errors = 0; start = 0; rst_n = 0;
        x0 = 0; y0 = 0; x1 = 0; y1 = 0; x2 = 0; y2 = 0;
        repeat (3) @(negedge clk);
        rst_n = 1;
        run(0, 0, 4, 0, 0, 4);          // right angle -> 15
        run(0, 0, 0, 4, 4, 0);          // reversed winding -> 15
        run(30, 5, 50, 40, 10, 40);     // isosceles
        run(9, 9, 9, 9, 9, 9);          // single point -> 1
        run(2, 2, 10, 10, 20, 20);      // collinear -> line
        for (k = 0; k < 30; k = k + 1)
            run({$random} % 64, {$random} % 64, {$random} % 64,
                {$random} % 64, {$random} % 64, {$random} % 64);
        run_big(0, 0, 1023, 0, 0, 1023);
        run_big(1023, 1023, 0, 1023, 1023, 0);
        run_big(0, 1023, 512, 0, 1023, 1000);
        if (errors == 0) $display("triangle_rasterizer_tb: PASS");
        else $display("triangle_rasterizer_tb: FAIL (%0d errors)", errors);
        $finish;
    end

    initial begin #100000000; $display("TIMEOUT"); $finish; end
endmodule
```

## tb/pixel_generator_tb.v
```verilog
`timescale 1ns / 1ps
module pixel_generator_tb;
    reg         clk = 1'b0, rst_n;
    reg  [23:0] color;
    reg         rv, lv, tv;
    reg  [9:0]  px, py;
    // unused engines carry different, wrong coordinates
    wire [9:0]  rx = rv ? px : 10'd101, ry = rv ? py : 10'd11;
    wire [9:0]  lx = lv ? px : 10'd102, ly = lv ? py : 10'd12;
    wire [9:0]  tx = tv ? px : 10'd103, ty = tv ? py : 10'd13;
    wire        fb_we;
    wire [18:0] fb_addr;
    wire [23:0] fb_wdata;
    integer errors;

    pixel_generator #(.FB_W(320), .FB_H(240), .ADDR_W(19)) dut (
        .clk(clk), .rst_n(rst_n), .color(color),
        .rect_valid(rv), .rect_x(rx), .rect_y(ry),
        .line_valid(lv), .line_x(lx), .line_y(ly),
        .tri_valid(tv),  .tri_x(tx),  .tri_y(ty),
        .fb_we(fb_we), .fb_addr(fb_addr), .fb_wdata(fb_wdata));

    always #5 clk = ~clk;

    task check;
        input [2:0]   valids;          // {rect, line, tri}
        input integer x, y;
        input         exp_we;
        input integer exp_addr;
        begin
            @(negedge clk);
            {rv, lv, tv} = valids; px = x; py = y;
            @(negedge clk);
            if (fb_we !== exp_we ||
                (exp_we && (fb_addr !== exp_addr || fb_wdata !== color))) begin
                errors = errors + 1;
                $display("FAIL (%0d,%0d) we=%b addr=%0d", x, y, fb_we, fb_addr);
            end else
                $display("ok   (%0d,%0d) we=%b addr=%0d", x, y, fb_we, fb_addr);
        end
    endtask

    initial begin
        errors = 0; color = 24'h12AB34; rv = 0; lv = 0; tv = 0;
        px = 0; py = 0; rst_n = 0;
        repeat (3) @(negedge clk);
        rst_n = 1;
        check(3'b100, 0, 0, 1'b1, 0);
        check(3'b010, 5, 2, 1'b1, 645);
        check(3'b001, 319, 239, 1'b1, 76799);
        check(3'b100, 320, 0, 1'b0, 0);      // clipped in X
        check(3'b010, 0, 240, 1'b0, 0);      // clipped in Y
        check(3'b000, 5, 5, 1'b0, 0);        // nothing valid
        if (errors == 0) $display("pixel_generator_tb: PASS");
        else $display("pixel_generator_tb: FAIL (%0d errors)", errors);
        $finish;
    end
endmodule
```

## tb/command_controller_tb.v
```verilog
`timescale 1ns / 1ps
module command_controller_tb;
    reg         clk = 1'b0, rst_n, cmd_valid;
    reg  [2:0]  cmd_opcode;
    reg         rect_done, line_done, tri_done;
    wire        cmd_ready, start_rect, start_line, start_tri;
    wire        busy, cmd_done, cmd_error;
    wire [9:0]  x0, y0, x1, y1, x2, y2;
    wire [23:0] color;
    integer errors;

    command_controller #(.FB_W(320), .FB_H(240)) dut (
        .clk(clk), .rst_n(rst_n),
        .cmd_valid(cmd_valid), .cmd_ready(cmd_ready),
        .cmd_opcode(cmd_opcode),
        .cmd_x0(10'd11), .cmd_y0(10'd12), .cmd_x1(10'd13),
        .cmd_y1(10'd14), .cmd_x2(10'd15), .cmd_y2(10'd16),
        .cmd_color(24'hABCDEF),
        .start_rect(start_rect), .start_line(start_line),
        .start_tri(start_tri),
        .rect_done(rect_done), .line_done(line_done), .tri_done(tri_done),
        .x0(x0), .y0(y0), .x1(x1), .y1(y1), .x2(x2), .y2(y2),
        .color(color), .busy(busy),
        .cmd_done(cmd_done), .cmd_error(cmd_error));

    always #5 clk = ~clk;

    // starts = {rect, line, tri}
    task run;
        input [2:0] opc;
        input [2:0] starts;
        input       exp_err;
        begin
            @(negedge clk);
            if (!cmd_ready) errors = errors + 1;
            cmd_opcode = opc; cmd_valid = 1;
            @(negedge clk); cmd_valid = 0;          // now in DECODE
            if (!busy || cmd_ready) errors = errors + 1;
            @(negedge clk);                         // WAIT or DONE
            if ({start_rect, start_line, start_tri} !== starts)
                errors = errors + 1;
            if (starts != 0) begin
                repeat (5) @(negedge clk);          // engine is "drawing"
                if (!busy || cmd_done) errors = errors + 1;
                {rect_done, line_done, tri_done} = starts;
                @(negedge clk);
                {rect_done, line_done, tri_done} = 3'b000;
            end
            if (!cmd_done || cmd_error !== exp_err) errors = errors + 1;
            $display("opcode %0d: starts=%b error=%b", opc, starts, cmd_error);
        end
    endtask

    initial begin
        errors = 0; cmd_valid = 0; cmd_opcode = 0; rst_n = 0;
        rect_done = 0; line_done = 0; tri_done = 0;
        repeat (3) @(negedge clk);
        if (cmd_ready !== 1'b0) errors = errors + 1;   // in reset
        rst_n = 1;
        run(3'd0, 3'b000, 1'b0);                    // NOP
        run(3'd1, 3'b100, 1'b0);                    // CLEAR
        if (x0 !== 0 || y0 !== 0 || x1 !== 319 || y1 !== 239)
            errors = errors + 1;
        run(3'd2, 3'b100, 1'b0);                    // RECT
        if (x0 !== 11 || y1 !== 14 || color !== 24'hABCDEF)
            errors = errors + 1;
        run(3'd3, 3'b010, 1'b0);                    // LINE
        run(3'd4, 3'b001, 1'b0);                    // TRIANGLE
        if (x0 !== 11 || y0 !== 12 || x1 !== 13 || y1 !== 14 ||
            x2 !== 15 || y2 !== 16)
            errors = errors + 1;
        run(3'd7, 3'b000, 1'b1);                    // illegal opcode
        if (errors == 0) $display("command_controller_tb: PASS");
        else $display("command_controller_tb: FAIL (%0d errors)", errors);
        $finish;
    end

    initial begin #100000; $display("TIMEOUT"); $finish; end
endmodule
```

## tb/vga_controller_tb.v
```verilog
`timescale 1ns / 1ps
module vga_controller_tb;
    reg        clk = 1'b0, rst_n;
    wire       hsync, vsync, active;
    wire [9:0] x, y;
    integer i, errors, n_active, n_hlow, n_vlow, n_hpulse;
    reg        last_hs;

    // pix_en tied high: 1 clock = 1 pixel (faster simulation)
    vga_controller dut (.clk(clk), .rst_n(rst_n), .pix_en(1'b1),
        .hsync(hsync), .vsync(vsync), .active(active), .x(x), .y(y));

    always #20 clk = ~clk;                          // 25 MHz

    initial begin
        errors = 0; n_active = 0; n_hlow = 0; n_vlow = 0; n_hpulse = 0;
        rst_n = 0;
        repeat (3) @(negedge clk);
        rst_n = 1;
        last_hs = 1'b1;
        for (i = 0; i < 800 * 525; i = i + 1) begin  // one frame
            if (x !== i % 800 || y !== i / 800) errors = errors + 1;
            // exact position of the porches and sync pulses
            if (hsync !== !(x >= 656 && x < 752)) errors = errors + 1;
            if (vsync !== !(y >= 490 && y < 492)) errors = errors + 1;
            if (active !== (x < 640 && y < 480))  errors = errors + 1;
            if (active) n_active = n_active + 1;
            if (!hsync) n_hlow = n_hlow + 1;
            if (!vsync) n_vlow = n_vlow + 1;
            if (last_hs && !hsync) n_hpulse = n_hpulse + 1;
            last_hs = hsync;
            @(negedge clk);
        end
        $display("active pixels      = %0d (expected 307200)", n_active);
        $display("hsync pulses       = %0d (expected 525)", n_hpulse);
        $display("hsync low clocks   = %0d (expected 50400)", n_hlow);
        $display("vsync low clocks   = %0d (expected 1600)", n_vlow);
        if (n_active != 307200 || n_hpulse != 525 || n_hlow != 50400 ||
            n_vlow != 1600 || x != 0 || y != 0)
            errors = errors + 1;
        if (errors == 0) $display("vga_controller_tb: PASS");
        else $display("vga_controller_tb: FAIL (%0d errors)", errors);
        $finish;
    end
endmodule
```

## tb/fpga_top_tb.v
```verilog
`timescale 1ns / 1ps
//------------------------------------------------------------------
// fpga_top_tb : board wrapper, with and without pressing reset
//------------------------------------------------------------------
module fpga_top_tb;
    reg        clk = 1'b0, resetn = 1'b1;   // button NOT pressed
    wire       hs, vs, led;
    wire [3:0] r, g, b;
    integer    errors;

    fpga_top #(.SCALE_SHIFT(2)) dut (
        .clk(clk), .cpu_resetn(resetn), .vga_hs(hs), .vga_vs(vs),
        .vga_r(r), .vga_g(g), .vga_b(b), .led_done(led));

    always #5 clk = ~clk;

    task check_demo;
        begin
            wait (led === 1'b1);
            // corner = clear colour, (20,20) = red rectangle
            if (dut.u_gpu.u_fb.mem[1*160 + 100] !== 24'h000040 ||
                dut.u_gpu.u_fb.mem[20*160 + 15] !== 24'hFF0000)
                errors = errors + 1;
            $display("demo scene finished at %0d ns", $time);
        end
    endtask

    initial begin
        errors = 0;
        check_demo;                         // power-up only
        @(negedge clk); resetn = 0;         // press the button
        repeat (10) @(negedge clk);
        if (led !== 1'b0) errors = errors + 1;
        resetn = 1;
        check_demo;                         // runs again
        if (errors == 0) $display("fpga_top_tb: PASS");
        else $display("fpga_top_tb: FAIL (%0d errors)", errors);
        $finish;
    end

    initial begin #20000000; $display("TIMEOUT"); $finish; end
endmodule
```

## tb/gpu_tb.v
```verilog
`timescale 1ns / 1ps
//------------------------------------------------------------------
// gpu_tb : system test (default 320x240 framebuffer)
// 1) draws a scene  2) checks framebuffer pixels
// 3) captures one whole VGA frame, compares it with the framebuffer
//    and saves it as gpu_frame.ppm
// Simulated time is about 35 ms: use "Run All" in Vivado.
//------------------------------------------------------------------
module gpu_tb;
    reg         clk = 1'b0, rst_n, cmd_valid;
    reg  [2:0]  cmd_opcode;
    reg  [9:0]  cmd_x0, cmd_y0, cmd_x1, cmd_y1, cmd_x2, cmd_y2;
    reg  [23:0] cmd_color;
    wire        cmd_ready, busy, cmd_done, cmd_error;
    wire        vga_pix_en, vga_hsync, vga_vsync, vga_active;
    wire [7:0]  vga_r, vga_g, vga_b;

    integer errors, fd, px, py, n;

    gpu_top dut (
        .clk(clk), .rst_n(rst_n),
        .cmd_valid(cmd_valid), .cmd_ready(cmd_ready),
        .cmd_opcode(cmd_opcode),
        .cmd_x0(cmd_x0), .cmd_y0(cmd_y0), .cmd_x1(cmd_x1),
        .cmd_y1(cmd_y1), .cmd_x2(cmd_x2), .cmd_y2(cmd_y2),
        .cmd_color(cmd_color),
        .busy(busy), .cmd_done(cmd_done), .cmd_error(cmd_error),
        .vga_pix_en(vga_pix_en), .vga_hsync(vga_hsync),
        .vga_vsync(vga_vsync), .vga_active(vga_active),
        .vga_r(vga_r), .vga_g(vga_g), .vga_b(vga_b));

    always #5 clk = ~clk;                           // 100 MHz

    task send;
        input [2:0]   opc;
        input integer ax, ay, bx, by, cx, cy;
        input [23:0]  col;
        time t0;
        begin
            @(negedge clk);
            while (!cmd_ready) @(negedge clk);
            cmd_opcode = opc; cmd_color = col;
            cmd_x0 = ax; cmd_y0 = ay; cmd_x1 = bx;
            cmd_y1 = by; cmd_x2 = cx; cmd_y2 = cy;
            cmd_valid = 1; t0 = $time;
            @(negedge clk); cmd_valid = 0;
            @(posedge cmd_done);
            $display("command %0d done in %0d clocks", opc,
                     ($time - t0) / 10);
        end
    endtask

    task expect_pixel;
        input integer x, y;
        input [23:0]  col;
        begin
            if (dut.u_fb.mem[y * 320 + x] !== col) begin
                errors = errors + 1;
                $display("FAIL pixel (%0d,%0d) = %h expected %h",
                         x, y, dut.u_fb.mem[y * 320 + x], col);
            end else
                $display("ok   pixel (%0d,%0d) = %h", x, y, col);
        end
    endtask

    initial begin
        errors = 0; rst_n = 0; cmd_valid = 0; cmd_opcode = 0; cmd_color = 0;
        cmd_x0 = 0; cmd_y0 = 0; cmd_x1 = 0;
        cmd_y1 = 0; cmd_x2 = 0; cmd_y2 = 0;
        repeat (5) @(negedge clk);
        rst_n = 1;

        send(3'd1, 0, 0, 0, 0, 0, 0, 24'h000040);              // clear
        send(3'd2, 20, 20, 119, 99, 0, 0, 24'hFF0000);         // rectangle
        send(3'd4, 210, 30, 290, 150, 130, 150, 24'h00FF00);   // triangle
        send(3'd3, 0, 0, 319, 239, 0, 0, 24'hFFFFFF);          // line
        send(3'd2, 300, 220, 500, 400, 0, 0, 24'h00FFFF);      // clipped

        expect_pixel(5, 100, 24'h000040);       // background
        expect_pixel(20, 99, 24'hFF0000);       // rectangle corner
        expect_pixel(119, 20, 24'hFF0000);      // rectangle corner
        expect_pixel(120, 20, 24'h000040);      // just outside
        expect_pixel(210, 100, 24'h00FF00);     // inside triangle
        expect_pixel(135, 40, 24'h000040);      // outside triangle
        expect_pixel(0, 0, 24'hFFFFFF);         // line start
        expect_pixel(319, 239, 24'h00FFFF);     // line end, overdrawn
        expect_pixel(319, 220, 24'h00FFFF);     // clipped rectangle
        expect_pixel(0, 220, 24'h000040);       // no wrap-around

        // capture one complete VGA frame
        @(negedge vga_vsync);
        fd = $fopen("gpu_frame.ppm", "w");
        $fwrite(fd, "P3\n640 480\n255\n");
        n = 0;
        while (n < 640 * 480) begin
            @(posedge clk);
            if (vga_pix_en && vga_active) begin
                px = n % 640; py = n / 640;
                if ({vga_r, vga_g, vga_b} !==
                    dut.u_fb.mem[(py / 2) * 320 + (px / 2)])
                    errors = errors + 1;
                $fwrite(fd, "%0d %0d %0d\n", vga_r, vga_g, vga_b);
                n = n + 1;
            end
        end
        $fclose(fd);
        $display("VGA frame captured: %0d pixels, saved to gpu_frame.ppm", n);

        if (errors == 0) $display("gpu_tb: PASS");
        else             $display("gpu_tb: FAIL (%0d errors)", errors);
        $finish;
    end

    initial begin #60000000; $display("TIMEOUT"); $finish; end
endmodule
```

## tb/review_tb.v
```verilog
`timescale 1ns / 1ps
//------------------------------------------------------------------
// review_tb : corner cases at gpu_top level
// R1 cmd_ready must be low during reset
// R2 back-to-back commands with cmd_valid held high
// R3 reset in the middle of a drawing, then recovery
// R4 top-level HSYNC/VSYNC timing in 100 MHz clocks
// R5 RGB must be black during blanking and never unknown
//------------------------------------------------------------------
module review_tb;
    reg         clk = 1'b0, rst_n, cmd_valid;
    reg  [2:0]  cmd_opcode;
    reg  [9:0]  x0, y0, x1, y1;
    reg  [23:0] cmd_color;
    wire        cmd_ready, busy, cmd_done, cmd_error;
    wire        pix_en, hs, vs, active;
    wire [7:0]  r, g, b;
    integer errors, i, bad, done_count;
    integer t, h_fall, h_low, v_fall, v_low;
    reg     hs_d, vs_d, check_video;

    gpu_top #(.SCALE_SHIFT(2)) dut (
        .clk(clk), .rst_n(rst_n),
        .cmd_valid(cmd_valid), .cmd_ready(cmd_ready),
        .cmd_opcode(cmd_opcode),
        .cmd_x0(x0), .cmd_y0(y0), .cmd_x1(x1), .cmd_y1(y1),
        .cmd_x2(10'd0), .cmd_y2(10'd0), .cmd_color(cmd_color),
        .busy(busy), .cmd_done(cmd_done), .cmd_error(cmd_error),
        .vga_pix_en(pix_en), .vga_hsync(hs), .vga_vsync(vs),
        .vga_active(active), .vga_r(r), .vga_g(g), .vga_b(b));

    always #5 clk = ~clk;

    always @(posedge clk) if (cmd_done) done_count = done_count + 1;

    // video monitor (sampled between clock edges)
    always @(negedge clk) begin
        t = t + 1;
        if (check_video) begin
            if (!active && {r, g, b} !== 24'h000000) bad = bad + 1;
            if (^{r, g, b, hs, vs} === 1'bx)         bad = bad + 1;
            if (hs_d && !hs) begin
                if (h_fall >= 0 && t - h_fall != 3200) bad = bad + 1;
                h_fall = t;
            end
            if (!hs_d && hs && h_fall >= 0) begin
                h_low = t - h_fall;
                if (h_low != 384) bad = bad + 1;
            end
            if (vs_d && !vs) begin
                if (v_fall >= 0 && t - v_fall != 1680000) bad = bad + 1;
                v_fall = t;
            end
            if (!vs_d && vs && v_fall >= 0) begin
                v_low = t - v_fall;
                if (v_low != 6400) bad = bad + 1;
            end
        end
        hs_d = hs; vs_d = vs;
    end

    task report;
        input [8*40:1] name;
        input          ok;
        begin
            if (ok) $display("ok   %0s", name);
            else begin
                errors = errors + 1;
                $display("FAIL %0s", name);
            end
        end
    endtask

    function integer count_colour;
        input [23:0] c;
        integer k, n;
        begin
            n = 0;
            for (k = 0; k < 160 * 120; k = k + 1)
                if (dut.u_fb.mem[k] === c) n = n + 1;
            count_colour = n;
        end
    endfunction

    initial begin
        errors = 0; t = 0; bad = 0; done_count = 0; check_video = 0;
        h_fall = -1; v_fall = -1; h_low = 0; v_low = 0;
        rst_n = 0; cmd_valid = 0; cmd_opcode = 0; cmd_color = 0;
        x0 = 0; y0 = 0; x1 = 0; y1 = 0;

        // R1: offer a command while in reset
        repeat (4) @(negedge clk);
        cmd_valid = 1; cmd_opcode = 3'd1;
        #1 report("R1 cmd_ready low during reset", cmd_ready === 1'b0);
        cmd_valid = 0;
        @(negedge clk); rst_n = 1;

        // R2: CLEAR, then RECT, with valid never dropped
        @(negedge clk);
        done_count = 0;
        cmd_valid = 1; cmd_opcode = 3'd1; cmd_color = 24'h000001;
        @(negedge clk);                 // CLEAR accepted
        cmd_opcode = 3'd2; cmd_color = 24'h000002;
        x0 = 10; y0 = 10; x1 = 19; y1 = 14;
        while (!cmd_ready) @(negedge clk);
        @(negedge clk);                 // RECT accepted
        cmd_valid = 0;
        while (!cmd_ready) @(negedge clk);
        report("R2 two done pulses", done_count == 2);
        report("R2 rectangle = 50 pixels", count_colour(24'h000002) == 50);
        report("R2 rest is clear colour",
               count_colour(24'h000001) == 160 * 120 - 50);

        // R3: reset during a full-screen CLEAR
        cmd_valid = 1; cmd_opcode = 3'd1; cmd_color = 24'h000003;
        @(negedge clk); cmd_valid = 0;
        repeat (500) @(negedge clk);
        rst_n = 0;
        repeat (3) @(negedge clk);
        i = count_colour(24'h000003);
        repeat (50) @(negedge clk);
        report("R3 no writes while in reset",
               count_colour(24'h000003) == i && i > 0 && i < 19200);
        report("R3 controller idle", busy === 1'b0);
        rst_n = 1;
        @(negedge clk);
        cmd_valid = 1; cmd_opcode = 3'd1; cmd_color = 24'h000004;
        @(negedge clk); cmd_valid = 0;
        while (!cmd_ready) @(negedge clk);
        report("R3 recovers: full clear",
               count_colour(24'h000004) == 19200);

        // R4, R5: watch two complete frames
        check_video = 1;
        repeat (2 * 1680000 + 10000) @(negedge clk);
        report("R4/R5 sync timing and blanking", bad == 0);
        report("R4 hsync low 384 clocks", h_low == 384);
        report("R4 vsync low 6400 clocks", v_low == 6400);

        if (errors == 0) $display("review_tb: PASS");
        else $display("review_tb: FAIL (%0d errors)", errors);
        $finish;
    end

    initial begin #80000000; $display("TIMEOUT"); $finish; end
endmodule
```

## constraints/nexys_a7_100t.xdc
```tcl
## Digilent Nexys A7-100T (verify against the official Digilent master XDC)
set_property -dict {PACKAGE_PIN E3 IOSTANDARD LVCMOS33} [get_ports {clk}]
set_property -dict {PACKAGE_PIN C12 IOSTANDARD LVCMOS33} [get_ports {cpu_resetn}]
set_property -dict {PACKAGE_PIN A3 IOSTANDARD LVCMOS33} [get_ports {vga_r[0]}]
set_property -dict {PACKAGE_PIN B4 IOSTANDARD LVCMOS33} [get_ports {vga_r[1]}]
set_property -dict {PACKAGE_PIN C5 IOSTANDARD LVCMOS33} [get_ports {vga_r[2]}]
set_property -dict {PACKAGE_PIN A4 IOSTANDARD LVCMOS33} [get_ports {vga_r[3]}]
set_property -dict {PACKAGE_PIN C6 IOSTANDARD LVCMOS33} [get_ports {vga_g[0]}]
set_property -dict {PACKAGE_PIN A5 IOSTANDARD LVCMOS33} [get_ports {vga_g[1]}]
set_property -dict {PACKAGE_PIN B6 IOSTANDARD LVCMOS33} [get_ports {vga_g[2]}]
set_property -dict {PACKAGE_PIN A6 IOSTANDARD LVCMOS33} [get_ports {vga_g[3]}]
set_property -dict {PACKAGE_PIN B7 IOSTANDARD LVCMOS33} [get_ports {vga_b[0]}]
set_property -dict {PACKAGE_PIN C7 IOSTANDARD LVCMOS33} [get_ports {vga_b[1]}]
set_property -dict {PACKAGE_PIN D7 IOSTANDARD LVCMOS33} [get_ports {vga_b[2]}]
set_property -dict {PACKAGE_PIN D8 IOSTANDARD LVCMOS33} [get_ports {vga_b[3]}]
set_property -dict {PACKAGE_PIN B11 IOSTANDARD LVCMOS33} [get_ports {vga_hs}]
set_property -dict {PACKAGE_PIN B12 IOSTANDARD LVCMOS33} [get_ports {vga_vs}]
set_property -dict {PACKAGE_PIN H17 IOSTANDARD LVCMOS33} [get_ports {led_done}]

## 100 MHz system clock
create_clock -period 10.000 -name sys_clk [get_ports clk]

## Asynchronous button, synchronised inside the design
set_false_path -from [get_ports cpu_resetn]

## Configuration bank voltage (avoids the CFGBVS DRC warning)
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]
```

## scripts/create_project.tcl
```tcl
# Vivado Tcl Console:  cd <path>/mini_gpu   then   source scripts/create_project.tcl
cd [file normalize [file join [file dirname [info script]] ..]]
create_project mini_gpu ./vivado_project -part xc7a100tcsg324-1 -force
add_files -fileset sources_1 [glob ./rtl/*.v]
add_files -fileset sim_1     [glob ./tb/*.v]
add_files -fileset constrs_1 ./constraints/nexys_a7_100t.xdc
set_property top fpga_top [get_filesets sources_1]
set_property top gpu_tb   [get_filesets sim_1]
set_property -name {xsim.simulate.runtime} -value {all} -objects [get_filesets sim_1]
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1
```
