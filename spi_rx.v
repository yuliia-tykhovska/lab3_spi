`timescale 1ns/1ps

// SPI receiver: 8 bits, MSB first.
// sample_en marks a rising SCK edge in SPI Mode 0.
module spi_rx (
    input  wire       clk,
    input  wire       reset,       // Asynchronous, active high.
    input  wire       clear,       // Clear before a new transfer.
    input  wire       sample_en,
    input  wire       miso,
    output wire [7:0] data_out     // Complete word after eight samples.
);
    reg [7:0] shift_reg;

    assign data_out = shift_reg;

    always @(posedge clk or posedge reset) begin
        if (reset)
            shift_reg <= 8'h00;
        else if (clear)
            shift_reg <= 8'h00;
        else if (sample_en)
            shift_reg <= {shift_reg[6:0], miso};
    end
endmodule
