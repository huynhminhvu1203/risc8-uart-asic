`timescale 1ns/1ps
`default_nettype none
// ============================================================================
// risc8_core.v - 8-bit RISC CPU, 3 clocks per instruction              (v2)
// ----------------------------------------------------------------------------
// Instruction word (16 bits):
//   R-type : [15:12] op | [11:9] rd | [8:6] rs1 | [5:3] rs2 | [2:0] 000
//   I-type : [15:12] op | [11:9] rd | [8]   0   | [7:0] imm8
//   M-type : [15:12] op | [11:9] rd | [8:6] rs1 | [5:0] 000000
//   J-type : [15:12] op | [11:9] rd | [8]   0   | [7:0] addr8
//
// Instruction set (hex opcode):
//   0 NOP                       8 LDI  rd, imm       rd = imm
//   1 ADD  rd, rs1, rs2         9 ADDI rd, imm       rd = rd + imm
//   2 SUB  rd, rs1, rs2         A LD   rd, [rs1]     rd = mem[rs1]
//   3 AND  rd, rs1, rs2         B ST   rd, [rs1]     mem[rs1] = rd
//   4 OR   rd, rs1, rs2         C BEQZ rd, addr      if (rd == 0) pc = addr
//   5 XOR  rd, rs1, rs2         D BNEZ rd, addr      if (rd != 0) pc = addr
//   6 SHL  rd, rs1              E JMP  addr          pc = addr
//   7 SHR  rd, rs1              F HALT               stop for good
//
// Three states per instruction:
//   FETCH  : ir <= ROM[pc], pc <= pc + 1
//   DECODE : read the register file, latch the operands into opa / opb
//   EXEC   : ALU / memory / branch on opa, opb; write the result back
// Latching the operands splits the long path (decode -> register read -> ALU
// -> write back) into two short ones, which is what lets the CPU reach 200 MHz.
//
// Simulation only:  iverilog -DTRACE ...  prints every executed instruction.
// ============================================================================
module risc8_core (
    input  wire        clk,
    input  wire        rst_n,
    // instruction ROM interface
    output wire [7:0]  pc_out,
    input  wire [15:0] instr_in,
    // data bus (RAM + UART registers)
    output wire [7:0]  mem_addr,
    output wire [7:0]  mem_wdata,
    output wire        mem_we,
    output wire        mem_re,
    input  wire [7:0]  mem_rdata,
    // status
    output wire        halted
);

    // ---------------- opcodes ----------------
    localparam [3:0] OP_NOP  = 4'h0, OP_ADD  = 4'h1, OP_SUB  = 4'h2, OP_AND  = 4'h3,
                     OP_OR   = 4'h4, OP_XOR  = 4'h5, OP_SHL  = 4'h6, OP_SHR  = 4'h7,
                     OP_LDI  = 4'h8, OP_ADDI = 4'h9, OP_LD   = 4'hA, OP_ST   = 4'hB,
                     OP_BEQZ = 4'hC, OP_BNEZ = 4'hD, OP_JMP  = 4'hE, OP_HALT = 4'hF;

    // ---------------- control states ----------------
    localparam [1:0] S_FETCH = 2'd0, S_DECODE = 2'd1, S_EXEC = 2'd2, S_HALT = 2'd3;

    reg  [1:0]  state;
    reg  [7:0]  pc;
    reg  [15:0] ir;
    reg  [7:0]  opa;                   // operand A, latched in DECODE
    reg  [7:0]  opb;                   // operand B, latched in DECODE

    // ---------------- instruction fields ----------------
    wire [3:0] op  = ir[15:12];
    wire [2:0] rd  = ir[11:9];
    wire [2:0] rs1 = ir[8:6];
    wire [2:0] rs2 = ir[5:3];
    wire [7:0] imm = ir[7:0];

    wire exec = (state == S_EXEC);

    // ---------------- instruction classes ----------------
    wire is_rtype = (op >= OP_ADD)  && (op <= OP_SHR);   // three-register ops
    wire is_imm   = (op == OP_LDI)  || (op == OP_ADDI);  // operand B is imm
    wire writes_rf = (op >= OP_ADD) && (op <= OP_LD);    // result goes to rd

    // ---------------- register file ----------------
    // Port A always reads rs1.
    // Port B reads rs2 for R-type ops, otherwise rd (ADDI, ST data, branches).
    wire [2:0] raddr_b = is_rtype ? rs2 : rd;
    wire [7:0] rdata_a, rdata_b;
    wire [7:0] alu_y;

    wire       reg_we    = exec && writes_rf;
    wire [7:0] reg_wdata = (op == OP_LD) ? mem_rdata : alu_y;

    regfile u_regfile (
        .clk     (clk),
        .rst_n   (rst_n),
        .we      (reg_we),
        .waddr   (rd),
        .wdata   (reg_wdata),
        .raddr_a (rs1),
        .rdata_a (rdata_a),
        .raddr_b (raddr_b),
        .rdata_b (rdata_b)
    );

    // ---------------- operand select (used in DECODE) ----------------
    //   opa = rs1                  (ADDI: rd)   -> ALU input A, memory address
    //   opb = rs2 or rd            (LDI/ADDI: imm) -> ALU input B, store data, branch test
    wire [7:0] opa_next = (op == OP_ADDI) ? rdata_b : rdata_a;
    wire [7:0] opb_next = is_imm          ? imm     : rdata_b;

    // ---------------- ALU (used in EXEC) ----------------
    alu u_alu (
        .op (op),
        .a  (opa),
        .b  (opb),
        .y  (alu_y)
    );

    // ---------------- data bus ----------------
    assign mem_addr  = opa;                          // address    = rs1
    assign mem_wdata = opb;                          // store data = rd
    assign mem_we    = exec && (op == OP_ST);
    assign mem_re    = exec && (op == OP_LD);

    // ---------------- branch decision ----------------
    wire opb_is_zero = (opb == 8'h00);
    wire take_branch = (op == OP_JMP)
                    || ((op == OP_BEQZ) &&  opb_is_zero)
                    || ((op == OP_BNEZ) && !opb_is_zero);

    // ---------------- control FSM ----------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_FETCH;
            pc    <= 8'h00;
            ir    <= 16'h0000;
            opa   <= 8'h00;
            opb   <= 8'h00;
        end else begin
            case (state)
                S_FETCH: begin
                    ir    <= instr_in;
                    pc    <= pc + 8'd1;
                    state <= S_DECODE;
                end
                S_DECODE: begin
                    opa   <= opa_next;
                    opb   <= opb_next;
                    state <= S_EXEC;
                end
                S_EXEC: begin
                    if (take_branch) pc <= imm;
                    state <= (op == OP_HALT) ? S_HALT : S_FETCH;
                end
                default: state <= S_HALT;            // S_HALT: stay forever
            endcase
        end
    end

    assign pc_out = pc;
    assign halted = (state == S_HALT);

    // ---------------- simulation-only instruction trace ----------------
`ifdef TRACE
    function [39:0] mnemonic;
        input [3:0] o;
        case (o)
            OP_NOP:  mnemonic = "NOP  ";   OP_ADD:  mnemonic = "ADD  ";
            OP_SUB:  mnemonic = "SUB  ";   OP_AND:  mnemonic = "AND  ";
            OP_OR:   mnemonic = "OR   ";   OP_XOR:  mnemonic = "XOR  ";
            OP_SHL:  mnemonic = "SHL  ";   OP_SHR:  mnemonic = "SHR  ";
            OP_LDI:  mnemonic = "LDI  ";   OP_ADDI: mnemonic = "ADDI ";
            OP_LD:   mnemonic = "LD   ";   OP_ST:   mnemonic = "ST   ";
            OP_BEQZ: mnemonic = "BEQZ ";   OP_BNEZ: mnemonic = "BNEZ ";
            OP_JMP:  mnemonic = "JMP  ";   default: mnemonic = "HALT ";
        endcase
    endfunction

    // pc was already incremented in FETCH, so the instruction being executed
    // sits at pc - 1
    always @(posedge clk)
        if (exec)
            $display("[%0t] TRACE pc=%02h ir=%04h %0s  opa=%02h opb=%02h",
                     $realtime, pc - 8'd1, ir, mnemonic(op), opa, opb);
`endif

endmodule
`default_nettype wire
