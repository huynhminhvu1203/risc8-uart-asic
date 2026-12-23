`timescale 1ns/1ps
`default_nettype none
// ============================================================================
// uart_tx.v - UART transmitter, 8 data bits, no parity, 1 stop bit (8N1) (v2)
// ----------------------------------------------------------------------------
// Frame on the wire (least significant bit first):
//   idle=1 | start=0 | d0 d1 d2 d3 d4 d5 d6 d7 | stop=1 | idle=1
// CLKS_PER_BIT = clock frequency / baud rate
//   200 MHz / 115200 = 1736        100 MHz / 115200 = 868
// ============================================================================
module uart_tx #(
    parameter CLKS_PER_BIT = 1736
) (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       start,      // 1-clock pulse: send 'data'
    input  wire [7:0] data,
    output reg        tx,         // serial output
    output wire       busy        // 1 while a frame is on the wire
);

    localparam [1:0] ST_IDLE  = 2'd0,
                     ST_START = 2'd1,
                     ST_DATA  = 2'd2,
                     ST_STOP  = 2'd3;

    reg [1:0]  state;
    reg [15:0] clk_cnt;          // counts clocks inside one bit
    reg [2:0]  bit_idx;          // which data bit is on the wire
    reg [7:0]  shreg;            // data bits still to send, LSB first

    wire bit_done = (clk_cnt == CLKS_PER_BIT - 1);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state   <= ST_IDLE;
            clk_cnt <= 16'd0;
            bit_idx <= 3'd0;
            shreg   <= 8'h00;
            tx      <= 1'b1;
        end else begin
            case (state)
                ST_IDLE: begin
                    tx      <= 1'b1;
                    clk_cnt <= 16'd0;
                    if (start) begin
                        shreg <= data;
                        state <= ST_START;
                    end
                end

                ST_START: begin
                    tx <= 1'b0;                              // start bit
                    if (bit_done) begin
                        clk_cnt <= 16'd0;
                        bit_idx <= 3'd0;
                        state   <= ST_DATA;
                    end else
                        clk_cnt <= clk_cnt + 16'd1;
                end

                ST_DATA: begin
                    tx <= shreg[0];                          // LSB first
                    if (bit_done) begin
                        clk_cnt <= 16'd0;
                        shreg   <= {1'b0, shreg[7:1]};
                        if (bit_idx == 3'd7) state   <= ST_STOP;
                        else                 bit_idx <= bit_idx + 3'd1;
                    end else
                        clk_cnt <= clk_cnt + 16'd1;
                end

                ST_STOP: begin
                    tx <= 1'b1;                              // stop bit
                    if (bit_done) begin
                        clk_cnt <= 16'd0;
                        state   <= ST_IDLE;
                    end else
                        clk_cnt <= clk_cnt + 16'd1;
                end
            endcase
        end
    end

    assign busy = (state != ST_IDLE);

endmodule
`default_nettype wire
