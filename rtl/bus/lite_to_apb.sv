// Independent holding slots for AW, W and AR. All AXI outputs registered
// or derived solely from registers. One APB access at a time.
module lite_to_apb(
    input logic clk,rst,
    input lite_pkg::master_t m,
    output lite_pkg::slave_t s,
    output lite_pkg::apb_t p,
    input lite_pkg::apb_rsp_t q
);
    typedef enum logic [2:0] {IDLE,SETUP,ACCESS,BRESP,RRESP} state_t;
    state_t state;
    logic aw,w,ar,wr,err,last_write;
    logic [31:0] wa,ra,wd,rd;
    logic [3:0] be;
    logic [2:0] wp,rp;
    always_comb begin
        s='0;
        s.awready=!aw;
        s.wready=!w;
        s.arready=!ar;
        s.bvalid=state==BRESP;
        s.rvalid=state==RRESP;
        s.bresp=err ? 2'b10 : 0;
        s.rresp=s.bresp;
        s.rdata=rd;
        p.sel=state==SETUP || state==ACCESS;
        p.enable=state==ACCESS;
        p.write=wr;
        p.addr=wr ? wa : ra;
        p.strb=wr ? be : 0;
        p.wdata=wr ? wd : 0;
        p.prot=wr ? wp : rp;
        if(rst) begin s='0; p='0; end
    end
    always_ff @(posedge clk) begin
        if(rst) begin
            aw<=0; w<=0; ar<=0; last_write<=0;
            state<=IDLE;
        end else begin
            if(m.awvalid && s.awready) begin wa<=m.awaddr;wp<=m.awprot;aw<=1;end
            if(m.wvalid && s.wready) begin wd<=m.wdata;be<=m.wstrb;w<=1;end
            if(m.arvalid && s.arready) begin ra<=m.araddr;rp<=m.arprot;ar<=1;end
            case(state)
                IDLE: if((aw && w) || ar) begin
                    wr<=aw && w && (!ar || !last_write);
                    state<=SETUP;
                end
                SETUP: state<=ACCESS;
                ACCESS: if(q.ready) begin
                    err<=q.err;
                    rd<=q.rdata;
                    last_write<=wr;
                    state<=wr ? BRESP : RRESP;
                end
                BRESP: if(m.bready) begin aw<=0;w<=0;state<=IDLE;end
                RRESP: if(m.rready) begin ar<=0;state<=IDLE;end
                default: state<=IDLE;
            endcase
        end
    end
endmodule
