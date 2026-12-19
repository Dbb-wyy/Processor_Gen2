// Registered external stimuli and observations for standalone timing only.
module system_shell #(parameter bit M_EN=0,C_EN=0,FETCH_QUEUE=0,SYS_EN=0, parameter string ROM_FILE="",RAM_FILE="")(
    input wire clk,rst_i,
    input wire [2:0] irq_i,
    input core_types_pkg::data_req_t dma_i,dbg_i,
    input wire debug_i,dma_take_i,dbg_take_i,
    input lite_pkg::apb_rsp_t q_i,
    output core_types_pkg::trace_t trace_o,
    output core_types_pkg::rsp_t dma_o,dbg_o,
    output logic dma_ready_o,dbg_ready_o,idle_o,
    output lite_pkg::apb_t p_o
);
    import core_types_pkg::*;
    logic [2:0] irq;
    logic rst,dma_take,dbg_take,debug_mode,idle;
    logic fetch_ready,inst_ready,cpu_ready,cpu_take,dma_ready,dbg_ready;
    fetch_req_t fetch;
    data_req_t cpu,dma,dbg;
    rsp_t inst,cpu_rsp,dma_rsp,dbg_rsp;
    trace_t t;
    lite_pkg::apb_t p;
    lite_pkg::apb_rsp_t q;
    always_ff @(posedge clk) begin
        irq<=irq_i;rst<=rst_i;dma<=dma_i;dbg<=dbg_i;q<=q_i;
        dma_take<=dma_take_i;dbg_take<=dbg_take_i;debug_mode<=debug_i;
        p_o<=p;dma_o<=dma_rsp;dbg_o<=dbg_rsp;trace_o<=t;
        dma_ready_o<=dma_ready;dbg_ready_o<=dbg_ready;idle_o<=idle;
    end
    core32 #(.SYS_EN(SYS_EN),.M_EN(M_EN),.C_EN(C_EN),.FETCH_QUEUE(FETCH_QUEUE)) core(.clk_i(clk),.rst_i(rst),.if_req_o(fetch),.if_req_ready_i(fetch_ready),
        .if_rsp_i(inst),.if_rsp_ready_o(inst_ready),.d_req_o(cpu),.d_req_ready_i(cpu_ready),
        .d_rsp_i(cpu_rsp),.d_rsp_ready_o(cpu_take),.msip_i(irq[0]),.mtip_i(irq[1]),.meip_i(irq[2]),
        .halt_req_i('0),.resume_req_i('0),.halted_o(),.resume_ack_o(),
        .dbg_req_i('0),.dbg_req_ready_o(),.dbg_rsp_o(),.dbg_rsp_ready_i('0),.trace_o(t));
    fabric #(.ROM_FILE(ROM_FILE),.RAM_FILE(RAM_FILE)) bus(.*);
endmodule
