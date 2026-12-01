`timescale 1ns/1ps

module trace_tb;
    logic clk = 0, reset = 1, program_write = 0;
    logic [7:0] program_address = 0;
    logic [26:0] program_data = 0;
    wire [7:0] pc, write_address;
    wire halted, write_enable, write_data;
    logic [26:0] image [0:255];
`ifdef GATE_LEVEL
    logic [255:0] observed_ram = 0;
`endif
    onegate_fpga dut (.*);
    always #5 clk = ~clk;

    initial begin
        string image_path, vector_path;
        integer vectors, count, cycle;
        logic [26:0] word;
        logic [7:0] pc_before, pc_after, link_after, address;
        logic we, data, halt_after;
        logic [31:0] windows;
        logic [255:0] ram;
        if (!$value$plusargs("image=%s", image_path) ||
            !$value$plusargs("vectors=%s", vector_path))
            $fatal(1, "Specify +image and +vectors");
        $readmemh(image_path, image);
        for (int i = 0; i < 256; i++) begin
            @(negedge clk);
            program_write = 1; program_address = i[7:0]; program_data = image[i];
            @(posedge clk); #1;
        end
        @(negedge clk); program_write = 0; reset = 0;
        vectors = $fopen(vector_path, "r");
        if (!vectors) $fatal(1, "Cannot open vectors");
        cycle = 0;
        count = $fscanf(vectors, "%h %h %h %h %h %h %h %h %h %h\n",
            word, pc_before, we, address, data, pc_after, link_after, windows, ram, halt_after);
        while (count == 10) begin
            #1;
            if (pc !== pc_before || write_enable !== we)
                $fatal(1, "Before cycle %0d: PC=%h WE=%b", cycle, pc, write_enable);
`ifndef GATE_LEVEL
            if (dut.instruction !== word) $fatal(1, "Fetched instruction mismatch");
`endif
            if (we && (write_address !== address || write_data !== data))
                $fatal(1, "Write mismatch at cycle %0d", cycle);
`ifdef GATE_LEVEL
            // Observe netlist writes; RTL-only internal names do not survive synthesis.
            if (write_enable) observed_ram[write_address] = write_data;
`endif
            @(posedge clk); #1;
`ifndef GATE_LEVEL
            if (pc !== pc_after || dut.core.link !== link_after ||
                dut.core.data_bits !== ram || halted !== halt_after)
                $fatal(1, "After cycle %0d: PC=%h expected=%h LINK=%h RAM=%h expectedRAM=%h",
                    cycle, pc, pc_after, dut.core.link, dut.core.data_bits, ram);
            for (int i = 0; i < 8; i++)
                if (dut.core.argument_row[i] !== windows[i*4 +: 4])
                    $fatal(1, "Window slot %0d mismatch at cycle %0d", i, cycle);
`else
            if (pc !== pc_after || observed_ram !== ram || halted !== halt_after)
                $fatal(1, "Gate-level mismatch after cycle %0d: PC=%h expected=%h", cycle, pc, pc_after);
`endif
            cycle++;
            @(negedge clk);
            count = $fscanf(vectors, "%h %h %h %h %h %h %h %h %h %h\n",
                word, pc_before, we, address, data, pc_after, link_after, windows, ram, halt_after);
        end
        if (count != -1 || cycle == 0) $fatal(1, "Malformed/empty vectors: %0d", count);
        $fclose(vectors);
        $display("PASS trace: %0d clock edges, all RAM/control/window states match", cycle);
        $finish;
    end
    initial begin #1000000; $fatal(1, "Simulation timeout"); end
endmodule
