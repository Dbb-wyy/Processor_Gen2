module core_tb #(parameter bit M_EN=0,C_EN=0,FETCH_QUEUE=0,SYS_EN=0);
    import core_types_pkg::*;
    import lite_pkg::*;
    bit clk=0,rst=1;
    always #5 clk=!clk;
    fetch_req_t i;
    data_req_t d;
    rsp_t ir,dr;
    logic ig,it,dg,dt;
    trace_t t;
    int irq_test;
    bit injected;
    logic [2:0] irq;
    initial if(!$value$plusargs("irq=%d",irq_test)) irq_test=0;
    wire stall_first=(irq_test==2 || irq_test==4) && !injected;
    always_ff @(posedge clk) begin
        if(rst) begin
            irq<=irq_test==1 ? 3'b111 : 0;
            injected<=0;
        end else if(t.valid && t.kind==INTERRUPT) begin
            case(t.cause[3:0])
                11: irq[2]<=0;
                3: irq[0]<=0;
                7: irq[1]<=0;
                default: $fatal(1,"bad IRQ cause");
            endcase
        end else if(!injected && ((stall_first && d.valid) ||
                   (irq_test==3 && dut.md_active && dut.x.f3==4))) begin
            injected<=1;
            irq<=3'b010;
        end
    end
    core32 #(.SYS_EN(SYS_EN),.M_EN(M_EN),.C_EN(C_EN),.FETCH_QUEUE(FETCH_QUEUE)) dut(.clk_i(clk),.rst_i(rst),.if_req_o(i),.if_req_ready_i(ig),
        .if_rsp_i(ir),.if_rsp_ready_o(it),.d_req_o(d),.d_req_ready_i(dg),
        .d_rsp_i(dr),.d_rsp_ready_o(dt),.msip_i(irq[0]),.mtip_i(irq[1]),.meip_i(irq[2]),
        .halt_req_i('0),.resume_req_i('0),.halted_o(),.resume_ack_o(),
        .dbg_req_i('0),.dbg_req_ready_o(),.dbg_rsp_o(),.dbg_rsp_ready_i('0),.trace_o(t));
    channel_check ic(clk,rst,i.valid,ig,i.addr,ir,it);
    channel_check #(.WIDTH(69)) dc(clk,rst,d.valid,dg,{d.addr,d.write,d.be,d.wdata},dr,dt);

    // Independently delay acceptance and return. Keep an exposed offer until
    // accepted, to mimic elastic channels with no extra transactions.
    fetch_req_t mi;
    data_req_t md;
    rsp_t mir,mdr;
    logic mig,mit,mdg,mdt;
    bit jitter;
    logic [31:0] lfsr;
    logic [3:0] keep,allow;
    assign allow=keep | {4{!jitter}} | lfsr[3:0];
    always_ff @(posedge clk) begin
        lfsr<={lfsr[30:0],lfsr[31]^lfsr[21]^lfsr[1]^lfsr[0]};
        if(rst) keep<=0;
        else keep<={dr.valid && !dt,ir.valid && !it,md.valid && !mdg,mi.valid && !mig};
    end
    always_comb begin
        mi=i; mi.valid=i.valid && allow[0];
        md=d; md.valid=d.valid && allow[1] && !stall_first;
        ir=mir; ir.valid=mir.valid && allow[2];
        dr=mdr; dr.valid=mdr.valid && allow[3];
    end
    assign ig=mig && allow[0];
    assign dg=mdg && allow[1] && !stall_first;
    assign mit=it && allow[2];
    assign mdt=dt && allow[3];
    apb_t p;
    apb_rsp_t q;
    assign q={lfsr[4],1'b1,32'b0};
    fabric #(.ROM_FILE("jump/image.mem"),.RAM_FILE("app/image.mem")) bus(
        .clk,.rst,.debug_mode(1'b0),.fetch(mi),.fetch_ready(mig),.inst(mir),
        .inst_ready(mit),.cpu(md),.dma('0),.dbg('0),.cpu_ready(mdg),
        .dma_ready(),.dbg_ready(),.cpu_rsp(mdr),.dma_rsp(),.dbg_rsp(),
        .cpu_take(mdt),.dma_take('0),.dbg_take('0),.p,.q,.idle());

    int first_fetch;
    logic [31:0] previous,div_pc;
    bit irq_due;
    always_ff @(posedge clk) if(!rst && SYS_EN) begin
        if(irq_test==3 && !injected && dut.md_active && dut.x.f3==4) div_pc<=dut.xpc;
        if(irq_due) assert(t.valid && t.kind==INTERRUPT)
            else $fatal(1,"missed interrupt boundary");
        irq_due<=0;
        if(t.valid) begin
            if(t.kind==RETIRE) begin
                if(irq_test==1 && (t.insn==32'h30046073 || (t.insn==32'h30200073 && |irq))) irq_due<=1;
                if(irq_test==2 && t.mem_wmask!=0 && |irq) irq_due<=1;
                if(irq_test==4 && |irq && t.insn==32'h30200073) irq_due<=1;
            end
            if(t.kind==INTERRUPT) case(irq_test)
                1: assert(previous==32'h30046073 || previous==32'h30200073);
                2: assert(previous[6:0]==7'h23);
                3: assert(t.pc==div_pc);
                4: assert(previous==32'h30200073);
                default: $fatal(1,"unexpected interrupt");
            endcase
            previous<=t.insn;
        end
    end
    int file,cycles,retired,requests,hazards,changes;
    initial begin
        if(!$value$plusargs("seed=%d",lfsr)) lfsr=123456789;
        jitter=$test$plusargs("jitter");
        file=$fopen("trace.txt","w");
        if(file==0) $fatal(1,"no trace");
        repeat(4) @(negedge clk);
        rst=0;
    end
    always @(posedge clk) if(!rst) begin
        cycles++;
        if($test$plusargs("verbose")) $display("%d id=%h issue=%b ex=%h xv=%b a=%h pass=%b m=%h mv=%b ml=%b w=%h wv=%b ok=%b wb=%h",cycles,dut.ipc,dut.issue,dut.xpc,dut.xv,dut.a,dut.advance_x,dut.m.pc,dut.mv,dut.m.load,dut.w.pc,dut.wv,dut.complete,dut.value);
        if(cycles>200000) $fatal(1,"timeout");
        if(i.valid && ig && first_fetch==0) first_fetch=cycles;
        // Both builds start with the same single-cycle ALU instruction.
        // Count IF and WB inclusively, excluding injected bus waits.
        if(!jitter && t.valid && retired==0) begin
            assert(first_fetch>0 && cycles-first_fetch+1==(C_EN && FETCH_QUEUE ? 6 : 5))
                else $fatal(1,"unexpected pipeline latency: IF=%0d WB=%0d",first_fetch,cycles);
        end
        // Compare only driven transactions. A load has no write payload,
        // and branches/stores have no architectural destination register.
        if(d.valid && dg) begin
            requests++;
            $fdisplay(file,"D %x %x %x %x",d.addr,d.write,d.be,d.write ? d.wdata : 32'b0);
        end
        if(dut.hazard && dut.iv) hazards++;
        if(dut.change) changes++;
        if(t.valid) begin
            if(SYS_EN) $fdisplay(file,"S %x %x",cycles,irq);
            $fdisplay(file,"T %x %x %x %x %x %x %x %x %x %x %x %x %x %x %x",
                t.pc,t.insn,t.next_pc,t.rd_we,t.rd_we ? t.rd : 5'b0,t.rd_data,t.mem_addr,
                t.mem_rmask,t.mem_wmask,|t.mem_wmask ? t.mem_wdata : 32'b0,t.mem_rdata,t.kind,t.cause,t.tval,t.insn_bytes);
            if(t.kind==RETIRE) retired++;
            if((t.kind!=RETIRE && !$test$plusargs("handler")) || (t.kind==RETIRE && ((t.insn==32'h0000006f || (C_EN && t.insn==32'ha001)) && t.pc==t.next_pc))) begin
                $display("cycles=%0d retired=%0d D=%0d hazard=%0d redirect=%0d",cycles,retired,requests,hazards,changes);
                $fclose(file);
                $finish;
            end
        end
    end
endmodule
