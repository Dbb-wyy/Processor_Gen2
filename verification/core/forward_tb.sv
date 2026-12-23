`timescale 1ns/1ps
// Same crossing BNE as the boot ROM. First read an uninitialized register,
// then repeat with a stale known value, swapping source operands.
module forward_tb;
    import core_types_pkg::*;
    bit clk,rst=1;
    always #5 clk=!clk;
    fetch_req_t fetch;
    data_req_t data;
    rsp_t inst,resp;
    trace_t t;
    logic if_ready,inst_ready,data_ready,take;
    core32 #(.RESET_PC('h34),.C_EN(1),.M_EN(1),.SYS_EN(1),.DEBUG_EN(1)) dut(
        .clk_i(clk),.rst_i(rst),.if_req_o(fetch),.if_req_ready_i(if_ready),
        .if_rsp_i(inst),.if_rsp_ready_o(inst_ready),.d_req_o(data),.d_req_ready_i(data_ready),
        .d_rsp_i(resp),.d_rsp_ready_o(take),.msip_i(1'b0),.mtip_i(1'b0),.meip_i(1'b0),
        .halt_req_i(1'b0),.resume_req_i(1'b0),.halted_o(),.resume_ack_o(),
        .dbg_req_i('0),.dbg_req_ready_o(),.dbg_rsp_o(),.dbg_rsp_ready_i(1'b1),.trace_o(t));
    local_memory mem(.fetch_ready(if_ready),.resp_ready(take),.*);
    int checks=0;
    initial begin
        mem.rom[13]=32'h00100613; // li a2,1
        mem.rom[14]=32'h28190001; // c.nop; c.jal 0x50
        mem.rom[20]=32'h93634781; // c.li a5,0
        mem.rom[21]=32'h900200c7; // bne a5,a2,+6; c.ebreak
        mem.rom[22]=32'h00100793; // li a5,1
        mem.rom[23]=32'h00000013;
        mem.rom[24]=32'h13634781; // c.li a5,0
        mem.rom[25]=32'h900200f6; // bne a2,a5,+6; c.ebreak
        mem.rom[26]=32'h0000006f;
        repeat(5) @(negedge clk); rst=0;
        repeat(100) @(negedge clk);
        $fatal(1,"forward timeout");
    end
    always @(posedge clk) if(!rst) begin
        if(dut.xv && (dut.xpc=='h52 || dut.xpc=='h62)) begin
            $display("PC=%h WB we=%b load=%b rd=%d value=%h EX a=%h b=%h branch=%b",
                dut.xpc,dut.writeback,dut.w.load,dut.w.rd,dut.w.value,dut.a,dut.b,dut.change);
            if({dut.writeback,dut.w.load,dut.w.rd,dut.w.value}!=={1'b1,1'b0,5'd15,32'd0} ||
               {dut.a,dut.b}!== (dut.xpc=='h52 ? 64'h1 : 64'h100000000) || dut.change!==1)
                $fatal(1,"WB bypass failed");
            checks++;
        end
        if(t.valid) begin
            if(t.kind!==RETIRE || t.pc=='h56 || t.pc=='h66) $fatal(1,"wrong path");
            if(t.pc=='h68) begin
                if(checks!=2) $fatal(1,"missing branch");
                $display("PASS WB to EX both operands, split BNE and flush");
                $finish;
            end
        end
    end
endmodule
