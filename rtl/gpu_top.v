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
