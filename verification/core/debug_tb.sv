module debug_tb;
    import core_types_pkg::*;
    bit clk,rst=1,halt=1,resume;
    always #1 clk=!clk;
    fetch_req_t fetch;
    data_req_t data;
    rsp_t inst,resp,reply;
    debug_req_t cmd;
    trace_t t;
    logic if_ready,inst_ready,data_ready,take,halted,ack,ready;
    bit reply_take;
    core32 #(.C_EN(1),.M_EN(1),.SYS_EN(1),.DEBUG_EN(1)) dut(
        .clk_i(clk),.rst_i(rst),.if_req_o(fetch),.if_req_ready_i(if_ready),
        .if_rsp_i(inst),.if_rsp_ready_o(inst_ready),.d_req_o(data),.d_req_ready_i(data_ready),
        .d_rsp_i(resp),.d_rsp_ready_o(take),.msip_i(1'b0),.mtip_i(1'b0),.meip_i(1'b0),
        .halt_req_i(halt),.resume_req_i(resume),.halted_o(halted),.resume_ack_o(ack),
        .dbg_req_i(cmd),.dbg_req_ready_o(ready),.dbg_rsp_o(reply),.dbg_rsp_ready_i(reply_take),.trace_o(t));
    local_memory mem(.fetch_ready(if_ready),.resp_ready(take),.*);
    int stores,retired,entries;
    always @(posedge clk) if(!rst) begin
        if(data.valid && data_ready && data.write) stores++;
        if(t.valid && t.kind==RETIRE) retired++;
        if(t.valid && t.kind==DEBUG_ENTRY) entries++;
        if(halted) assert(!t.valid && !data.valid);
    end
    task automatic access(input logic [15:0] r,input logic [31:0] v,input bit w=0,err=0);
        cmd='{valid:1,write:w,regno:r,wdata:v};
        @(posedge clk); assert(ready);
        @(negedge clk); cmd='0;
        repeat(2) begin
            assert(reply.valid && reply.err==err && (w || err || reply.rdata==v))
                else $fatal(1,"reg %h got %h expected %h err=%b",r,reply.rdata,v,reply.err);
            @(negedge clk);
        end
        reply_take=1; @(negedge clk); reply_take=0;
    endtask
    task automatic run_to_stop(input int pc);
        halt=0; resume=1;
        @(negedge clk); assert(ack);
        @(negedge clk); assert(ack); resume=0;
        wait(halted); @(negedge clk);
        access('h7b1,pc);
    endtask
    initial begin
        mem.rom[0]=32'h100000b7; // lui x1,0x10000
        mem.rom[1]=32'h0020a023; // sw x2,0(x1)
        mem.rom[2]=32'h0080006f; // j +8
        mem.rom[3]=32'h00100073; // wrong path
        mem.rom[4]=32'h90020105; // c.addi x2,1; c.ebreak
        mem.rom[5]=32'h00100073;
        mem.rom[6]=32'h00000073;
        repeat(5) @(negedge clk); rst=0;
        wait(halted); @(negedge clk);
        access('h7b1,0); access('h7b0,'h400004c3);
        access('h1000,42,1); access('h1000,0);
        access('h1002,42,1); access('h1002,42);
        access('h340,123,1); access('h340,123);
        access('hf11,1,1,1); access('h222,0,0,1);
        access('hb00,4321,1); access('hb00,4321);
        access('h7b0,'h8004,1);
        run_to_stop(4); assert(retired==1 && stores==0);
        run_to_stop(8); assert(retired==2 && stores==1 && mem.ram[0]==42);
        run_to_stop(16); assert(retired==3);
        access('h7b0,'h8000,1);
        for(int i=0;i<4;i++) begin
            access('h7a0,i,1);
            access('h7a2,16,1);
            access('h7a1,'h28001044,1);
            run_to_stop(16);
            access('h7b0,'h40008483);
            access('h7a1,0,1);
        end
        access('h7b1,8,1);
        run_to_stop(18); access('h1002,43);
        access('h7b0,'h40008443);
        access('h7b1,21,1); run_to_stop(20);
        access('h305,32,1);
        access('h7b1,24,1); access('h7b0,4,1);
        run_to_stop(32); access('h341,24); access('h342,11);
        assert(stores==1 && retired==5 && entries==11);
        $display("PASS debug drain, GPR/CSR, 4 triggers, EBREAK/C.EBREAK, step store/jump/ECALL, stalled response");
        $finish;
    end
    initial #20000 $fatal(1,"timeout pc=%x",dut.ipc);
endmodule
