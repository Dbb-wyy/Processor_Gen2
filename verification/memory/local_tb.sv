module local_tb;
    import core_types_pkg::*;
    import soc_map_pkg::*;
    bit clk,rst,inst_ready,resp_ready;
    fetch_req_t fetch;
    data_req_t data;
    rsp_t inst,resp;
    logic fetch_ready,data_ready;
    local_memory #(.ROM_FILE("boot/image.mem"),.RAM_FILE("app/image.mem")) dut(.*);
    task automatic tick;
        #5; clk=1; #5; clk=0; #1;
    endtask
    localparam logic [31:0] A=MAIN_RAM_BASE+32'h1000;
    task automatic access(input logic [31:0] addr,input logic wr,input logic [3:0] be,
                          input logic [31:0] value,input bit err);
        data={1'b1,addr,wr,be,value};
        #1; assert(data_ready); tick();
        assert(resp.valid && resp.err==err);
        if(!wr && !err) assert(resp.rdata==value);
        data='0;
    endtask
    initial begin
        rst=1; tick(); rst=0; inst_ready=1;resp_ready=1;
        fetch={1'b1,BOOT_ROM_BASE};
        access(0,0,15,32'h00005117,0);
        assert(inst.valid && !inst.err && inst.rdata==resp.rdata);
        fetch.addr=MAIN_RAM_BASE;
        access(0,1,15,0,1);
        assert(inst.rdata==32'h00020117);
        fetch.addr=BOOT_RAM_BASE;
        access(BOOT_RAM_BASE,1,15,32'hfedcba98,0);
        assert(inst.valid && inst.err);
        fetch.valid=0;
        access(BOOT_RAM_BASE,0,15,32'hfedcba98,0);
        access(A,1,15,32'h11223344,0);
        fetch={1'b1,A};
        access(A,0,15,32'h11223344,0);
        assert(inst.rdata==resp.rdata);
        inst_ready=0;
        access(A+1,1,2,32'h00005500,0);
        assert(inst.valid && inst.rdata==32'h11223344);
        inst_ready=1;
        data={1'b1,A+2,1'b1,4'b1100,32'haabb0000};
        #1; assert(!fetch_ready && data_ready); tick();
        assert(!inst.valid && resp.valid && !resp.err);
        data='0; resp_ready=0;
        tick(); assert(inst.valid && inst.rdata==32'haabb5544 && !data_ready);
        fetch='0; resp_ready=1;
        access(A+1,1,3,0,1);
        access(A+2,1,15,0,1);
        access(A,1,0,0,1);
        access(A,0,15,32'haabb5544,0);
        access(MAIN_RAM_BASE+MAIN_RAM_SIZE-4,1,15,32'hcafebabe,0);
        access(MAIN_RAM_BASE+MAIN_RAM_SIZE-4,0,15,32'hcafebabe,0);
        access(MAIN_RAM_BASE+MAIN_RAM_SIZE,0,15,0,1);
        access(32'hffffffff,0,8,0,1);
        access(APB_BASE,1,15,0,1);
        tick(); assert(!resp.valid && !inst.valid);
        $display("PASS: boot/app preload, dual read, stalls, collisions, byte enables and access errors");
        $finish;
    end
endmodule
