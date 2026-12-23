`timescale 1ns/1ps
`default_nettype none
// ============================================================================
// alu.v - 8-bit ALU for the RISC8 CPU                                   (v2)
// ----------------------------------------------------------------------------
// Pure combinational logic: no clock, the output follows the inputs.
// The opcode names below match the instruction set in risc8_core.v.
//   * ADD and ADDI share the same adder (the CPU feeds ADDI with rd and imm)
//   * every opcode that is not listed returns 0, so no latch is created
// ============================================================================
module alu (
    input  wire [3:0] op,     // opcode = instruction bits [15:12]
    input  wire [7:0] a,      // operand A
    input  wire [7:0] b,      // operand B
    output reg  [7:0] y       // result
);

    localparam [3:0] ALU_ADD  = 4'h1,
                     ALU_SUB  = 4'h2,
                     ALU_AND  = 4'h3,
                     ALU_OR   = 4'h4,
                     ALU_XOR  = 4'h5,
                     ALU_SHL  = 4'h6,
                     ALU_SHR  = 4'h7,
                     ALU_LDI  = 4'h8,
                     ALU_ADDI = 4'h9;

    always @(*) begin
        case (op)
            ALU_ADD,
            ALU_ADDI : y = a + b;              // ADD / ADDI
            ALU_SUB  : y = a - b;              // SUB
            ALU_AND  : y = a & b;              // AND
            ALU_OR   : y = a | b;              // OR
            ALU_XOR  : y = a ^ b;              // XOR
            ALU_SHL  : y = {a[6:0], 1'b0};     // shift left by 1 (just wiring)
            ALU_SHR  : y = {1'b0, a[7:1]};     // shift right by 1 (just wiring)
            ALU_LDI  : y = b;                  // pass the immediate through
            default  : y = 8'h00;
        endcase
    end

endmodule
`default_nettype wire
