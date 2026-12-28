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
