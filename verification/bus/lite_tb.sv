module lite_tb;
    import core_types_pkg::*;
    import lite_pkg::*;
    import soc_map_pkg::*;
    bit clk,rst,take;
    data_req_t req;
    logic ready;
    rsp_t rsp;
    master_t m,down;
    slave_t s,up;
    apb_t p,held;
    apb_rsp_t q;
    bit pass_aw,pass_w;
    lite_master host(.*);
    lite_to_apb bridge(.clk,.rst,.m(down),.s(up),.p,.q);
    always_comb begin
        down=m;
        down.awvalid=m.awvalid && pass_aw;
        down.wvalid=m.wvalid && pass_w;
        s=up;
        s.awready=up.awready && pass_aw;
        s.wready=up.wready && pass_w;
    end
    integer writes=0,reads=0;
    always @(posedge clk) if(p.sel && p.enable && q.ready && !q.err) begin
        if(p.write) writes<=writes+1;
        else reads<=reads+1;
    end
    task automatic tick;
        #5;clk=1;#5;clk=0;#1;
    endtask
    task automatic txn(input int order,input bit wr,input bit err);
        pass_aw=order!=1;
        pass_w=order!=2;
        take=0;
        q='0;
        req={1'b1,APB_BASE,wr,4'hf,32'h41};
        assert(ready);tick();req='0;
        tick();
        if(order!=0) begin
            repeat(3) begin
                assert(!p.sel && !rsp.valid);
                assert(m.awvalid==!pass_aw && m.wvalid==!pass_w);
                tick();
            end
            pass_aw=1;pass_w=1;tick();
        end
        tick();assert(p.sel && !p.enable && p.write==wr && p.addr==APB_BASE);
        assert(p.strb==(wr ? 15 : 0) && (!wr || p.wdata==65));
        held=p;held.enable=1;
        repeat(5) begin tick(); assert(p==held && !rsp.valid && !ready);end
        q={1'b1,err,32'habc123};
        tick();q='0;
        repeat(5) begin
            assert(!p.sel && !ready && rsp.valid && rsp.err==err);
            if(!wr && !err) assert(rsp.rdata=='habc123);
            tick();
        end
        take=1;tick();assert(ready && !rsp.valid);
    endtask
    initial begin
        rst=1;tick();rst=0;tick();
        txn(0,1,0);txn(1,1,0);txn(2,1,0);
        txn(0,1,1);txn(0,0,0);txn(0,0,1);
        assert(writes==3 && reads==1);
        for(int i=0;i<3;i++) begin
            req={1'b1,i==0 ? CUSTOM_BASE : APB_BASE,i==2,i==0 ? 4'hf : 4'h1,32'd0};
            tick(); assert(rsp.valid && rsp.err && !p.sel);
            req='0;tick();
        end
        assert(writes==3 && reads==1);
        $display("PASS: AW/W skew, APB holds, single side effects, errors, read and write stalls");
        $finish;
    end
endmodule
