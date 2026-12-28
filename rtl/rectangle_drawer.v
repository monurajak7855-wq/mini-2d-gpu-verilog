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
