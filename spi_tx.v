`timescale 1ns/1ps

// SPI transmitter: 8 bits, MSB first.
// All registers use the system clock; shift_en marks a falling SCK edge.
module spi_tx (
    input  wire       clk,
    input  wire       reset,       // Asynchronous, active high.
    input  wire       load,        // Capture a new parallel word.
    input  wire       shift_en,    // Prepare the next bit after sampling.
    input  wire [7:0] data_in,
    output wire       mosi
);
    reg [7:0] shift_reg;

    assign mosi = shift_reg[7];

    always @(posedge clk or posedge reset) begin
        if (reset)
            shift_reg <= 8'h00;
        else if (load)
            shift_reg <= data_in;
        else if (shift_en)
            shift_reg <= {shift_reg[6:0], 1'b0};
    end
endmodule
