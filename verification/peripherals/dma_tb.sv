module dma_tb;
    import soc_map_pkg::*;
    import core_types_pkg::*;
    bit clk,rst=1,pause=1;
    always #1 clk=!clk;
    lite_pkg::apb_t p;
    lite_pkg::apb_rsp_t q;
    logic [7:0] request,owned,irq,ack;
    logic [3:0][31:0] rx;
    logic [31:0] tx;
    data_req_t dma,cpu,data;
    rsp_t dma_rsp,cpu_rsp,resp;
    logic dma_ready,dma_take,idle,cpu_ready,data_ready,resp_ready;
    dma8 #(.PRESENT('1)) dut(.*);
    ram_arbiter #(.EARLY_GRANT(1)) arb(.debug_mode(1'b0),.dbg('0),.dbg_ready(),.dbg_rsp(),.dbg_take(1'b0),
        .cpu_take(1'b1),.tx(data),.tx_ready(data_ready),.rx(resp),.rx_ready(resp_ready),.idle(),.*);
    local_memory mem(.fetch('0),.fetch_ready(),.inst(),.inst_ready(1'b1),.*);
    int n,cpu_count;
    logic [7:0] history[64];
    logic [31:0] sent[64];
    always @(posedge clk) if(!rst) begin
        if(cpu_rsp.valid) begin
            assert(!cpu_rsp.err && cpu_rsp.rdata==32'habcdef01);
            cpu_count++;
        end
        if(|ack) begin
            assert($onehot(ack) && (ack & request)==ack);
            history[n]=ack; sent[n]=tx; n++;
        end
    end
    task automatic access(input int ch,addr,data_in,input bit write=1,err=0);
        p='{sel:1,enable:0,addr:addr+32*ch,wdata:data_in,write:write,strb:15,prot:0};
        @(negedge clk); p.enable=1;
        do @(posedge clk); while(!q.ready);
        assert(q.err==err && (write || err || q.rdata==data_in))
            else $fatal(1,"ch=%d addr=%h read=%h err=%b",ch,addr,q.rdata,q.err);
        @(negedge clk); p='0;
    endtask
    task automatic setup(input int ch,addr,len,cfg);
        access(ch,DMA_CH0_BASE_ADDR,addr);
        access(ch,DMA_CH0_LEN_ADDR,len);
        access(ch,DMA_CH0_CTRL_ADDR,cfg | 'h701);
    endtask
    initial begin
        mem.ram[100]=32'habcdef01;
        cpu='{valid:1,write:0,addr:MAIN_RAM_BASE+400,be:15,wdata:0};
        request='1; rx={32'h87654321,32'h12345678,32'h22,32'h11};
        repeat(4) @(negedge clk); rst=0;
        access(0,DMA_CH0_CTRL_ADDR,1,1,1);
        setup(0,MAIN_RAM_BASE,4,4);
        setup(2,MAIN_RAM_BASE+4,4,4);
        setup(4,MAIN_RAM_BASE+8,2,44);
        setup(6,MAIN_RAM_BASE+12,1,80);
        access(0,DMA_CH0_LEN_ADDR,1,1,1);
        pause=0;
        wait(!(|owned)); @(negedge clk);
        assert(n==11 && history[0]==64 && history[1]==16 && history[2]==16);
        for(int k=3;k<11;k++) assert(history[k]==(k[0] ? 1 : 4));
        assert(mem.ram[0]=='h11111111 && mem.ram[1]=='h22222222);
        assert(mem.ram[2]=='h56785678 && mem.ram[3]=='h87654321);
        assert(irq=='h55 && cpu_count>30);
        access(0,DMA_CH0_FLAGS_ADDR,3,0);
        access(0,DMA_CH0_FLAGS_ADDR,3); assert(!irq[0]);
        pause=1;
        for(int i=0;i<4;i++) setup(2*i+1,MAIN_RAM_BASE+4*i,1,i<2 ? 0 : (i-1)*8);
        pause=0;
        wait(!(|owned)); @(negedge clk);
        for(int k=11;k<15;k++) case(history[k])
            2: assert(sent[k]=='h11);
            8: assert(sent[k]=='h22);
            32: assert(sent[k]=='h5678);
            128: assert(sent[k]=='h87654321);
            default:$fatal;
        endcase
        setup(2,MAIN_RAM_BASE+1,1,8);
        setup(4,BOOT_RAM_BASE,1,0);
        wait(!(|owned)); @(negedge clk);
        assert(n==15 && irq[2] && irq[4]);
        access(2,DMA_CH0_FLAGS_ADDR,4,0);
        access(4,DMA_CH0_FLAGS_ADDR,4,0);
        setup(2,MAIN_RAM_BASE+MAIN_RAM_SIZE-1,2,4);
        wait(!owned[2]); @(negedge clk);
        access(2,DMA_CH0_FLAGS_ADDR,5,0);
        setup(0,MAIN_RAM_BASE,2,6);
        wait(n==20); @(negedge clk); pause=1;
        repeat(10) @(negedge clk);
        assert(idle && n==20 && owned[0]);
        access(0,DMA_CH0_LEFT_ADDR,2,0);
        access(0,DMA_CH0_FLAGS_ADDR,3,0);
        pause=0; @(negedge clk);
        access(0,DMA_CH0_CTRL_ADDR,0);
        assert(!owned[0] && n==21);
        $display("PASS DMA 8 channels, CPU concurrent reads=%0d, priority/RR, 8/16/32, bounds, circular, pause/drain",cpu_count);
        $finish;
    end
    initial #10000 $fatal(1,"timeout");
endmodule
