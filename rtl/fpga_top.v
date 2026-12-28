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
