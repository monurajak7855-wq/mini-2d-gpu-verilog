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
