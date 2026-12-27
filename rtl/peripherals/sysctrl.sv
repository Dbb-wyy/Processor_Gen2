// External reset clears the cause. Internal reset retains it for the next boot.
module sysctrl(
    input logic clk,external_rst,halted,
    input logic [2:0] boot_mode,
    output logic boot_mode_take,
    input lite_pkg::apb_t p,
    output lite_pkg::apb_rsp_t q,
    output logic rst,
    output logic [1:0] freeze_timer
);
    import soc_map_pkg::*;
    logic [31:0] load,count;
    logic [2:0] cause,freeze;
    logic pulse,bootsel;
    wire wr=p.sel && p.enable && p.write && !q.err;
    wire kick=wr && p.addr==WDT_KEY_ADDR;
    wire soft_reset=wr && p.addr==SYSCTRL_RESET_ADDR;
    wire run=!(halted && freeze[2]);
    wire timeout=run && count==1 && !kick;
    assign rst=external_rst || pulse;
    assign freeze_timer=freeze[1:0] & {2{halted}};
    assign boot_mode_take=!rst && p.sel && p.enable && !p.write && p.addr==SYSCTRL_BOOTMODE_ADDR;
    always_comb begin
        q='{ready:1,err:p.write && p.strb!=15,rdata:0};
        case(p.addr)
            SYSCTRL_BOOTSEL_ADDR: q.rdata[0]=bootsel;
            SYSCTRL_BOOTMODE_ADDR: begin q.rdata[2:0]=boot_mode; q.err=p.write; end
            SYSCTRL_CAUSE_ADDR: begin q.rdata[2:0]=cause; q.err=p.write; end
            SYSCTRL_FREEZE_ADDR: q.rdata[2:0]=freeze;
            SYSCTRL_RESET_ADDR: if(!p.write || p.wdata!=32'h52535421) q.err=1;
            WDT_LOAD_ADDR: begin
                q.rdata=load;
                if(p.write && count!=0) q.err=1;
            end
            WDT_KEY_ADDR: if(!p.write || p.wdata!=32'ha55a || load==0) q.err=1;
            WDT_COUNT_ADDR: begin q.rdata=count; q.err=p.write; end
            default: q.err=1;
        endcase
    end
    always_ff @(posedge clk) begin
        pulse<=!rst && (timeout || soft_reset);
        if(external_rst || timeout) bootsel<=0;
        else if(wr && p.addr==SYSCTRL_BOOTSEL_ADDR) bootsel<=p.wdata[0];
        if(external_rst) cause<=1;
        else if(!rst && timeout) cause<=4;
        else if(!rst && soft_reset) cause<=2;
        if(rst) begin
            freeze<=7; load<=0; count<=0;
        end else begin
            if(wr && p.addr==SYSCTRL_FREEZE_ADDR) freeze<=p.wdata[2:0];
            if(wr && p.addr==WDT_LOAD_ADDR) load<=p.wdata;
            if(kick) count<=load;
            else if(run && count!=0) count<=count-1'b1;
        end
    end
endmodule
