# Run from the Questa Transcript: do run_questa.do
# Explicit path: Questa do macros may not provide a Tcl info script path.
set project_dir {D:/APCS/lab_3_spi}
cd $project_dir
puts "SPI project directory: $project_dir"
onerror {abort}
if {![file isdirectory work]} {vlib work}
vlog [file join $project_dir spi_tx.v] [file join $project_dir spi_rx.v] [file join $project_dir spi_master.v] [file join $project_dir tb_spi_master.v]
vsim -voptargs=+acc work.tb_spi_master
onfinish stop
log -r /*
add wave /tb_spi_master/clk /tb_spi_master/reset
add wave /tb_spi_master/start /tb_spi_master/busy /tb_spi_master/done
add wave /tb_spi_master/cs_n /tb_spi_master/sck
add wave /tb_spi_master/mosi /tb_spi_master/miso
add wave -radix hexadecimal /tb_spi_master/tx_data /tb_spi_master/slave_reply
add wave -radix hexadecimal /tb_spi_master/slave_received /tb_spi_master/rx_data
add wave /tb_spi_master/dut/state
add wave -radix hexadecimal /tb_spi_master/dut/tx_latched
run -all
wave zoom full
