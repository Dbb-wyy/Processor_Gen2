module fabric_tb #(parameter bit BYPASS=0);
    import core_types_pkg::*;
    import soc_map_pkg::*;
    bit clk,rst,debug_mode,inst_ready,cpu_take,dma_take,dbg_take;
    logic fetch_ready,cpu_ready,dma_ready,dbg_ready,idle;
    fetch_req_t fetch;
    data_req_t cpu,dma,dbg;
    rsp_t inst,cpu_rsp,dma_rsp,dbg_rsp;
    lite_pkg::apb_t p;
    lite_pkg::apb_rsp_t q;
    fabric #(.ROM_FILE("boot/image.mem"),.RAM_FILE("app/image.mem"),.BYPASS(BYPASS)) dut(.*);
    int side_effects=0;
    always @(posedge clk) if(p.sel && p.enable && q.ready && !q.err && p.write)
        side_effects<=side_effects+1;
    task automatic tick;
        #5;clk=1;#5;clk=0;#1;
    endtask
    // Every access has a dependency on the previously written word.
    // At full speed any insertion of a wait cycle must fail this test.
    task automatic stream;
        logic [31:0] value, mask, word;
        logic [3:0] be;
        logic [1:0] lane;
        logic [31:0] base;
        base=MAIN_RAM_BASE+MAIN_RAM_SIZE-4;
        word=32'h31415926;
        cpu={1'b1,base,1'b1,4'hf,word};
        #1; assert(cpu_ready); tick();
        for(int i=0;i<128;i++) begin
            cpu={1'b1,base,1'b0,4'hf,32'b0};
            #1; assert(cpu_ready && cpu_rsp.valid && !cpu_rsp.err);
            tick();
            assert(cpu_rsp.valid && !cpu_rsp.err && cpu_rsp.rdata==word);
            lane=i[1:0];
            value=$urandom;
            be=4'b1<<lane;
            mask=32'hff<<(lane*8);
            cpu={1'b1,base+{30'b0,lane},1'b1,be,value};
            #1; assert(cpu_ready); tick();
            word=(word & ~mask) | (value & mask);
        end
        cpu={1'b1,base,1'b0,4'hf,32'b0};
        #1; assert(cpu_ready); tick();
        assert(cpu_rsp.valid && cpu_rsp.rdata==word && !cpu_rsp.err);
        cpu='0; tick(); assert(idle);
    endtask
    initial begin
        #20000; $fatal(1,"fabric timeout");
    end
    initial begin
        rst=1;tick();rst=0;cpu_take=1;dma_take=1;inst_ready=1;dbg_take=1;
        stream();
        cpu={1'b1,BOOT_RAM_BASE,1'b1,4'hf,32'h42};
        fetch={1'b1,BOOT_ROM_BASE};
        #1;assert(cpu_ready && fetch_ready);tick();
        assert(inst.valid && !inst.err && cpu_rsp.valid && !cpu_rsp.err);
        cpu.write=0;fetch='0; tick();
        assert(cpu_rsp.valid && cpu_rsp.rdata==66);
        cpu={1'b1,APB_BASE,1'b1,4'hf,32'h41};
        #1;assert(cpu_ready); tick();
        cpu={1'b1,MAIN_RAM_BASE,1'b0,4'hf,32'd0};
        dma={1'b1,MAIN_RAM_BASE,1'b1,4'hf,32'h12345678};
        #1;assert(dma_ready && !cpu_ready);tick();dma='0;
        assert(dma_rsp.valid && !dma_rsp.err && !cpu_rsp.valid);
        while(!p.enable) tick();
        assert(p.sel && p.addr==APB_BASE && p.wdata==65);
        repeat(3) begin tick();assert(!cpu_ready && p.enable); end
        cpu_take=0; q.ready=1; tick(); q.ready=0;
        repeat(3) begin tick();assert(cpu_rsp.valid && !cpu_rsp.err && !cpu_ready);end
        assert(side_effects==1);
        cpu_take=1;#1;assert(cpu_ready);tick();
        cpu={1'b1,PLIC_BASE,1'b0,4'hf,32'd0};
        #1;assert(cpu_rsp.valid && cpu_rsp.rdata=='h12345678 && cpu_ready);
        tick();cpu='0;while(!p.enable) tick();
        assert(p.addr==PLIC_BASE && !p.write);
        q={1'b1,1'b0,32'h76543210};tick();q='0;
        assert(cpu_rsp.valid && cpu_rsp.rdata=='h76543210);
        cpu={1'b1,CUSTOM_BASE,1'b0,4'hf,32'd0};tick();cpu='0;
        assert(cpu_rsp.valid && cpu_rsp.err && !p.sel);
        dma={1'b1,BOOT_RAM_BASE,1'b1,4'hf,32'd0};tick();dma='0;
        assert(dma_rsp.valid && dma_rsp.err);
        tick();assert(idle);
        debug_mode=1;dbg={1'b1,MAIN_RAM_BASE,1'b0,4'hf,32'b0};tick();dbg='0;
        assert(dbg_rsp.valid && dbg_rsp.rdata=='h12345678);
        tick();assert(idle && side_effects==1);
        $display("PASS: fabric BYPASS=%b, ROM/RAM/MMIO handoff, DMA isolation and debug",BYPASS);
        $finish;
    end
endmodule
