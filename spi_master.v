`timescale 1ns/1ps

// Lab 3, variant 24: SPI Master in Verilog.
// Configuration: Mode 0 (CPOL=0, CPHA=0), 8 bits, MSB first, one slave.
// f_SCK = f_clk / (2 * CLKS_PER_HALF_BIT).
// Default: f_clk = 50 MHz, CLKS_PER_HALF_BIT = 25 -> f_SCK = 1 MHz.
//
// Interface contract:
// - Pulse start for one clk cycle while busy=0.
// - tx_data is captured when the request is accepted.
// - Requests during busy=1 are ignored.
// - rx_data updates at completion; done is high for one clk cycle.
// - reset aborts any active transfer and returns CS/SCK to idle.
module spi_master #(
    parameter integer CLKS_PER_HALF_BIT = 25 // Must be >= 1.
) (
    input  wire       clk,
    input  wire       reset,
    input  wire       start,
    input  wire [7:0] tx_data,
    input  wire       miso,
    output reg        sck,
    output wire       mosi,
    output reg        cs_n,        // Active-low slave select.
    output reg  [7:0] rx_data,
    output reg        busy,
    output reg        done
);
    localparam [1:0] IDLE = 2'd0, LOAD = 2'd1,
                     TRANSFER = 2'd2, FINISH = 2'd3;
    localparam integer DIV_WIDTH =
        (CLKS_PER_HALF_BIT > 1) ? $clog2(CLKS_PER_HALF_BIT) : 1;
    localparam integer DIV_LIMIT = CLKS_PER_HALF_BIT - 1;

    reg [1:0] state;
    reg [DIV_WIDTH-1:0] div_count; // Counts clk cycles per half SCK period.
    reg [2:0] bit_count;          // Current bit position: 0 through 7.
    reg [7:0] tx_latched;

    wire load_word;
    wire half_tick;
    wire sample_en;
    wire shift_en;
    wire [7:0] rx_word;

    assign load_word = (state == LOAD);
    assign half_tick = (state == TRANSFER) && (div_count == DIV_LIMIT);
    assign sample_en = half_tick && !sck;
    // The last falling edge only completes the transfer.
    assign shift_en = half_tick && sck && (bit_count != 3'd7);

    spi_tx u_tx (
        .clk(clk), .reset(reset), .load(load_word),
        .shift_en(shift_en), .data_in(tx_latched), .mosi(mosi)
    );

    spi_rx u_rx (
        .clk(clk), .reset(reset), .clear(load_word),
        .sample_en(sample_en), .miso(miso), .data_out(rx_word)
    );

    // One FSM controls both full-duplex directions and generates SCK.
    // SCK is an output signal, not an internal clock.
    always @(posedge clk or posedge reset) begin
        if (reset) begin
            state      <= IDLE;
            div_count  <= 0;
            bit_count  <= 0;
            tx_latched <= 0;
            sck        <= 0;
            cs_n       <= 1;
            rx_data    <= 0;
            busy       <= 0;
            done       <= 0;
        end else begin
            done <= 0;
            case (state)
                IDLE: begin
                    sck       <= 0;
                    cs_n      <= 1;
                    busy      <= 0;
                    div_count <= 0;
                    bit_count <= 0;
                    if (start) begin
                        tx_latched <= tx_data;
                        cs_n       <= 0;
                        busy       <= 1;
                        state      <= LOAD;
                    end
                end
                LOAD: begin
                    // Tx loads the first bit; Rx clears its shift register.
                    // Wait a full half-period before the first rising edge.
                    div_count <= 0;
                    state     <= TRANSFER;
                end
                TRANSFER: begin
                    if (half_tick) begin
                        div_count <= 0;
                        if (!sck) begin
                            sck <= 1; // Rx samples on this rising edge.
                        end else begin
                            sck <= 0; // Tx prepares the next bit.
                            if (bit_count == 3'd7)
                                state <= FINISH;
                            else
                                bit_count <= bit_count + 1'b1;
                        end
                    end else begin
                        div_count <= div_count + 1'b1;
                    end
                end
                FINISH: begin
                    // All eight input bits are already present in rx_word.
                    rx_data <= rx_word;
                    cs_n    <= 1;
                    busy    <= 0;
                    done    <= 1;
                    state   <= IDLE;
                end
                default: begin
                    state     <= IDLE;
                    div_count <= 0;
                    bit_count <= 0;
                    sck       <= 0;
                    cs_n      <= 1;
                    busy      <= 0;
                end
            endcase
        end
    end
endmodule
