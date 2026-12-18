// MMIO currently exposes aligned 32-bit registers only. Reject narrow reads
// before AXI4-Lite, since AR cannot carry byte enables.
module lite_master(
    input logic clk,rst,
    input core_types_pkg::data_req_t req,
    output logic ready,
    output core_types_pkg::rsp_t rsp,
    input logic take,
    output lite_pkg::master_t m,
    input lite_pkg::slave_t s
);
    import soc_map_pkg::*;
    typedef enum logic [2:0] {IDLE,WRITE,READ,BRESP,RRESP,ERROR} state_t;
    state_t state;
    logic aw,w;
    logic [31:0] addr,value;
    wire mapped=(req.addr-APB_BASE)<APB_SIZE || (req.addr-PLIC_BASE)<PLIC_SIZE;
    assign ready=!rst && state==IDLE;
    always_comb begin
        m='0;
        m.awaddr=addr;
        m.araddr=addr;
        m.awprot=3'b001;
        m.arprot=3'b001;
        m.wstrb=4'hf;
        m.wdata=value;
        m.awvalid=state==WRITE && aw;
        m.wvalid=state==WRITE && w;
        m.arvalid=state==READ;
        m.bready=state==BRESP && take;
        m.rready=state==RRESP && take;
        rsp='0;
        case(state)
            BRESP: rsp={s.bvalid,s.bresp!=0,32'd0};
            RRESP: rsp={s.rvalid,s.rresp!=0,s.rdata};
            ERROR: rsp={1'b1,1'b1,32'd0};
            default: ;
        endcase
        if(rst) begin m='0; rsp='0; end
    end
    always_ff @(posedge clk) begin
        if(rst) state<=IDLE;
        else case(state)
            IDLE: if(req.valid) begin
                addr<=req.addr;
                value<=req.wdata;
                aw<=1;
                w<=1;
                if(!mapped || req.be!=15 || req.addr[1:0]!=0) state<=ERROR;
                else state<=req.write ? WRITE : READ;
            end
            WRITE: begin
                if(s.awready) aw<=0;
                if(s.wready) w<=0;
                if((!aw || s.awready) && (!w || s.wready)) state<=BRESP;
            end
            READ: if(s.arready) state<=RRESP;
            default: if(take && rsp.valid) state<=IDLE;
        endcase
    end
endmodule
