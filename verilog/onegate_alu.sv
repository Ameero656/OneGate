`timescale 1ns/1ps

// Digital/ALU.dig: two one-bit inputs, one combinational NAND output.
module onegate_alu (
    input wire a,
    input wire b,
    output wire result
);
    assign result = ~(a & b);
endmodule
