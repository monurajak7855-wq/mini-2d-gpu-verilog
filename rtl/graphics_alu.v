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
