// Measurement only: force all fabric paths to start/end at real registers.
// Not an elastic adapter and never instantiated by the SoC.
module timing_shell #(
    parameter string ROM_FILE="", RAM_FILE=""
)(
    input wire clk,
    input wire [282:0] source_bits,
    output logic [214:0] sink_bits
);
    import core_types_pkg::*;
    logic rst,debug_mode,inst_ready,cpu_take,dma_take,dbg_take;
    logic fetch_ready,cpu_ready,dma_ready,dbg_ready,idle;
    data_req_t cpu,dma,dbg;
    fetch_req_t fetch;
    rsp_t inst,cpu_rsp,dma_rsp,dbg_rsp;
    lite_pkg::apb_t p;
    lite_pkg::apb_rsp_t q;
    always_ff @(posedge clk) begin
        {rst,debug_mode,inst_ready,cpu_take,dma_take,dbg_take,
         cpu,dma,dbg,fetch,q} <= source_bits;
        sink_bits <= {fetch_ready,cpu_ready,dma_ready,dbg_ready,idle,
                      inst,cpu_rsp,dma_rsp,dbg_rsp,p};
    end
    fabric #(.ROM_FILE(ROM_FILE),.RAM_FILE(RAM_FILE)) dut(.*);
endmodule
