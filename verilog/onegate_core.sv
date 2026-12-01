`timescale 1ns/1ps

module onegate_core (
    input  logic        clk,
    input  logic        reset,
    input  logic [26:0] instruction,
    output logic [7:0]  pc,
    output logic        halted,
    output logic        write_enable,
    output logic [7:0]  write_address,
    output logic        write_data
);
    localparam logic [2:0] HALT = 3'b000, NAND = 3'b001,
                           NAND_RET = 3'b010, CALL = 3'b011, ARGS = 3'b100;

    logic [255:0] data_bits;
    logic [7:0] link;
    logic [3:0] argument_row [0:7];
    wire [2:0] opcode = instruction[26:24];
    wire [7:0] read_a = bit_address(instruction[7:0]);
    wire [7:0] read_b = bit_address(instruction[15:8]);

    // Digital starts with zeroed cells. On an FPGA this is power-up state.
    initial data_bits = '0;

    function automatic [7:0] bit_address(input logic [7:0] address);
        if (address[7:6] == 2'b11)
            bit_address = {1'b0, argument_row[address[5:3]], address[2:0]};
        else
            bit_address = address;
    endfunction

    assign halted = opcode == HALT;
    assign write_enable = !reset && (opcode == NAND || opcode == NAND_RET);
    assign write_address = bit_address(instruction[23:16]);
    onegate_alu alu (
        .a(data_bits[read_a]), .b(data_bits[read_b]), .result(write_data)
    );

    // FPGA configuration initializes data_bits; reset preserves stored data.
    // Use always here because initial power-up state is a separate process.
    always @(posedge clk) begin
        if (write_enable)
            data_bits[write_address] <= write_data;
    end

    always_ff @(posedge clk) begin
        if (reset) begin
            pc <= '0;
            link <= '0;
            for (int slot = 0; slot < 8; slot++)
                argument_row[slot] <= '0;
        end else begin
            case (opcode)
                NAND: pc <= pc + 8'd1;
                NAND_RET: pc <= link;
                CALL: begin
                    link <= pc + 8'd1;
                    pc <= instruction[23:16];
                    for (int slot = 0; slot < 4; slot++)
                        argument_row[slot] <= instruction[4 * slot +: 4];
                end
                ARGS: begin
                    pc <= pc + 8'd1;
                    for (int slot = 0; slot < 4; slot++)
                        argument_row[slot + 4] <= instruction[4 * slot +: 4];
                end
                HALT: ;
                // Digital enables PC counting for every non-HALT opcode.
                // Reserved words have no RAM/window/LINK side effects.
                default: pc <= pc + 8'd1;
            endcase
        end
    end
endmodule
