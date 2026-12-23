// Single-issue RV32I with optional M and C. SYS_EN adds machine mode and FENCE.I.
module core32 #(
    parameter logic [31:0] RESET_PC=0,
    parameter bit M_EN=0, C_EN=0, FETCH_QUEUE=0, SYS_EN=0,
    parameter bit TRACE_EN=1, DEBUG_EN=0
)(
    `include "core_ports.svh"
);
    import rv32i_pkg::*;
    import core_types_pkg::*;

    logic iv,ifault,issue,redirect;
    logic [31:0] ipc,insn,target;
    logic [31:0] word_pc,word_data,expanded;
    logic word_valid,word_fault,pop,second_fault,xsecond;
    fetch32 #(.RESET_PC({RESET_PC[31:2],2'b00})) front(
        .clk(clk_i),.rst(rst_i),.redirect,.target({target[31:2],2'b00}),
        .req(if_req_o),.grant(if_req_ready_i),.rsp(if_rsp_i),.take(if_rsp_ready_o),
        .valid(word_valid),.pc(word_pc),.insn(word_data),.fault(word_fault),.consume(pop));
    decode_t id,x;
    if(C_EN) begin : c_ext
        logic assembled,upper_error,accept;
        logic [31:0] addr,raw,normal,wide;
        logic [15:0] halfword;
        logic compressed;
        align16 #(.RESET_HIGH(RESET_PC[1])) aligner(
            .clk(clk_i),.rst(rst_i),.redirect,.target_high(target[1]),
            .word_valid,.word_fault,.issue(accept),.word_pc,.data(word_data),
            .pop,.valid(assembled),.second_fault(upper_error),.pc(addr),.raw,.expanded(normal),.wide,.halfword,.compressed);
        if(FETCH_QUEUE) begin : queue
            // Optional registered entry separates instruction expansion from
            // register-file reads. One extra refill cycle after redirection.
            assign accept=assembled && (!iv || issue);
            always_ff @(posedge clk_i) begin
                if(rst_i || redirect) iv<=0;
                else if(!iv || issue) begin
                    iv<=assembled;
                    if(assembled) begin
                        ipc<=addr;
                        insn<=raw;
                        expanded<=normal;
                        ifault<=word_fault;
                        second_fault<=upper_error;
                    end
                end
            end
        end else begin : direct
            assign id=compressed ? decode16(halfword) : decode(wide,M_EN,SYS_EN);
            assign accept=issue;
            assign iv=assembled;
            assign ipc=addr;
            assign insn=raw;
            assign expanded=normal;
            assign ifault=word_fault;
            assign second_fault=upper_error;
        end
    end else begin : full_words
        assign ifault=word_fault;
        assign iv=word_valid;
        assign ipc=word_pc;
        assign insn=word_data;
        assign expanded=word_data;
        assign pop=issue;
        assign second_fault=0;
    end

    result_t ex,m,w;
    logic xv,mv,wv,xfault;
    logic [31:0] xpc,xinsn,xa,xb;
    if(!C_EN || FETCH_QUEUE) assign id=decode(expanded,M_EN,SYS_EN);

    // WB owns a memory instruction only after its request has handshaken.
    wire wmem=w.load || w.store;
    assign d_rsp_ready_o=wv && wmem && !rst_i;
    wire complete=wv && (!wmem || d_rsp_i.valid) && !rst_i;
    wire access_error=wmem && d_rsp_i.err;
    wire trap=complete && (w.fault || access_error);
    wire retire=complete && !trap;
    wire writeback=retire && w.we;
    wire [31:0] cause=access_error ? (w.store ? 7 : 5) : {28'b0,w.cause};
    wire [31:0] tval=access_error ? w.value : w.tval;
    logic [31:0] mtvec,mepc,arch_pc,irq_cause,csr_value;
    logic pending,locked,serial;
    // Stop admission at ID and drain older instructions. A redirect cancels
    // a speculative breakpoint before it can become a debug event.
    logic [31:0] dpc;
    logic [2:0] debug_cause;
    logic debug_entry,debug_stop,resuming,suppress_irq,dbg_gpr_write;
    wire [4:0] dbg_rd=dbg_req_i.regno[4:0];
    wire [31:0] dbg_data=dbg_req_i.wdata;
    wire [31:0] dbg_insn={dbg_req_i.regno[11:0],5'b0,3'b001,5'd1,7'h73};
    wire dbg_access=DEBUG_EN && dbg_req_i.valid && dbg_req_ready_o;
    wire dbg_csr=dbg_access && dbg_req_i.regno[15:12]==0 && legal_csr(dbg_insn);
    wire dbg_csr_read=dbg_access && dbg_req_i.regno[15:12]==0 && legal_csr(dbg_insn | 32'h2000);
    // Once D.valid has been presented it cannot be withdrawn. WB owns
    // accepted transactions. Report an IRQ on its own empty WB boundary.
    wire block_m=SYS_EN && pending && !locked && !suppress_irq;
    wire interrupt=block_m && !wv;
    wire refetch=SYS_EN && retire && w.refetch;
    wire flush=trap || interrupt || refetch || resuming;
    wire special=insn[6:0]==7'h73 || insn[6:0]==7'h0f;
    wire serial_ready=!SYS_EN || (!serial && (!special || !(xv || mv || wv)));
    if(SYS_EN) begin : privileged
        machine #(.RESET_PC(RESET_PC),.C_EN(C_EN),.M_EN(M_EN)) state_regs(
            .clk(clk_i),.rst(rst_i),.msip(msip_i),.mtip(mtip_i),.meip(meip_i),
            .debug_halt(halted_o),.debug_resume(resuming),.debug_pc(dpc),
            .debug_write(dbg_csr && dbg_req_i.write),
            .retire,.exception(trap),.interrupt,.mret(w.mret),.csr(halted_o ? dbg_csr_read : w.csr),
            .pc(w.pc),.npc(w.npc),.cause,.tval,.insn(halted_o ? dbg_insn : w.insn),.operand(halted_o ? dbg_data : w.value),
            .csr_value,.mtvec,.mepc,.arch_pc,.irq_cause,.pending);
        always_ff @(posedge clk_i) begin
            if(rst_i || flush) begin
                locked<=0; serial<=0;
            end else begin
                locked<=d_req_o.valid && !d_req_ready_i;
                if(complete) serial<=0;
                if(issue && special) serial<=1;
            end
        end
    end else begin : no_machine
        assign mtvec=0; assign mepc=0; assign arch_pc=0; assign irq_cause=0;
        assign pending=0; assign locked=0; assign serial=0; assign csr_value=0;
    end
    wire [31:0] value=SYS_EN && w.csr ? csr_value : w.load ? load_value(d_rsp_i.rdata,w.value[1:0],w.f3) : w.value;
    wire wspace=!wv || complete;
    wire mmem=m.load || m.store;
    // No younger access on a failed WB. All request fields are held in MEM.
    assign d_req_o.valid=mv && mmem && wspace && !block_m && !trap && !rst_i;
    assign d_req_o.addr=m.value;
    assign d_req_o.be=m.mask;
    assign d_req_o.write=m.store;
    assign d_req_o.wdata=m.wdata;
    wire advance_m=mv && !block_m && wspace && (!mmem || d_req_ready_i) && !trap;
    wire mspace=!mv || advance_m;
    // Even an empty MEM slot cannot accept a consumer awaiting WB data.
    logic [31:0] md_value;
    logic md_done;
    wire md_active=M_EN && xv && x.kind==MD_OP && !xfault;
    wire x_ready=!md_active || md_done;
    wire advance_x=xv && x_ready && mspace && wspace && !flush;
    logic ex_redirect;
    wire change=advance_x && !ex.fault && ex_redirect;
    assign redirect=flush || change;
    assign target=resuming ? dpc : (trap || interrupt) ? mtvec : refetch ? w.npc : ex.npc;

    // WB->ID bypass avoids relying on LUTRAM read-during-write behavior.
    (* ram_style="distributed" *) logic [31:0] regs [0:31];
    wire [31:0] ra=id.ra==0 ? 0 : writeback && w.rd==id.ra ? value : regs[id.ra];
    wire [31:0] rb=id.rb==0 ? 0 : writeback && w.rd==id.rb ? value : regs[id.rb];
    always_ff @(posedge clk_i) begin
        if(writeback) regs[w.rd]<=value;
        else if(dbg_gpr_write) regs[dbg_rd]<=dbg_data;
    end
    if(DEBUG_EN && SYS_EN) begin : debug
        logic [2:0] reason;
        logic step,issued,ebreakm;
        logic [1:0] sel;
        logic [3:0] enabled;
        logic [31:0] match_pc[4];
        logic hit;
        always_comb begin
            hit=0;
            for(int i=0;i<4;i++) if(enabled[i] && match_pc[i]==ipc) hit=1;
        end
        wire bp=iv && !ifault && ebreakm && (insn==32'h00100073 || (C_EN && insn[15:0]==16'h9002));
        wire trigger=iv && hit;
        wire empty=!(xv || mv || wv);
        wire gpr=dbg_req_i.regno[15:5]==11'h080;
        wire writing=dbg_access && dbg_req_i.write;
        assign debug_stop=halted_o || halt_req_i || issued || trigger || bp;
        assign debug_entry=!halted_o && debug_stop && empty && !interrupt && !rst_i;
        assign debug_cause=issued ? 4 : trigger ? 2 : bp ? 1 : 3;
        assign suppress_irq=halted_o || step || halt_req_i;
        assign resuming=halted_o && resume_req_i && !halt_req_i && !dbg_rsp_o.valid && !resume_ack_o;
        assign dbg_req_ready_o=halted_o && !resume_req_i && !dbg_rsp_o.valid && !rst_i;
        assign dbg_gpr_write=writing && gpr && dbg_rd!=0;
        always_ff @(posedge clk_i) begin
            if(rst_i) begin
                halted_o<=0; resume_ack_o<=0; issued<=0; step<=0; ebreakm<=0;
                dpc<=RESET_PC; reason<=0; sel<=0; enabled<=0; dbg_rsp_o<='0;
                for(int i=0;i<4;i++) match_pc[i]<=0;
            end else begin
                if(!resume_req_i) resume_ack_o<=0;
                if(issue && step) issued<=1;
                if(debug_entry) begin
                    halted_o<=1; dpc<=arch_pc; reason<=debug_cause; issued<=0;
                end else if(resuming) begin halted_o<=0; resume_ack_o<=1; end
                if(dbg_rsp_ready_i) dbg_rsp_o.valid<=0;
                if(dbg_access) begin
                    dbg_rsp_o.valid<=1; dbg_rsp_o.err<=0; dbg_rsp_o.rdata<=0;
                    if(gpr) dbg_rsp_o.rdata<=dbg_rd==0 ? 0 : regs[dbg_rd];
                    else case(dbg_req_i.regno)
                        16'h7b0: begin
                            dbg_rsp_o.rdata<=32'h40000403 | (32'(step)<<2) | (32'(reason)<<6) | (32'(ebreakm)<<15);
                            if(writing) begin step<=dbg_data[2]; ebreakm<=dbg_data[15]; end
                        end
                        16'h7b1: begin
                            dbg_rsp_o.rdata<=dpc;
                            if(writing) dpc<={dbg_data[31:2],C_EN && dbg_data[1],1'b0};
                        end
                        16'h7a0: begin
                            dbg_rsp_o.rdata<={30'b0,sel};
                            if(writing && dbg_data<4) sel<=dbg_data[1:0];
                        end
                        16'h7a1: begin
                            dbg_rsp_o.rdata<=enabled[sel] ? 32'h28001044 : 32'h28000000;
                            if(writing) enabled[sel]<=dbg_data[6] && dbg_data[2] && dbg_data[15:12]==1;
                        end
                        16'h7a2: begin
                            dbg_rsp_o.rdata<=match_pc[sel];
                            if(writing) match_pc[sel]<=dbg_data;
                        end
                        16'h7a4: begin dbg_rsp_o.rdata<=4; dbg_rsp_o.err<=writing; end
                        default: begin
                            dbg_rsp_o.rdata<=csr_value;
                            dbg_rsp_o.err<=writing ? !dbg_csr : !dbg_csr_read;
                        end
                    endcase
                end
            end
        end
    end else begin : no_debug
        assign halted_o=0; assign resume_ack_o=0; assign dbg_req_ready_o=0; assign dbg_rsp_o='0;
        assign dpc=0; assign debug_stop=0; assign debug_entry=0; assign debug_cause=0;
        assign suppress_irq=0; assign resuming=0; assign dbg_gpr_write=0;
    end
    wire hazard=xv && x.kind==LOAD && x.we &&
        ((id.use_a && id.ra==x.rd) || (id.use_b && id.rb==x.rd));
    // Hold only actual dependent readers for the additional cycle. The
    // WB->ID path bypasses a load directly into the EX input registers.
    wire wait_load=mv && m.load && m.we &&
        ((id.use_a && id.ra==m.rd) || (id.use_b && id.rb==m.rd));
    assign issue=!debug_stop && serial_ready && x_ready && !wait_load && iv && mspace && wspace && !hazard && !redirect && !rst_i;

    // Nearest producer wins. If a load is delayed in WB the held EX
    // instruction cannot advance until the successful response arrives.
    // Explicit arguments keep the continuous calls sensitive to stage changes
    // even when a split instruction leaves its source index and old data stable.
    function automatic logic [31:0] bypass(
        input logic [4:0] src,input logic [31:0] old,
        input logic mem_valid,input result_t mem_result,
        input logic wb_write,input result_t wb_result);
        if(mem_valid && mem_result.we && mem_result.rd==src && !mem_result.load)
            return mem_result.value;
        if(wb_write && !wb_result.load && wb_result.rd==src)
            return wb_result.value;
        return old;
    endfunction
    wire [31:0] a=bypass(x.ra,xa,mv,m,writeback,w);
    wire [31:0] b=bypass(x.rb,xb,mv,m,writeback,w);
    if(M_EN) begin : m_ext
        logic busy;
        muldiv unit(.clk(clk_i),.rst(rst_i),.kill(flush),
            .start(md_active && !busy),.take(advance_x && md_active),
            .op(x.f3),.a,.b,.busy,.done(md_done),.value(md_value));
    end else begin : base_only
        assign md_done=0;
        assign md_value=0;
    end
    execute32 #(.C_EN(C_EN)) execute(.mepc,.second_fault(xsecond),.md_value,.d(x),.pc(xpc),.insn(xinsn),.a,.b,.fetch_fault(xfault),.redirect(ex_redirect),.r(ex));

    always_ff @(posedge clk_i) begin
        if(rst_i || flush) begin
            xv<=0;mv<=0;wv<=0;
        end else begin
            if(wspace) begin
                wv<=advance_m;
                if(advance_m) w<=m;
            end
            if(mspace) begin
                mv<=advance_x;
                if(advance_x) m<=ex;
            end
            if(!xv || advance_x) begin
                xv<=issue;
                // Only xv qualifies the payload. A bubble can overwrite it
                // without distributing the late hazard decision to every FF.
                x<=id; xpc<=ipc; xinsn<=insn; xfault<=ifault; xsecond<=second_fault;
                xa<=ra; xb<=rb;
            end else begin
                xa<=a; xb<=b;
            end
        end
    end
    always_comb begin
        trace_o='0;
        if(TRACE_EN && debug_entry) begin
            trace_o.valid=1; trace_o.kind=DEBUG_ENTRY; trace_o.pc=arch_pc;
            trace_o.next_pc=arch_pc; trace_o.cause={29'b0,debug_cause};
        end else if(TRACE_EN && interrupt && !rst_i) begin
            trace_o.valid=1;
            trace_o.kind=INTERRUPT;
            trace_o.pc=arch_pc;
            trace_o.next_pc=mtvec;
            trace_o.cause=irq_cause;
        end else if(TRACE_EN && complete) begin
            trace_o.valid=1;
            trace_o.kind=trap ? EXCEPTION : RETIRE;
            trace_o.pc=w.pc;
            trace_o.next_pc=trap ? mtvec : w.npc;
            trace_o.insn=w.insn;
            trace_o.insn_bytes=w.fault && w.cause==1 ? 0 : (C_EN && w.insn[1:0]!=3 ? 2 : 4);
            trace_o.rd_we=writeback;
            trace_o.rd=w.rd;
            trace_o.rd_data=value;
            if(trap) begin
                trace_o.cause=cause;
                trace_o.tval=tval;
            end else if(wmem) begin
                trace_o.mem_addr=w.value;
                trace_o.mem_wdata=w.wdata;
                trace_o.mem_rdata=d_rsp_i.rdata;
                trace_o.mem_wmask=w.store ? w.mask : 0;
                trace_o.mem_rmask=w.load ? w.mask : 0;
            end
        end
    end
endmodule
