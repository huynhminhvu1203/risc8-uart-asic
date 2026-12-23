`timescale 1ns/1ps
`default_nettype none
// ============================================================================
// prog_rom.v - program ROM for the RISC8 CPU (256 x 16 bits)            (v2)
// ----------------------------------------------------------------------------
// The program is written with small macros that build the 16-bit instruction
// words, so every line reads like assembly:  `R8_LDI(R7, UART_TX)  ->  r7 = 0xF0
// (the macros are defined below and removed again at the end of the file).
//
// Instruction word layout, same as risc8_core.v:
//   R-type: {op, rd, rs1, rs2, 000}   I-type / branch: {op, rd, 0, imm8 / addr8}
//   M-type: {op, rd, rs1, 000000}
// Opcodes: 1 ADD  2 SUB  3 AND  4 OR  5 XOR  6 SHL  7 SHR  8 LDI  9 ADDI
//          A LD   B ST   C BEQZ  D BNEZ  E JMP  F HALT
//
// UART addresses: 0xF0 = TX data (write), 0xF1 = status (bit0 tx_busy,
//                 bit1 rx_valid), 0xF2 = RX data (read).   RAM: 0x00 - 0x0F.
//
// Program:  1) set up pointers   2) print "OK!\r\n"   3) echo bytes forever
// Every character of "OK!\r\n" is produced by a different ALU operation.
// ============================================================================
module prog_rom (
    input  wire [7:0]  addr,
    output reg  [15:0] data
);

    // ---------------- register names and UART addresses ----------------
    localparam [2:0] R0 = 3'd0, R1 = 3'd1, R2 = 3'd2, R3 = 3'd3,
                     R4 = 3'd4, R5 = 3'd5, R6 = 3'd6, R7 = 3'd7;
    localparam [7:0] UART_TX   = 8'hF0,
                     UART_STAT = 8'hF1,
                     UART_RX   = 8'hF2;

    // ---------------- instruction builders ----------------
`define R8_ALU3(op, rd, a, b) {op,   rd, a,  b,  3'b000}   // three-register op
`define R8_ALU2(op, rd, a)    {op,   rd, a,  6'b000000}    // SHL / SHR
`define R8_ADD(rd, a, b)      `R8_ALU3(4'h1, rd, a, b)
`define R8_SUB(rd, a, b)      `R8_ALU3(4'h2, rd, a, b)
`define R8_AND(rd, a, b)      `R8_ALU3(4'h3, rd, a, b)
`define R8_OR(rd, a, b)       `R8_ALU3(4'h4, rd, a, b)
`define R8_XOR(rd, a, b)      `R8_ALU3(4'h5, rd, a, b)
`define R8_SHL(rd, a)         `R8_ALU2(4'h6, rd, a)
`define R8_SHR(rd, a)         `R8_ALU2(4'h7, rd, a)
`define R8_LDI(rd, imm)       {4'h8, rd, 1'b0, imm}
`define R8_ADDI(rd, imm)      {4'h9, rd, 1'b0, imm}
`define R8_LD(rd, ptr)        {4'hA, rd, ptr, 6'b000000}   // rd = mem[ptr]
`define R8_ST(rs, ptr)        {4'hB, rs, ptr, 6'b000000}   // mem[ptr] = rs
`define R8_BEQZ(rs, target)   {4'hC, rs, 1'b0, target}
`define R8_BNEZ(rs, target)   {4'hD, rs, 1'b0, target}
`define R8_JMP(target)        {4'hE, 3'b000, 1'b0, target}

    always @(*) begin
        case (addr)

            // ---- Part 1: pointers and the tx_busy mask ----
            8'h00: data = `R8_LDI (R7, UART_TX);        // r7 = 0xF0  (TX data address)
            8'h01: data = `R8_LDI (R6, UART_STAT);      // r6 = 0xF1  (status address)
            8'h02: data = `R8_LDI (R5, UART_RX);        // r5 = 0xF2  (RX data address)
            8'h03: data = `R8_LDI (R3, 8'h00);          // r3 = 0
            8'h04: data = `R8_ADDI(R3, 8'h01);          // r3 = 1     (tx_busy mask)

            // ---- Part 2: print "OK!\r\n" ----
            // 'O' = 0x27 + 0x28 (ADD)
            8'h05: data = `R8_LDI (R1, 8'h27);
            8'h06: data = `R8_LDI (R2, 8'h28);
            8'h07: data = `R8_ADD (R4, R1, R2);         // r4 = 0x4F = 'O'
            8'h08: data = `R8_LD  (R2, R6);             // r2 = status      <- wait here
            8'h09: data = `R8_AND (R2, R2, R3);         // keep tx_busy only
            8'h0A: data = `R8_BNEZ(R2, 8'h08);          // busy: wait
            8'h0B: data = `R8_ST  (R4, R7);             // send 'O'
            // 'K' = 0x50 - 0x05 (SUB)
            8'h0C: data = `R8_LDI (R1, 8'h50);
            8'h0D: data = `R8_LDI (R2, 8'h05);
            8'h0E: data = `R8_SUB (R4, R1, R2);         // r4 = 0x4B = 'K'
            8'h0F: data = `R8_LD  (R2, R6);             //                  <- wait here
            8'h10: data = `R8_AND (R2, R2, R3);
            8'h11: data = `R8_BNEZ(R2, 8'h0F);
            8'h12: data = `R8_ST  (R4, R7);             // send 'K'
            // '!' = 0x42 >> 1 (SHR)
            8'h13: data = `R8_LDI (R1, 8'h42);
            8'h14: data = `R8_SHR (R4, R1);             // r4 = 0x21 = '!'
            8'h15: data = `R8_LD  (R2, R6);             //                  <- wait here
            8'h16: data = `R8_AND (R2, R2, R3);
            8'h17: data = `R8_BNEZ(R2, 8'h15);
            8'h18: data = `R8_ST  (R4, R7);             // send '!'
            // carriage return = 0x08 | 0x05 (OR)
            8'h19: data = `R8_LDI (R1, 8'h08);
            8'h1A: data = `R8_LDI (R2, 8'h05);
            8'h1B: data = `R8_OR  (R4, R1, R2);         // r4 = 0x0D = '\r'
            8'h1C: data = `R8_LD  (R2, R6);             //                  <- wait here
            8'h1D: data = `R8_AND (R2, R2, R3);
            8'h1E: data = `R8_BNEZ(R2, 8'h1C);
            8'h1F: data = `R8_ST  (R4, R7);             // send '\r'
            // new line = 0x0F ^ 0x05 (XOR)
            8'h20: data = `R8_LDI (R1, 8'h0F);
            8'h21: data = `R8_LDI (R2, 8'h05);
            8'h22: data = `R8_XOR (R4, R1, R2);         // r4 = 0x0A = '\n'
            8'h23: data = `R8_LD  (R2, R6);             //                  <- wait here
            8'h24: data = `R8_AND (R2, R2, R3);
            8'h25: data = `R8_BNEZ(R2, 8'h23);
            8'h26: data = `R8_ST  (R4, R7);             // send '\n'

            // ---- Part 3: echo loop - receive a byte, keep it in RAM, send it back ----
            8'h27: data = `R8_LDI (R1, 8'h01);          // <- ECHO LOOP starts here
            8'h28: data = `R8_SHL (R1, R1);             // r1 = 2     (rx_valid mask)
            8'h29: data = `R8_LD  (R2, R6);             // r2 = status
            8'h2A: data = `R8_AND (R2, R2, R1);         // keep rx_valid only
            8'h2B: data = `R8_BEQZ(R2, 8'h27);          // nothing yet: poll again
            8'h2C: data = `R8_LD  (R4, R5);             // r4 = received byte (clears rx_valid)
            8'h2D: data = `R8_ST  (R4, R0);             // RAM[0] = r4  (r0 is always 0)
            8'h2E: data = `R8_LD  (R4, R0);             // r4 = RAM[0]  (read it back)
            8'h2F: data = `R8_LD  (R2, R6);             //                  <- wait here
            8'h30: data = `R8_AND (R2, R2, R3);
            8'h31: data = `R8_BNEZ(R2, 8'h2F);
            8'h32: data = `R8_ST  (R4, R7);             // echo the byte
            8'h33: data = `R8_JMP (8'h27);              // repeat forever

            default: data = 16'h0000;                   // empty address: NOP
        endcase
    end

`undef R8_ALU3
`undef R8_ALU2
`undef R8_ADD
`undef R8_SUB
`undef R8_AND
`undef R8_OR
`undef R8_XOR
`undef R8_SHL
`undef R8_SHR
`undef R8_LDI
`undef R8_ADDI
`undef R8_LD
`undef R8_ST
`undef R8_BEQZ
`undef R8_BNEZ
`undef R8_JMP

endmodule
`default_nettype wire
