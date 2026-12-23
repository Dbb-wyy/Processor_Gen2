module gpio32(
    input logic clk,rst,
    input lite_pkg::apb_t p,
    output lite_pkg::apb_rsp_t q,
    input logic [31:0] pins,
    output logic [31:0] dout,oe,
    output logic irq
);
    import soc_map_pkg::*;
    (* ASYNC_REG="TRUE" *) logic [31:0] meta,sync;
    logic [31:0] prev,rise,fall,pending;
    wire [31:0] edges=(rise & sync & ~prev) | (fall & ~sync & prev);
    wire wr=p.sel && p.enable && p.write && !q.err;
    assign irq=|pending;
    always_comb begin
        q='{ready:1,err:p.write && p.strb!=15,rdata:0};
        case(p.addr)
            GPIO_IN_ADDR: begin q.rdata=sync; q.err=p.write; end
            GPIO_OUT_ADDR: q.rdata=dout;
            GPIO_OE_ADDR: q.rdata=oe;
            GPIO_SET_ADDR,GPIO_CLR_ADDR: if(!p.write) q.err=1;
            GPIO_RISE_ADDR: q.rdata=rise;
            GPIO_FALL_ADDR: q.rdata=fall;
            GPIO_PENDING_ADDR: q.rdata=pending;
            default: q.err=1;
        endcase
    end
    always_ff @(posedge clk) begin
        if(rst) begin
            meta<=0; sync<=0; prev<=0; rise<=0; fall<=0;
            pending<=0; dout<=0; oe<=0;
        end else begin
            meta<=pins; sync<=meta; prev<=sync;
            pending<=edges | (pending & ~(wr && p.addr==GPIO_PENDING_ADDR ? p.wdata : 0));
            if(wr) case(p.addr)
                GPIO_OUT_ADDR: dout<=p.wdata;
                GPIO_OE_ADDR: oe<=p.wdata;
                GPIO_SET_ADDR: dout<=dout | p.wdata;
                GPIO_CLR_ADDR: dout<=dout & ~p.wdata;
                GPIO_RISE_ADDR: rise<=p.wdata;
                GPIO_FALL_ADDR: fall<=p.wdata;
                default: ;
            endcase
        end
    end
endmodule
