// M06: single-issue RV32I. Machine CSR/IRQ/debug logic is not enabled in
// this milestone. Synchronous exceptions report to trace and vector to 0.
module core32 #(
    parameter logic [31:0] RESET_PC=0,
    parameter bit M_EN=0,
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
    fetch32 #(.RESET_PC(RESET_PC)) front(
        .clk(clk_i),.rst(rst_i),.redirect,.target,
        .req(if_req_o),.grant(if_req_ready_i),.rsp(if_rsp_i),.take(if_rsp_ready_o),
        .valid(iv),.pc(ipc),.insn,.fault(ifault),.consume(issue));

    decode_t id,x;
    result_t ex,m,w;
    logic xv,mv,wv,xfault;
    logic [31:0] xpc,xinsn,xa,xb;
    assign id=decode(insn,M_EN);

    // WB owns a memory instruction only after its request has handshaken.
    wire wmem=w.load || w.store;
    assign d_rsp_ready_o=wv && wmem && !rst_i;
    wire complete=wv && (!wmem || d_rsp_i.valid) && !rst_i;
    wire access_error=wmem && d_rsp_i.err;
    wire trap=complete && (w.fault || access_error);
    wire writeback=complete && !trap && w.we;
    wire [31:0] value=w.load ? load_value(d_rsp_i.rdata,w.value[1:0],w.f3) : w.value;
    wire wspace=!wv || complete;
    wire mmem=m.load || m.store;
    // No younger access on a failed WB. All request fields are held in MEM.
    assign d_req_o.valid=mv && mmem && wspace && !trap && !rst_i;
    assign d_req_o.addr=m.value;
    assign d_req_o.be=m.mask;
    assign d_req_o.write=m.store;
    assign d_req_o.wdata=m.wdata;
    wire advance_m=mv && wspace && (!mmem || d_req_ready_i) && !trap;
    wire mspace=!mv || advance_m;
    // Even an empty MEM slot cannot accept a consumer awaiting WB data.
    logic [31:0] md_value;
    logic md_done;
    wire md_active=M_EN && xv && x.kind==MD_OP && !xfault;
    wire x_ready=!md_active || md_done;
    wire advance_x=xv && x_ready && mspace && wspace && !trap;
    logic ex_redirect;
    wire change=advance_x && !ex.fault && ex_redirect;
    assign redirect=trap || change;
    assign target=trap ? 32'b0 : ex.npc;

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
    assign issue=x_ready && !wait_load && iv && mspace && wspace && !hazard && !redirect && !rst_i;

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
        muldiv unit(.clk(clk_i),.rst(rst_i),.kill(trap),
            .start(md_active && !busy),.take(advance_x && md_active),
            .op(x.f3),.a,.b,.busy,.done(md_done),.value(md_value));
    end else begin : base_only
        assign md_done=0;
        assign md_value=0;
    end
    execute32 execute(.md_value,.d(x),.pc(xpc),.insn(xinsn),.a,.b,.fetch_fault(xfault),.redirect(ex_redirect),.r(ex));

    always_ff @(posedge clk_i) begin
        if(rst_i || trap) begin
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
                if(issue) begin
                    x<=id; xpc<=ipc; xinsn<=insn; xfault<=ifault;
                    xa<=ra; xb<=rb;
                end
            end else begin
                xa<=a; xb<=b;
            end
        end
    end
    always_comb begin
        trace_o='0;
        if(TRACE_EN && complete) begin
            trace_o.valid=1;
            trace_o.kind=trap ? EXCEPTION : RETIRE;
            trace_o.pc=w.pc;
            trace_o.next_pc=trap ? 0 : w.npc;
            trace_o.insn=w.insn;
            trace_o.insn_bytes=w.fault && w.cause==1 ? 0 : 4;
            trace_o.rd_we=writeback;
            trace_o.rd=w.rd;
            trace_o.rd_data=value;
            if(trap) begin
                trace_o.cause=access_error ? (w.store ? 7 : 5) : {28'b0,w.cause};
                trace_o.tval=access_error ? w.value : w.tval;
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
