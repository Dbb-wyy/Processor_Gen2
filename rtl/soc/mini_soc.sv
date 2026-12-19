module mini_soc #(parameter string ROM_FILE="", RAM_FILE="")(
    input logic clk,rst,
    output logic uart_tx_o,
    output core_types_pkg::trace_t trace
);
    import core_types_pkg::*;
    logic fetch_ready,inst_ready,cpu_ready,cpu_take;
    fetch_req_t fetch;
    data_req_t cpu;
    rsp_t inst,cpu_rsp;
    lite_pkg::apb_t p;
    lite_pkg::apb_rsp_t q;
    core32 core(.clk_i(clk),.rst_i(rst),.if_req_o(fetch),.if_req_ready_i(fetch_ready),
        .if_rsp_i(inst),.if_rsp_ready_o(inst_ready),.d_req_o(cpu),.d_req_ready_i(cpu_ready),
        .d_rsp_i(cpu_rsp),.d_rsp_ready_o(cpu_take),.msip_i('0),.mtip_i('0),.meip_i('0),
        .halt_req_i('0),.resume_req_i('0),.halted_o(),.resume_ack_o(),
        .dbg_req_i('0),.dbg_req_ready_o(),.dbg_rsp_o(),.dbg_rsp_ready_i('0),.trace_o(trace));
    fabric #(.ROM_FILE(ROM_FILE),.RAM_FILE(RAM_FILE)) bus(
        .debug_mode(1'b0),.dma('0),.dbg('0),.dma_ready(),.dbg_ready(),
        .dma_rsp(),.dbg_rsp(),.dma_take(1'b0),.dbg_take(1'b0),.idle(),.*);
    uart_tx serial(.tx(uart_tx_o),.*);
endmodule
