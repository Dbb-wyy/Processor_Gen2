// Synchronous 1 us clock enable. RV32 code reads high-low-high and
// programs compare as low=~0, high, low to avoid transient deadlines.
module mtimer #(parameter int CLK_HZ=50000000)(
    input logic clk,rst,freeze,
    input lite_pkg::apb_t p,
    output lite_pkg::apb_rsp_t q,
    output logic msip,mtip
);
    import soc_map_pkg::*;
    localparam int DIV=CLK_HZ/1000000;
    localparam int W=DIV<=1 ? 1 : $clog2(DIV);
    initial if(DIV<1 || CLK_HZ%1000000!=0) $fatal(1,"integer MHz clock required");
    logic [W-1:0] phase;
    logic [63:0] mtime,compare_time;
    wire tick=phase==W'(DIV-1);
    wire wr=p.sel && p.enable && p.write && !q.err;
    always_comb begin
        q.ready=1;
        q.err=p.write && p.strb!=15;
        q.rdata=0;
        case(p.addr)
            MTIMER_TIME_LO_ADDR: q.rdata=mtime[31:0];
            MTIMER_TIME_HI_ADDR: q.rdata=mtime[63:32];
            MTIMER_CMP_LO_ADDR: q.rdata=compare_time[31:0];
            MTIMER_CMP_HI_ADDR: q.rdata=compare_time[63:32];
            MSIP_VALUE_ADDR: q.rdata={31'b0,msip};
            default: q.err=1;
        endcase
    end
    always_ff @(posedge clk) begin
        if(rst) begin
            phase<=0; mtime<=0; compare_time<='1;
            msip<=0; mtip<=0;
        end else if(!freeze) begin
            phase<=tick ? 0 : phase+1'b1;
            mtip<=mtime>=compare_time;
            if(wr && p.addr==MTIMER_TIME_LO_ADDR) mtime[31:0]<=p.wdata;
            else if(wr && p.addr==MTIMER_TIME_HI_ADDR) mtime[63:32]<=p.wdata;
            else if(tick) mtime<=mtime+1'b1;
            if(wr && p.addr==MTIMER_CMP_LO_ADDR) compare_time[31:0]<=p.wdata;
            if(wr && p.addr==MTIMER_CMP_HI_ADDR) compare_time[63:32]<=p.wdata;
            if(wr && p.addr==MSIP_VALUE_ADDR) msip<=p.wdata[0];
        end
    end
endmodule
