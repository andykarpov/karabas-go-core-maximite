# Colour Maximite for the MiST (docs/PLAN.md Ф6): timing constraints.

create_clock -name clk_27 -period 37.037 [get_ports {CLOCK_27[0]}]
create_clock -name spi_sck -period 41.666 -waveform { 20.8 41.666 } [get_ports {SPI_SCK}]
derive_pll_clocks
derive_clock_uncertainty

set clk_sys   [get_clocks {pll|pll|auto_generated|pll1|clk[0]}]
set clk_pix   [get_clocks {pll|pll|auto_generated|pll1|clk[1]}]
set clk_sdram {pll|pll|auto_generated|pll1|clk[2]}

# the SPI of the IO controller: its own clock, synchronised in user_io / data_io / osd
set_clock_groups -asynchronous -group [get_clocks {spi_sck}] -group [get_clocks {pll|pll|auto_generated|pll1|clk[*]}]

# SDRAM (MT48LC16M16A2 class, CAS 2: tAC 6.0, tOH 2.7, tIS 1.5, tIH 0.8 ns): the clock on the pin; commands /
# data out at the rising clk_sys, the read data taken at its falling edge (mm_sdram). Board traces: up to 0.5 ns
# each way (the clock to the chip, the data back), the data / clock skew to the chip +-0.5 ns.
create_generated_clock -name sdram_pin -source [get_pins $clk_sdram] [get_ports {SDRAM_CLK}]
set sdr_out [get_ports {SDRAM_A[*] SDRAM_BA[*] SDRAM_DQ[*] SDRAM_DQML SDRAM_DQMH SDRAM_nRAS SDRAM_nCAS SDRAM_nWE}]
set_output_delay -clock sdram_pin -max 2.0 $sdr_out
set_output_delay -clock sdram_pin -min -1.3 $sdr_out
set_input_delay -clock sdram_pin -max 7.0 [get_ports {SDRAM_DQ[*]}]
set_input_delay -clock sdram_pin -min 2.7 [get_ports {SDRAM_DQ[*]}]

# slow pins: no timing
set_false_path -to [get_ports {VGA_* AUDIO_* UART_TX LED SDRAM_nCS SDRAM_CKE SPI_DO}]
set_false_path -from [get_ports {UART_RX SPI_DI SPI_SS2 SPI_SS3 SPI_SS4 CONF_DATA0}]
