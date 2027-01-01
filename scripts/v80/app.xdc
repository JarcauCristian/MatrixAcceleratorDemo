create_clock -name core -period 20.000 [get_ports clk]
create_clock -name memory -period 10.000 -waveform {5.000 10.000} [get_ports clk_2x]
