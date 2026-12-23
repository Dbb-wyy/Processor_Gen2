// CPU routes either to local memory or to MMIO. Tag the prior transaction
// until consumed. The new request may target a different device on that edge.
module fabric #(
    parameter string ROM_FILE="", RAM_FILE="",
    parameter bit BYPASS=0, EARLY_GRANT=0
)(
    input logic clk,rst,debug_mode,
    input core_types_pkg::fetch_req_t fetch,
    output logic fetch_ready,
    output core_types_pkg::rsp_t inst,
    input logic inst_ready,
    input core_types_pkg::data_req_t cpu,dma,dbg,
    output logic cpu_ready,dma_ready,dbg_ready,
    output core_types_pkg::rsp_t cpu_rsp,dma_rsp,dbg_rsp,
    input logic cpu_take,dma_take,dbg_take,
    output lite_pkg::apb_t p,
    input lite_pkg::apb_rsp_t q,
    output logic idle
);
    import soc_map_pkg::*;
    import core_types_pkg::*;
    data_req_t local_req,io_req,tx;
    rsp_t local_rsp,io_rsp,rx;
    logic tx_ready,rx_ready,local_ready,local_take,io_ready,io_take,mem_idle;
    logic pending,was_io;
    // Decode windows in parallel. Keep payload independent of admission.
    wire io=(cpu.addr>=APB_BASE && cpu.addr<APB_BASE+APB_SIZE) ||
            (cpu.addr>=PLIC_BASE && cpu.addr<PLIC_BASE+PLIC_SIZE);
    wire space=!pending || (cpu_take && cpu_rsp.valid);
    always_comb begin
        local_req=cpu;
        io_req=cpu;
        local_req.valid=cpu.valid && !debug_mode && !io && space;
        io_req.valid=cpu.valid && !debug_mode && io && space;
    end
    assign cpu_ready=space && !debug_mode && (io ? io_ready : local_ready);
    assign cpu_rsp=pending ? (was_io ? io_rsp : local_rsp) : '0;
    assign io_take=cpu_take && pending && was_io;
    assign local_take=cpu_take && pending && !was_io;
    assign idle=mem_idle && !pending && !io_req.valid;
    always_ff @(posedge clk) begin
        if(rst) begin pending<=0;was_io<=0; end
        else if(space) begin
            pending<=cpu.valid && cpu_ready;
            was_io<=io;
        end
    end
    ram_arbiter #(.EARLY_GRANT(EARLY_GRANT)) arb(.cpu(local_req),.cpu_ready(local_ready),.cpu_rsp(local_rsp),.cpu_take(local_take),
                    .idle(mem_idle),.*);
    local_memory #(.ROM_FILE(ROM_FILE),.RAM_FILE(RAM_FILE)) mem(
        .data(tx),.data_ready(tx_ready),.resp(rx),.resp_ready(rx_ready),.*);
    if(!BYPASS) begin : full
        lite_pkg::master_t m;
        lite_pkg::slave_t s;
        lite_master host(.req(io_req),.ready(io_ready),.rsp(io_rsp),.take(io_take),.*);
        lite_to_apb bridge(.*);
    end else begin : direct
        typedef enum logic [1:0] {FREE,SETUP,ACCESS,REPLY} state_t;
        state_t state;
        data_req_t hold;
        rsp_t result;
        assign io_ready=!rst && state==FREE;
        assign io_rsp=state==REPLY && !rst ? result : '0;
        assign p.sel=!rst && (state==SETUP || state==ACCESS);
        assign p.enable=!rst && state==ACCESS;
        assign p.write=hold.write;
        assign p.addr=hold.addr;
        assign p.prot=3'b001;
        assign p.strb=hold.write ? hold.be : 4'b0;
        assign p.wdata=hold.wdata;
        always_ff @(posedge clk) begin
            if(rst) state<=FREE;
            else case(state)
                FREE: if(io_req.valid) begin
                    hold<=io_req;
                    if(io_req.be!=15 || io_req.addr[1:0]!=0) begin
                        result<={1'b1,1'b1,32'd0};
                        state<=REPLY;
                    end else state<=SETUP;
                end
                SETUP: state<=ACCESS;
                ACCESS: if(q.ready) begin
                    result<={1'b1,q.err,hold.write ? 32'b0 : q.rdata};
                    state<=REPLY;
                end
                REPLY: if(io_take) state<=FREE;
            endcase
        end
    end
endmodule
