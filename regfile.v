`timescale 1ns/1ps
`default_nettype none
// ============================================================================
// regfile.v - 8 x 8-bit register file (r0 .. r7)                        (v2)
// ----------------------------------------------------------------------------
// * r0 is hard-wired to 0: reads give 0, writes are ignored (like RISC-V x0)
// * 2 combinational read ports, 1 write port (rising clock edge)
// * asynchronous active-low reset clears r1..r7
// * the registers are written out one by one (no array) so each one has its
//   own name (r1 .. r7) in the waveform, in synthesis and in STA reports
// ============================================================================
module regfile (
    input  wire       clk,
    input  wire       rst_n,
    // write port
    input  wire       we,
    input  wire [2:0] waddr,
    input  wire [7:0] wdata,
    // read port A
    input  wire [2:0] raddr_a,
    output wire [7:0] rdata_a,
    // read port B
    input  wire [2:0] raddr_b,
    output wire [7:0] rdata_b
);

    reg [7:0] r1, r2, r3, r4, r5, r6, r7;

    // ---------------- write port ----------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            {r1, r2, r3, r4, r5, r6, r7} <= {7{8'h00}};
        end else if (we) begin
            case (waddr)
                3'd1:    r1 <= wdata;
                3'd2:    r2 <= wdata;
                3'd3:    r3 <= wdata;
                3'd4:    r4 <= wdata;
                3'd5:    r5 <= wdata;
                3'd6:    r6 <= wdata;
                3'd7:    r7 <= wdata;
                default: ;                      // r0: write ignored
            endcase
        end
    end

    // ---------------- read ports ----------------
    // one multiplexer per port, written once as a macro
`define RF_READ(sel) ( ((sel) == 3'd1) ? r1 : \
                       ((sel) == 3'd2) ? r2 : \
                       ((sel) == 3'd3) ? r3 : \
                       ((sel) == 3'd4) ? r4 : \
                       ((sel) == 3'd5) ? r5 : \
                       ((sel) == 3'd6) ? r6 : \
                       ((sel) == 3'd7) ? r7 : 8'h00 )

    assign rdata_a = `RF_READ(raddr_a);
    assign rdata_b = `RF_READ(raddr_b);

`undef RF_READ

endmodule
`default_nettype wire
