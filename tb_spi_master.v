`timescale 1ns/1ps

// Self-checking SPI Mode 0 testbench.
// The slave model responds to actual CS/SCK edges, independently of the DUT FSM.
// This file is for simulation only; do not synthesize it in Quartus.
module tb_spi_master;
    parameter integer CLKS_PER_HALF_BIT = 25;
    localparam integer CLK_PERIOD_NS = 20; // 50 MHz.

    reg clk = 0;
    reg reset = 1;
    reg start = 0;
    reg [7:0] tx_data = 0;
    reg miso = 0;
    wire sck, mosi, cs_n, busy, done;
    wire [7:0] rx_data;

    reg [7:0] slave_reply = 0;
    reg [7:0] slave_received = 0;
    integer slave_bits = 0;
    integer sck_edges = 0;
    time previous_sck_edge;
    reg previous_done = 0;
    integer errors = 0;
    integer transfers = 0;
    integer k;
    reg [7:0] pattern;

    spi_master #(.CLKS_PER_HALF_BIT(CLKS_PER_HALF_BIT)) dut (
        .clk(clk), .reset(reset), .start(start), .tx_data(tx_data),
        .miso(miso), .sck(sck), .mosi(mosi), .cs_n(cs_n),
        .rx_data(rx_data), .busy(busy), .done(done)
    );

    always #(CLK_PERIOD_NS / 2) clk = ~clk;

    task check;
        input condition;
        input [8*100-1:0] message;
        begin
            if (condition !== 1'b1) begin
                errors = errors + 1;
                $display("FAIL at %0t: %0s", $time, message);
            end
        end
    endtask

    // Behavioral slave: sample MOSI on rising edges, update MISO on falling.
    // A rising CS aborts the model, including reset during a transfer.
    always @(negedge cs_n) begin : slave_transaction
        integer bit_index;
        reg [7:0] response;
        response = slave_reply;
        slave_received = 0;
        slave_bits = 0;
        sck_edges = 0;
        miso = response[7]; // First bit must precede the first rising edge.
        for (bit_index = 7; bit_index >= 0; bit_index = bit_index - 1) begin
            @(posedge sck or posedge cs_n);
            if (cs_n)
                disable slave_transaction;
            slave_received = {slave_received[6:0], mosi};
            slave_bits = slave_bits + 1;
            @(negedge sck or posedge cs_n);
            if (cs_n)
                disable slave_transaction;
            if (bit_index > 0)
                miso = response[bit_index-1];
            else
                miso = 0;
        end
    end

    always @(posedge cs_n)
        miso = 0;

    // Check every active half-period, rather than only the final data.
    always @(sck) begin
        if ((reset === 1'b0) && (cs_n === 1'b0)) begin
            if (sck_edges != 0)
                check(($time - previous_sck_edge) ==
                      CLKS_PER_HALF_BIT * CLK_PERIOD_NS,
                      "SCK half-period is incorrect");
            previous_sck_edge = $time;
            sck_edges = sck_edges + 1;
        end
    end

    // In Mode 0 MOSI must be stable throughout the high phase.
    always @(mosi) begin
        if ((reset === 1'b0) && (cs_n === 1'b0) && (sck === 1'b1))
            check(1'b0, "MOSI changed while SCK was high");
    end

    // Observe registered outputs after nonblocking assignments settle.
    always @(posedge clk) begin
        #1;
        if (reset)
            previous_done = 0;
        else begin
            check(!(done && previous_done), "done lasted more than one clk cycle");
            previous_done = done;
        end
    end

    task transfer_byte;
        input [7:0] outgoing;
        input [7:0] response;
        input inject_busy_request;
        begin
            wait (busy == 0);
            @(negedge clk);
            tx_data = outgoing;
            slave_reply = response;
            start = 1;
            @(negedge clk);
            start = 0;
            // Changing input after acceptance must not corrupt the transfer.
            tx_data = ~outgoing;
            if (inject_busy_request) begin
                repeat (3) @(posedge sck);
                @(negedge clk);
                start = 1;
                @(negedge clk);
                start = 0;
            end
            wait (done == 1);
            #1;
            check(slave_received === outgoing, "Slave received incorrect MOSI byte");
            check(rx_data === response, "Master received incorrect MISO byte");
            check(slave_bits == 8, "Transfer did not contain eight sampled bits");
            check(sck_edges == 16, "Transfer did not contain sixteen SCK edges");
            check(cs_n === 1'b1, "CS did not return to idle");
            check(sck === 1'b0, "SCK did not return to Mode 0 idle");
            check(busy === 1'b0, "busy remained asserted after completion");
            transfers = transfers + 1;
            $display("TRANSFER %0d: MOSI=%02h, MISO=%02h, received=%02h",
                     transfers, outgoing, response, rx_data);
        end
    endtask

    initial begin
        repeat (4) @(negedge clk);
        reset = 0;
        #1;
        check(cs_n === 1'b1 && sck === 1'b0 && busy === 1'b0 &&
              done === 1'b0 && rx_data === 8'h00, "Initial reset state is incorrect");

        transfer_byte(8'h00, 8'hFF, 0);
        transfer_byte(8'hFF, 8'h00, 0);
        transfer_byte(8'hAA, 8'h55, 0);
        transfer_byte(8'h55, 8'hAA, 0);
        transfer_byte(8'hA5, 8'h3C, 0);
        transfer_byte(8'h3C, 8'hA5, 1); // start while busy must be ignored.

        // Additional non-symmetric patterns, with consecutive transactions.
        for (k = 0; k < 8; k = k + 1) begin
            pattern = 8'h13 + k * 8'h1D;
            transfer_byte(pattern, pattern ^ 8'hB6, 0);
        end
        repeat (10) @(negedge clk);
        check(busy === 1'b0 && cs_n === 1'b1,
              "Unexpected extra transfer after busy request");

        // Abort a partly completed transfer, then verify recovery.
        @(negedge clk);
        tx_data = 8'h96;
        slave_reply = 8'h69;
        start = 1;
        @(negedge clk);
        start = 0;
        repeat (3) @(posedge sck);
        @(negedge clk);
        reset = 1;
        #1;
        check(cs_n === 1'b1 && sck === 1'b0 && busy === 1'b0 &&
              done === 1'b0 && rx_data === 8'h00,
              "Reset did not abort the active transfer");
        repeat (3) @(negedge clk);
        reset = 0;
        transfer_byte(8'h81, 8'h42, 0);
        repeat (3) @(negedge clk);

        if (errors == 0)
            $display("PASS: %0d complete transfers; timing, busy and reset checks passed. Divider=%0d",
                     transfers, CLKS_PER_HALF_BIT);
        else
            $display("FAIL: %0d errors", errors);
        $finish;
    end

    // Watchdog also makes a stalled DUT a visible test failure.
    initial begin
        #1000000;
        errors = errors + 1;
        $display("FAIL: simulation timeout");
        $finish;
    end
endmodule
