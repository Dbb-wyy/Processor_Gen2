// Single-issue RV32I with optional M and C. SYS_EN adds machine mode and FENCE.I.
module core32 #(
    parameter logic [31:0] RESET_PC=0,
    parameter bit M_EN=0, C_EN=0, FETCH_QUEUE=0, SYS_EN=0,
    parameter bit TRACE_EN=1
)(
    `include "core_ports.svh"
);
    import rv32i_pkg::*;
    import core_types_pkg::*;
    assign halted_o=0;
    assign resume_ack_o=0;
    assign dbg_req_ready_o=0;
    assign dbg_rsp_o='0;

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
    // Once D.valid has been presented it cannot be withdrawn. WB owns
    // accepted transactions. Report an IRQ on its own empty WB boundary.
    wire block_m=SYS_EN && pending && !locked;
    wire interrupt=block_m && !wv;
    wire refetch=SYS_EN && retire && w.refetch;
    wire flush=trap || interrupt || refetch;
    wire special=insn[6:0]==7'h73 || insn[6:0]==7'h0f;
    wire serial_ready=!SYS_EN || (!serial && (!special || !(xv || mv || wv)));
    if(SYS_EN) begin : privileged
        machine #(.RESET_PC(RESET_PC),.C_EN(C_EN),.M_EN(M_EN)) state_regs(
            .clk(clk_i),.rst(rst_i),.msip(msip_i),.mtip(mtip_i),.meip(meip_i),
            .retire,.exception(trap),.interrupt,.mret(w.mret),.csr(w.csr),
            .pc(w.pc),.npc(w.npc),.cause,.tval,.insn(w.insn),.operand(w.value),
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
    assign target=(trap || interrupt) ? mtvec : refetch ? w.npc : ex.npc;

    // WB->ID bypass avoids relying on LUTRAM read-during-write behavior.
    (* ram_style="distributed" *) logic [31:0] regs [0:31];
    wire [31:0] ra=id.ra==0 ? 0 : writeback && w.rd==id.ra ? value : regs[id.ra];
    wire [31:0] rb=id.rb==0 ? 0 : writeback && w.rd==id.rb ? value : regs[id.rb];
    always_ff @(posedge clk_i) if(writeback) regs[w.rd]<=value;
    wire hazard=xv && x.kind==LOAD && x.we &&
        ((id.use_a && id.ra==x.rd) || (id.use_b && id.rb==x.rd));
    // Hold only actual dependent readers for the additional cycle. The
    // WB->ID path bypasses a load directly into the EX input registers.
    wire wait_load=mv && m.load && m.we &&
        ((id.use_a && id.ra==m.rd) || (id.use_b && id.rb==m.rd));
    assign issue=serial_ready && x_ready && !wait_load && iv && mspace && wspace && !hazard && !redirect && !rst_i;

    // Nearest producer wins. If a load is delayed in WB the held EX
    // instruction cannot advance until the successful response arrives.
    function automatic logic [31:0] bypass(input logic [4:0] src,input logic [31:0] old);
        if(mv && m.we && m.rd==src && !m.load) return m.value;
        if(writeback && !w.load && w.rd==src) return w.value;
        return old;
    endfunction
    wire [31:0] a=bypass(x.ra,xa);
    wire [31:0] b=bypass(x.rb,xb);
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
        if(TRACE_EN && interrupt && !rst_i) begin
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
