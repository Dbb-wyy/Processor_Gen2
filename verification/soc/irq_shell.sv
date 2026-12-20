// External test pins are registered. All 32 interrupt paths are live.
module irq_shell #(parameter string ROM_FILE="",RAM_FILE="")(
    input logic clk,rst_i,
    input logic [31:0] sources_i,
    output logic tx_o,
    output core_types_pkg::trace_t trace_o
);
    core_types_pkg::trace_t trace;
    logic rst,tx;
    logic [31:0] sources;
    always_ff @(posedge clk) begin
        rst<=rst_i; sources<=sources_i; tx_o<=tx; trace_o<=trace;
    end
    mini_soc #(.ROM_FILE(ROM_FILE),.RAM_FILE(RAM_FILE),.MACHINE(1),.CLK_HZ(100000000))
        soc(.uart_rx_i(1'b1),.uart_tx_o(tx),.*);
endmodule
