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
