`timescale 1ns/1ps
`default_nettype none
// ============================================================================
// data_ram.v - 16 x 8-bit data RAM built from flip-flops               (v2)
// ----------------------------------------------------------------------------
// * synchronous write, combinational read
// * small on purpose: no SRAM macro is needed, so the PnR flow stays simple
// * simulation only: the RAM starts at 0x00 instead of X, so the waveform has
//   no red "xx" (the chip itself has no reset on the RAM; Yosys and LibreLane
//   define SYNTHESIS, so they skip the initial block)
// ============================================================================
module data_ram (
    input  wire       clk,
    input  wire       we,
    input  wire [3:0] addr,
    input  wire [7:0] wdata,
    output wire [7:0] rdata
);

    reg [7:0] mem [0:15];

`ifndef SYNTHESIS
    integer n;
    initial for (n = 0; n < 16; n = n + 1) mem[n] = 8'h00;
`endif

    always @(posedge clk)
        if (we) mem[addr] <= wdata;

    assign rdata = mem[addr];

endmodule
`default_nettype wire
