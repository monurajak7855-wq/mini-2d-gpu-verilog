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
