`timescale 1ns/1ps

// Board-independent FPGA wrapper. All host inputs are synchronous to clk.
// Hold reset high while loading; writes during execution are ignored.
module onegate_fpga #(
    parameter PROGRAM_FILE = ""
) (
    input wire clk,
    input wire reset,
    input wire program_write,
    input wire [7:0] program_address,
    input wire [26:0] program_data,
    output wire [7:0] pc,
    output wire halted,
    output wire write_enable,
    output wire [7:0] write_address,
    output wire write_data
);
    // Asynchronous instruction fetch is required by this single-cycle design.
    // This is not a synchronous block-RAM interface.
    logic [26:0] program_memory [0:255];
    wire [26:0] instruction = program_memory[pc];

    initial begin
        for (int address = 0; address < 256; address++)
            program_memory[address] = 27'b0; // Unused words HALT.
        if (PROGRAM_FILE != "")
            $readmemh(PROGRAM_FILE, program_memory);
    end

    always @(posedge clk)
        if (reset && program_write)
            program_memory[program_address] <= program_data;

    onegate_core core (.*);
endmodule
