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
