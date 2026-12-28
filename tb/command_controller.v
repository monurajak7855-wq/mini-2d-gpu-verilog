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
