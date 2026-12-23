module arbiter_tb #(parameter bit EARLY_GRANT=0);
    import core_types_pkg::*;
    import soc_map_pkg::*;
    logic clk=0,rst=1,debug_mode=0;
    data_req_t cpu,dma,dbg,tx;
    rsp_t cpu_rsp,dma_rsp,dbg_rsp,rx;
    logic cpu_ready,dma_ready,dbg_ready,tx_ready,rx_ready,idle;
    logic cpu_take=1,dma_take=1,dbg_take=1;
    ram_arbiter #(.EARLY_GRANT(EARLY_GRANT)) dut(.*);
    task automatic tick;
        #5;clk=1;#5;clk=0;#1;
    endtask
    initial begin
        cpu='0;dma='0;dbg='0;rx='0;tx_ready=0;
        tick();rst=0;#1;assert(idle);
        dma={1'b1,MAIN_RAM_BASE,1'b0,4'hf,32'd0};
        tick();assert(tx==dma && !dma_ready);
        cpu={1'b1,MAIN_RAM_BASE+4,1'b0,4'hf,32'd0};
        tx_ready=1;#1;assert(tx==dma && dma_ready && !cpu_ready);
        tick();rx={1'b1,1'b0,32'd7};dma_take=0;
        tick();assert(!tx.valid && !rx_ready && dma_rsp==rx && !cpu_rsp.valid);
        dma_take=1;
        for(int i=0;i<64;i++) begin
            #1;
            assert(tx.valid && rx_ready);
            if(i%2==0) begin
                assert(dma_rsp==rx && cpu_ready && !dma_ready && tx==cpu);
            end else begin
                assert(cpu_rsp==rx && dma_ready && !cpu_ready && tx==dma);
            end
            tick();rx.rdata++;
        end
        dma='0;cpu='0;
        #1;assert(dma_rsp==rx);tick();rx='0;#1;assert(idle);
        dma={1'b1,APB_BASE,1'b1,4'hf,32'd9};
        if(EARLY_GRANT) begin
            #1;assert(!idle && !dma_ready && !tx.valid);
            tick();
        end
        #1;assert(!tx.valid && dma_ready);
        tick();dma='0;
        assert(dma_rsp.valid && dma_rsp.err && !rx_ready);
        tick();assert(idle);
        debug_mode=1;dbg={1'b1,MAIN_RAM_BASE,1'b1,4'hf,32'd3};
        #1;assert(dbg_ready && tx==dbg && !cpu_ready && !dma_ready);
        tick();dbg='0;debug_mode=0;rx={1'b1,1'b0,32'd0};
        #1;assert(dbg_rsp.valid && !cpu_rsp.valid && !dma_rsp.valid);
        tick();rx='0;#1;assert(idle);
        $display("PASS: held grant, backpressure, 64 alternating grants, DMA bounds, debug response");
        $finish;
    end
endmodule
