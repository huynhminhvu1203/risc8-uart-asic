# =============================================================================
# risc8_uart_100mhz.sdc - timing constraints for risc8_uart_top @ 100 MHz (v2)
# -----------------------------------------------------------------------------
# Same rules as risc8_uart.sdc; only three numbers change: the period
# (5 -> 10 ns) and the input / output delays (1 -> 2 ns, still 20 % of it).
# SDC is Tcl and has no `ifdef, so a second file is the "switch".
# Used by: LibreLane (PNR_SDC_FILE, SIGNOFF_SDC_FILE) via config_100mhz.json
# =============================================================================

# 1. Clock: 100 MHz -> 10 ns period, 50 % duty cycle
create_clock -name clk -period 10.0 [get_ports clk]

# 2. Clock quality: jitter/skew margin and edge rate (unchanged)
set_clock_uncertainty 0.25 [get_clocks clk]
set_clock_transition  0.15 [get_clocks clk]

# 3. Inputs arrive 2 ns (20 % of the period) after the clock edge
set_input_delay 2.0 -clock clk [get_ports {rst_n uart_rx}]

# 4. The outside world needs the outputs 2 ns before the next clock edge
set_output_delay 2.0 -clock clk [get_ports {uart_tx halted}]

# 5. What drives the inputs, what the outputs have to drive (unchanged)
set_driving_cell -lib_cell sky130_fd_sc_hd__inv_2 -pin Y [get_ports {rst_n uart_rx}]
set_load 0.0334 [all_outputs]

# 6. Design rule (unchanged)
set_max_fanout 10 [current_design]
