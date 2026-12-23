`timescale 1ns/1ps
`default_nettype none
// ============================================================================
// uart_rx.v - UART receiver, 8N1                                        (v2)
// ----------------------------------------------------------------------------
// * 'rx' comes from outside and is asynchronous, so it first goes through a
//   2-flip-flop synchronizer (rx_meta -> rx_sync); the FSM only reads rx_sync
// * the start bit is re-checked in its middle (a short glitch is rejected),
//   then every data bit is sampled one bit time later
// * 'done' is a 1-clock pulse, only for a byte with a valid stop bit
// ============================================================================
module uart_rx #(
    parameter CLKS_PER_BIT = 1736
) (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       rx,         // serial input (asynchronous)
    output reg  [7:0] data,       // received byte
    output reg        done        // 1-clock pulse: 'data' is valid
);

    localparam [1:0] ST_IDLE  = 2'd0,
                     ST_START = 2'd1,
                     ST_DATA  = 2'd2,
                     ST_STOP  = 2'd3;

    localparam HALF_BIT = (CLKS_PER_BIT - 1) / 2;

    // ---------------- 2-flip-flop synchronizer ----------------
    // both flip-flops reset to 1 because an idle UART line is high
    reg rx_meta, rx_sync;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_meta <= 1'b1;
            rx_sync <= 1'b1;
        end else begin
            rx_meta <= rx;           // may go metastable
            rx_sync <= rx_meta;      // clean copy, safe for the FSM
        end
    end

    // ---------------- receive FSM ----------------
    reg [1:0]  state;
    reg [15:0] clk_cnt;
    reg [2:0]  bit_idx;
    reg [7:0]  shreg;

    wire bit_done = (clk_cnt == CLKS_PER_BIT - 1);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state   <= ST_IDLE;
            clk_cnt <= 16'd0;
            bit_idx <= 3'd0;
            shreg   <= 8'h00;
            data    <= 8'h00;
            done    <= 1'b0;
        end else begin
            done <= 1'b0;                                    // default: no pulse
            case (state)
                ST_IDLE: begin
                    clk_cnt <= 16'd0;
                    if (rx_sync == 1'b0)                     // falling edge = start bit
                        state <= ST_START;
                end

                ST_START: begin
                    if (clk_cnt == HALF_BIT) begin           // middle of the start bit
                        clk_cnt <= 16'd0;
                        bit_idx <= 3'd0;
                        state   <= (rx_sync == 1'b0) ? ST_DATA : ST_IDLE;   // glitch -> idle
                    end else
                        clk_cnt <= clk_cnt + 16'd1;
                end

                ST_DATA: begin
                    if (bit_done) begin                      // middle of a data bit
                        clk_cnt <= 16'd0;
                        shreg   <= {rx_sync, shreg[7:1]};    // LSB first
                        if (bit_idx == 3'd7) state   <= ST_STOP;
                        else                 bit_idx <= bit_idx + 3'd1;
                    end else
                        clk_cnt <= clk_cnt + 16'd1;
                end

                ST_STOP: begin
                    if (bit_done) begin                      // middle of the stop bit
                        clk_cnt <= 16'd0;
                        state   <= ST_IDLE;
                        if (rx_sync == 1'b1) begin           // valid stop bit
                            data <= shreg;
                            done <= 1'b1;
                        end
                    end else
                        clk_cnt <= clk_cnt + 16'd1;
                end
            endcase
        end
    end

endmodule
`default_nettype wire
