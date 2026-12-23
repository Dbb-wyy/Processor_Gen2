module pwm_timer #(parameter logic [31:0] BASE=soc_map_pkg::TIMER0_BASE)(
    input logic clk,rst,freeze,
    input lite_pkg::apb_t p,
    output lite_pkg::apb_rsp_t q,
    output logic [1:0] pwm,
    output logic irq
);
    import soc_map_pkg::*;
    wire [31:0] addr=p.addr-BASE+TIMER0_BASE;
    logic [4:0] ctrl;
    logic [15:0] psc,phase;
    logic [31:0] count,top,a,b;
    logic flag;
    wire wr=p.sel && p.enable && p.write && !q.err;
    assign pwm={ctrl[3] && count<b,ctrl[2] && count<a} & {2{ctrl[0]}};
    assign irq=ctrl[1] && flag;
    always_comb begin
        q='{ready:1,err:p.write && p.strb!=15,rdata:0};
        case(addr)
            TIMER0_CTRL_ADDR: q.rdata[4:0]=ctrl;
            TIMER0_PSC_ADDR: q.rdata[15:0]=psc;
            TIMER0_TOP_ADDR: q.rdata=top;
            TIMER0_CMPA_ADDR: q.rdata=a;
            TIMER0_CMPB_ADDR: q.rdata=b;
            TIMER0_COUNT_ADDR: begin q.rdata=count; q.err=p.write; end
            TIMER0_FLAG_ADDR: q.rdata[0]=flag;
            default: q.err=1;
        endcase
    end
    always_ff @(posedge clk) begin
        if(rst) begin
            ctrl<=0; psc<=0; phase<=0; count<=0; top<='1; a<=0; b<=0; flag<=0;
        end else begin
            if(wr) case(addr)
                TIMER0_PSC_ADDR: psc<=p.wdata[15:0];
                TIMER0_TOP_ADDR: top<=p.wdata;
                TIMER0_CMPA_ADDR: a<=p.wdata;
                TIMER0_CMPB_ADDR: b<=p.wdata;
                TIMER0_FLAG_ADDR: if(p.wdata[0]) flag<=0;
                default: ;
            endcase
            if(wr && addr==TIMER0_CTRL_ADDR) begin
                ctrl<=p.wdata[4:0]; phase<=0; count<=0;
            end else if(ctrl[0] && !freeze) begin
                if(phase>=psc) begin
                    phase<=0;
                    if(count>=top) begin
                        flag<=1; count<=0;
                        if(ctrl[4]) ctrl[0]<=0;
                    end else count<=count+1'b1;
                end else phase<=phase+1'b1;
            end
        end
    end
endmodule
