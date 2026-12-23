module irq_unit_tb;
    import soc_map_pkg::*;
    bit clk,rst=1;
    logic [31:0] sources=0;
    logic meip,mtip,msip;
    lite_pkg::apb_t p;
    lite_pkg::apb_rsp_t qp,qt,q;
    always #1 clk=!clk;
    plic32 controller(.q(qp),.*);
    mtimer #(.CLK_HZ(50000000)) timer(.freeze(1'b0),.q(qt),.*);
    assign q=p.addr[31:24]==PLIC_BASE[31:24] ? qp : qt;

    task automatic access(input logic [31:0] addr,input bit wr,input logic [31:0] value,
                          input bit error=0,input logic [3:0] be=15);
        p.sel=1; p.enable=0; p.addr=addr; p.write=wr;
        p.wdata=value; p.strb=wr ? be : 0;
        @(negedge clk);
        p.enable=1;
        @(posedge clk);
        assert(q.ready && q.err==error) else $fatal(1,"APB response %x",addr);
        if(!wr && !error) assert(q.rdata==value)
            else $fatal(1,"read %x got %x expected %x",addr,q.rdata,value);
        @(negedge clk);
        p='0;
    endtask
    task automatic pulse(input logic [31:0] levels);
        sources=levels;
        @(negedge clk);
        sources=0;
        @(negedge clk);
    endtask
    initial begin
        p='0;
        repeat(3) @(negedge clk);
        rst=0;
        repeat(49) @(negedge clk);
        assert(timer.mtime==0);
        @(negedge clk);
        assert(timer.mtime==1);
        access(MTIMER_CMP_HI_ADDR,0,'1);
        access(MTIMER_CMP_LO_ADDR,1,2);
        access(MTIMER_CMP_HI_ADDR,1,0);
        assert(!mtip);
        repeat(45) @(negedge clk);
        assert(mtip);
        access(MTIMER_CMP_HI_ADDR,1,'1);
        @(negedge clk); assert(!mtip);
        access(MTIMER_TIME_LO_ADDR,1,'1);
        repeat(50) @(negedge clk);
        access(MTIMER_TIME_HI_ADDR,0,1);
        access(MSIP_VALUE_ADDR,1,3);
        assert(msip);
        access(MSIP_VALUE_ADDR,1,0,1,4'h1);
        access(MSIP_VALUE_ADDR,0,1);
        access(MSIP_VALUE_ADDR,1,0);
        assert(!msip);
        access(MTIMER_BASE+16,0,0,1);

        access(PLIC_BASE,1,7);
        access(PLIC_BASE,0,0);
        access(PLIC_PENDING0_ADDR,1,'1,1);
        access(PLIC_ENABLE1_ADDR,1,1,1,4'h3);
        access(PLIC_ENABLE1_ADDR,0,0);
        access(PLIC_BASE+132,0,0,1);
        access(PLIC_ENABLE0_ADDR,1,'1);
        access(PLIC_ENABLE0_ADDR,0,32'hfffffffe);
        access(PLIC_ENABLE1_ADDR,1,'1);
        access(PLIC_ENABLE1_ADDR,0,1);
        for(int n=1;n<=32;n++) begin
            access(PLIC_BASE+4*n,1,3);
            access(PLIC_BASE+4*n,0,3);
        end
        access(PLIC_THRESHOLD_ADDR,1,3);
        pulse('1);
        assert(!meip);
        access(PLIC_PENDING0_ADDR,0,32'hfffffffe);
        access(PLIC_PENDING1_ADDR,0,1);
        // Notification is masked, polling claims still return active IDs.
        for(int n=1;n<=32;n++) access(PLIC_CLAIM_COMPLETE_ADDR,0,n);
        access(PLIC_CLAIM_COMPLETE_ADDR,0,0);
        pulse('1);
        access(PLIC_PENDING0_ADDR,0,0);
        access(PLIC_PENDING1_ADDR,0,0);
        for(int n=1;n<=32;n++) access(PLIC_CLAIM_COMPLETE_ADDR,1,n);
        access(PLIC_BASE+128,1,7);
        pulse(32'hc0000000);
        assert(meip);
        access(PLIC_CLAIM_COMPLETE_ADDR,0,32);
        access(PLIC_CLAIM_COMPLETE_ADDR,0,31);
        assert(!meip);
        sources=32'h80000000;
        access(PLIC_ENABLE1_ADDR,1,0);
        access(PLIC_CLAIM_COMPLETE_ADDR,1,32);
        access(PLIC_ENABLE1_ADDR,1,1);
        access(PLIC_CLAIM_COMPLETE_ADDR,0,0);
        access(PLIC_CLAIM_COMPLETE_ADDR,1,32);
        repeat(2) @(negedge clk);
        assert(meip);
        sources=0;
        access(PLIC_CLAIM_COMPLETE_ADDR,0,32);
        access(PLIC_CLAIM_COMPLETE_ADDR,0,0);
        access(PLIC_PRIO1_ADDR,1,0);
        access(PLIC_THRESHOLD_ADDR,1,0);
        pulse(1);
        assert(!meip);
        access(PLIC_CLAIM_COMPLETE_ADDR,0,0);
        access(PLIC_PENDING0_ADDR,0,2);
        $display("PASS: timer rollover, software IRQ, PLIC IDs 1..32, priorities, threshold and rearm");
        $finish;
    end
endmodule
