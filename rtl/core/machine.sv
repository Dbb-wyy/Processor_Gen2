// One M-mode hart. CSR instructions are serialized by core32. Their
// read value, write and retirement all refer to the same WB edge.
module machine #(
    parameter logic [31:0] RESET_PC=0,
    parameter bit C_EN=1, M_EN=1
)(
    input logic clk,rst,msip,mtip,meip,
    input logic debug_halt,debug_resume,debug_write,
    input logic [31:0] debug_pc,
    input logic retire,exception,interrupt,mret,csr,
    input logic [31:0] pc,npc,cause,tval,insn,operand,
    output logic [31:0] csr_value,mtvec,mepc,arch_pc,irq_cause,
    output logic pending
);
    logic mie_global,mpie;
    logic [31:0] mie,mscratch,mcause,mtval;
    logic [63:0] cycles,instret;
    logic inhibit_cy,inhibit_ir;
    wire [31:0] mip={20'b0,meip,3'b0,mtip,3'b0,msip,3'b0};
    wire [31:0] active=mie & mip;
    assign pending=mie_global && |active;
    assign irq_cause=active[11] ? 32'h8000000b :
                     active[3] ? 32'h80000003 : 32'h80000007;

    wire [11:0] addr=insn[31:20];
    wire [1:0] command=insn[13:12];
    wire [4:0] src=insn[19:15];
    wire [31:0] arg=insn[14] ? {27'b0,src} : operand;
    wire read_enable=csr && (command!=1 || insn[11:7]!=0);
    wire write_enable=debug_write || (csr && retire && (command==1 || src!=0));
    wire [31:0] update=command==1 ? arg : command==2 ? csr_value | arg : csr_value & ~arg;
    always_comb begin
        csr_value=0;
        if(read_enable) case(addr)
            12'h300: csr_value={19'b0,2'b11,3'b0,mpie,3'b0,mie_global,3'b0};
            12'h301: csr_value=32'h40000100 | (M_EN ? 32'h1000 : 0) | (C_EN ? 4 : 0);
            12'h304: csr_value=mie;
            12'h305: csr_value=mtvec;
            12'h320: csr_value={29'b0,inhibit_ir,1'b0,inhibit_cy};
            12'h340: csr_value=mscratch;
            12'h341: csr_value=mepc;
            12'h342: csr_value=mcause;
            12'h343: csr_value=mtval;
            12'h344: csr_value=mip;
            12'hb00: csr_value=cycles[31:0];
            12'hb80: csr_value=cycles[63:32];
            12'hb02: csr_value=instret[31:0];
            12'hb82: csr_value=instret[63:32];
            default: csr_value=0;
        endcase
    end

    always_ff @(posedge clk) begin
        if(rst) begin
            arch_pc<=RESET_PC;
            mie_global<=0; mpie<=0; mie<=0;
            mtvec<=0; mepc<=0; mcause<=0; mtval<=0; mscratch<=0;
            inhibit_cy<=0; inhibit_ir<=0;
            cycles<=0; instret<=0;
        end else begin
            if(write_enable && addr==12'hb00) cycles[31:0]<=update;
            else if(write_enable && addr==12'hb80) cycles[63:32]<=update;
            else if(!debug_halt && !inhibit_cy) cycles<=cycles+1'b1;
            if(write_enable && addr==12'hb02) instret[31:0]<=update;
            else if(write_enable && addr==12'hb82) instret[63:32]<=update;
            else if(retire && !inhibit_ir) instret<=instret+1'b1;

            if(debug_resume) arch_pc<=debug_pc;
            else if(exception || interrupt) begin
                arch_pc<=mtvec;
                mepc<=interrupt ? arch_pc : pc;
                mcause<=interrupt ? irq_cause : cause;
                mtval<=interrupt ? 0 : tval;
                mpie<=mie_global;
                mie_global<=0;
            end else if(retire || debug_write) begin
                if(retire) arch_pc<=npc;
                if(retire && mret) begin
                    mie_global<=mpie;
                    mpie<=1;
                end else if(write_enable) case(addr)
                    12'h300: begin mie_global<=update[3]; mpie<=update[7]; end
                    12'h304: mie<=update & 32'h888;
                    12'h305: mtvec<={update[31:2],2'b0};
                    12'h320: begin inhibit_cy<=update[0]; inhibit_ir<=update[2]; end
                    12'h340: mscratch<=update;
                    12'h341: mepc<={update[31:2],C_EN && update[1],1'b0};
                    12'h342: if(update[31] ? update[30:0] inside {3,7,11} :
                                               update[30:0] inside {[0:7],11}) mcause<=update;
                    12'h343: mtval<=update;
                    default: ;
                endcase
            end
        end
    end
endmodule
