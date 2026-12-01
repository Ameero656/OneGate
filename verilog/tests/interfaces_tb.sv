`timescale 1ns/1ps

module interfaces_tb;
    logic clk = 0, reset = 1, program_write = 0;
    logic [7:0] program_address = 0;
    logic [26:0] program_data = 0;
    wire [7:0] pc, write_address;
    wire halted, write_enable, write_data;
    logic a = 0, b = 0;
    wire result;
    logic boot_reset = 1;
    wire boot_halted;
    onegate_alu alu (.*);
    onegate_fpga dut (.*);
    onegate_fpga #(.PROGRAM_FILE("verilog/tests/boot.mem")) boot (
        .clk(clk), .reset(boot_reset), .program_write(1'b0),
        .program_address(8'b0), .program_data(27'b0), .halted(boot_halted),
        .pc(), .write_enable(), .write_address(), .write_data()
    );
    always #5 clk = ~clk;

    task automatic load(input logic [7:0] address, input logic [26:0] word);
        @(negedge clk); program_write = 1; program_address = address; program_data = word;
        @(posedge clk); #1;
    endtask

    initial begin
        logic [255:0] retained;
        for (int bits = 0; bits < 4; bits++) begin
            {a, b} = bits[1:0]; #1;
            if (result !== (bits != 3)) $fatal(1, "ALU truth table failed");
        end
        #2;
        if (!halted || dut.core.data_bits !== 256'b0)
            $fatal(1, "Default program/data initialization failed");
        load(0, 27'h1010000); // Constant one.
        load(1, 27'h30a1234); // CALL 0x0a, load argument slots.
        load(2, 27'h0000000);
        load(10, 27'h1200000);
        load(11, 27'h2210000);
        @(negedge clk); program_write = 0; reset = 0;
        @(posedge clk); #1;
        if (pc !== 8'd1 || dut.core.data_bits[1] !== 1'b1)
            $fatal(1, "Program upload/execution failed");
        @(posedge clk); #1;
        if (pc !== 8'd10 || dut.core.link !== 8'd2 || dut.core.argument_row[0] !== 4'd4)
            $fatal(1, "CALL setup failed");
        retained = dut.core.data_bits;
        @(negedge clk); reset = 1; #1;
        if (write_enable !== 1'b0) $fatal(1, "Reset must inhibit RAM writes");
        @(posedge clk); #1;
        if (pc !== 0 || dut.core.link !== 0 || dut.core.data_bits !== retained)
            $fatal(1, "Reset must clear control and preserve RAM");
        for (int slot = 0; slot < 8; slot++)
            if (dut.core.argument_row[slot] !== 0) $fatal(1, "Reset window mismatch");
        @(negedge clk);
        reset = 0; program_write = 1; program_address = 0; program_data = 0;
        @(posedge clk); #1;
        if (dut.program_memory[0] !== 27'h1010000 || pc !== 1)
            $fatal(1, "Program writes must be ignored outside reset");
        @(negedge clk); program_write = 0; boot_reset = 0;
        @(posedge clk); #1;
        if (!boot_halted || boot.core.data_bits[1] !== 1'b1)
            $fatal(1, "PROGRAM_FILE initialization failed");
        $display("PASS interfaces: ALU truth table, boot file, reset, RAM retention, program loading/write protection");
        $finish;
    end
    initial begin #10000; $fatal(1, "Interface test timeout"); end
endmodule
