// ============================================================================
// tb_risc8_uart.v - self-checking testbench for risc8_uart_top           (v2)
// ----------------------------------------------------------------------------
// Checks:
//   1. After reset the CPU prints "OK!\r\n" on uart_tx
//   2. Bytes sent into uart_rx are echoed back on uart_tx
// Prints "TEST PASSED" or "TEST FAILED" at the end.
//
// RTL simulation (fast, 16 clocks per UART bit):
//   iverilog -g2005 -o sim.out tb/tb_risc8_uart.v src/*.v && vvp sim.out
// Gate-level simulation (netlist uses the real 1736 clocks per bit):
//   compile with -DGATE_LEVEL plus the netlist (scripts/run_gls.sh does it)
// ============================================================================
`timescale 1ns/1ps
// `define JITTER                // remove the // at the start to turn jitter ON
// `define CLK_100MHZ            // remove the // at the start to simulate at 100 MHz
// `define EXTRA_TESTS           // remove the // for more echo patterns + a glitch test

module tb_risc8_uart;

    // ---------------- timing parameters ----------------
`ifdef GATE_LEVEL
  `ifdef CLK_100MHZ
    localparam CPB = 868;             // netlist was built for 100 MHz
  `else
    localparam CPB = 1736;            // netlist was built with the default value
  `endif
`else
    localparam CPB = 16;              // short bit time for fast RTL simulation
`endif
`ifdef CLK_100MHZ
    localparam CLK_PERIOD = 10.0;     // 100 MHz
`else
    localparam CLK_PERIOD = 5.0;      // 200 MHz
`endif
    localparam BIT_TIME = CPB * CLK_PERIOD;   // ns per UART bit

    // ---------------- signals ----------------
    reg  clk     = 1'b0;
    reg  rst_n   = 1'b0;
    reg  uart_rx = 1'b1;              // idle line is high
    wire uart_tx;
    wire halted;

    integer errors = 0;               // every check adds to this

    // ---------------- clock ----------------
`ifdef JITTER
    // Jitter demo: every half period is CLK_PERIOD/2 +/- up to 0.3 ns (random,
    // fixed seed, so every run is identical). The design still works in
    // simulation: simulation checks function, not timing. Timing margins for
    // jitter are checked by STA instead (Part J).
    real    jit;
    real    last_rise, period, pmin, pmax;
    integer seed = 7, nper = 0;
    initial begin
        pmin = 100.0; pmax = 0.0; last_rise = -1.0;
        forever begin
            jit = ($random(seed) % 301) / 1000.0;        // -0.300 .. +0.300 ns
            #(CLK_PERIOD / 2.0 + jit) clk = ~clk;
            if (clk) begin
                if (last_rise >= 0.0) begin
                    period = $realtime - last_rise;
                    if (period < pmin) pmin = period;
                    if (period > pmax) pmax = period;
                    if (nper < 12) $display("JITTER period %0d = %0.3f ns", nper + 1, period);
                    nper = nper + 1;
                end
                last_rise = $realtime;
            end
        end
    end
`else
    always #(CLK_PERIOD / 2.0) clk = ~clk;
`endif

    // ---------------- device under test ----------------
`ifdef GATE_LEVEL
    risc8_uart_top dut (
`else
    risc8_uart_top #(.CLKS_PER_BIT(CPB)) dut (
`endif
        .clk     (clk),
        .rst_n   (rst_n),
        .uart_rx (uart_rx),
        .uart_tx (uart_tx),
        .halted  (halted)
    );

    // ---------------- UART monitor: decodes uart_tx into bytes ----------------
    reg [7:0] rx_fifo [0:63];
    integer   rx_count = 0;
    reg [7:0] b;
    integer   i;

    initial begin : monitor
        forever begin
            @(negedge uart_tx);                  // start bit begins
            #(BIT_TIME * 1.5);                   // middle of data bit 0
            for (i = 0; i < 8; i = i + 1) begin
                b[i] = uart_tx;
                #(BIT_TIME);
            end
            if (uart_tx !== 1'b1) begin          // stop bit must be 1
                $display("[%0t] ERROR: bad stop bit", $time);
                errors = errors + 1;
            end
            rx_fifo[rx_count] = b;
            rx_count = rx_count + 1;
            $display("[%0t] uart_tx -> 0x%02h '%s'", $time, b,
                     (b >= 8'h20 && b < 8'h7F) ? b : 8'h2E);
        end
    end

    // ---------------- task: send one byte into uart_rx ----------------
    task send_byte(input [7:0] data);
        integer k;
        begin
            uart_rx = 1'b0;                      // start bit
            #(BIT_TIME);
            for (k = 0; k < 8; k = k + 1) begin
                uart_rx = data[k];               // LSB first
                #(BIT_TIME);
            end
            uart_rx = 1'b1;                      // stop bit
            #(BIT_TIME);
        end
    endtask

    // ---------------- task: wait until n bytes were received ----------------
    task wait_bytes(input integer n);
        integer guard;
        begin
            guard = 0;
            while (rx_count < n && guard < 40) begin
                #(BIT_TIME * 10);
                guard = guard + 1;
            end
        end
    endtask

    // ---------------- scoreboard ----------------
    reg [7:0] expected [0:15];

    task check(input integer idx);
        begin
            if (rx_count <= idx) begin
                $display("CHECK byte %0d: ERROR never arrived", idx);
                errors = errors + 1;
            end else if (rx_fifo[idx] !== expected[idx]) begin
                $display("CHECK byte %0d: MISMATCH got 0x%02h, expected 0x%02h",
                         idx, rx_fifo[idx], expected[idx]);
                errors = errors + 1;
            end else
                $display("CHECK byte %0d: ok       0x%02h", idx, rx_fifo[idx]);
        end
    endtask

    // ---------------- test sequence ----------------
    integer n_expected;
    integer t;                        // loop variable of the main sequence (the monitor owns 'i')

    initial begin
`ifndef GATE_LEVEL
        $dumpfile("tb_risc8_uart.vcd");          // waveform for GTKWave (RTL only;
        $dumpvars(0, tb_risc8_uart);             // a gate-level dump would be ~1 GB)
`endif

        expected[0] = "O";   expected[1] = "K";  expected[2] = "!";
        expected[3] = 8'h0D; expected[4] = 8'h0A;          // "\r\n"
        expected[5] = "A";   expected[6] = "z";            // echo test
        n_expected  = 7;

        // reset: 10 clocks low, then release
        #(CLK_PERIOD * 10);
        rst_n = 1'b1;

        // 1. boot message "OK!\r\n"
        wait_bytes(5);
        for (t = 0; t < 5; t = t + 1) check(t);

        // 2. echo test: send a byte, wait for its echo
        send_byte("A");
        wait_bytes(6);
        send_byte("z");
        wait_bytes(7);
        check(5);
        check(6);

`ifdef EXTRA_TESTS
        // 3a. glitch test: a 2-clock-wide low pulse is NOT a start bit,
        //     so nothing may be echoed
        uart_rx = 1'b0;
        #(CLK_PERIOD * 2);
        uart_rx = 1'b1;
        #(BIT_TIME * 20);
        if (rx_count != 7) begin
            $display("CHECK glitch: ERROR a glitch produced %0d extra byte(s)", rx_count - 7);
            errors = errors + 1;
        end else
            $display("CHECK glitch: ok       ignored");

        // 3b. corner-case patterns: all zeros, 0101.., 1010.., all ones
        expected[7] = 8'h00;  expected[8] = 8'h55;
        expected[9] = 8'hAA;  expected[10] = 8'hFF;
        n_expected  = 11;
        for (t = 7; t < 11; t = t + 1) begin
            send_byte(expected[t]);
            wait_bytes(t + 1);
            check(t);
        end
`endif

        if (halted) begin
            $display("ERROR: CPU halted unexpectedly");
            errors = errors + 1;
        end

`ifdef JITTER
        $display("JITTER summary: %0d periods, shortest %0.3f ns, longest %0.3f ns (ideal %0.3f)",
                 nper, pmin, pmax, CLK_PERIOD);
`endif
        $display("SUMMARY: %0d of %0d expected bytes seen, %0d error(s)",
                 rx_count, n_expected, errors);
        if (errors == 0) $display("TEST PASSED");
        else             $display("TEST FAILED (%0d errors)", errors);
        $finish;
    end

    // ---------------- safety timeout ----------------
    initial begin
        #(BIT_TIME * 10 * 200);
        $display("TEST FAILED (timeout)");
        $finish;
    end

endmodule
