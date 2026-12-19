module execute32 #(parameter bit C_EN=0)(
    input rv32i_pkg::decode_t d,
    input logic [31:0] pc,insn,a,b,
    input logic fetch_fault,second_fault,
    input logic [31:0] md_value,mepc,
    output logic redirect,
    output rv32i_pkg::result_t r
);
    import rv32i_pkg::*;
    logic [31:0] rhs,alu,addr,seq,target;
    logic taken,misaligned;
    always_comb begin
        rhs=d.kind==IMM_OP ? d.imm : b;
        case(d.f3)
            0: alu=d.alt ? a-rhs : a+rhs;
            1: alu=a<<rhs[4:0];
            2: alu={31'b0,$signed(a)<$signed(rhs)};
            3: alu={31'b0,a<rhs};
            4: alu=a^rhs;
            5: alu=d.alt ? $unsigned($signed(a)>>>rhs[4:0]) : a>>rhs[4:0];
            6: alu=a|rhs;
            7: alu=a&rhs;
        endcase
        case(d.f3[2:1])
            2: taken=$signed(a)<$signed(b);
            3: taken=a<b;
            default: taken=a==b;
        endcase
        taken=taken^d.f3[0];
        seq=pc+(C_EN && insn[1:0]!=3 ? 2 : 4);
        redirect=d.kind==JAL || d.kind==JALR || (d.kind==BRANCH && taken);
        target=pc+d.imm;
        addr=a+d.imm;
        misaligned=(d.f3[1] && |addr[1:0]) || (d.f3[0] && addr[0]);
        r='0;
        r.pc=pc; r.insn=insn; r.npc=seq;
        r.we=d.we; r.rd=d.rd; r.f3=d.f3;
        case(d.kind)
            REG_OP,IMM_OP: r.value=alu;
            MD_OP: r.value=md_value;
            LUI: r.value=d.imm;
            AUIPC: r.value=target;
            JAL,JALR: begin
                r.value=seq;
                r.npc=d.kind==JAL ? target : {addr[31:1],1'b0};
            end
            BRANCH: if(taken) r.npc=target;
            LOAD,STORE: begin
                r.load=d.kind==LOAD;
                r.store=d.kind==STORE;
                r.value=addr;
                r.wdata=b<<{addr[1:0],3'b0};
                case(d.f3[1:0])
                    0: r.mask=4'b0001<<addr[1:0];
                    1: r.mask=4'b0011<<addr[1:0];
                    default: r.mask=4'hf;
                endcase
                if(misaligned) begin
                    r.fault=1; r.cause=r.store ? 6 : 4; r.tval=addr;
                end
            end
            SYSTEM_OP: begin
                r.csr=insn[6:0]==7'h73 && d.f3!=0;
                r.mret=insn==32'h30200073;
                r.refetch=r.mret || insn[6:0]==7'h0f;
                if(r.mret) r.npc=mepc;
                r.value=a;
                if(r.csr && !legal_csr(insn)) begin
                    r.fault=1; r.cause=2; r.tval=insn;
                end
            end
            FENCE: ; // In-order single-outstanding LSU; no later access passes it.
            ECALL: begin r.fault=1; r.cause=11; end
            EBREAK: begin r.fault=1; r.cause=3; r.tval=pc; end
            default: begin r.fault=1; r.cause=2; r.tval=insn; end
        endcase
        if(!C_EN && r.npc[1]) begin r.fault=1; r.cause=0; r.tval=r.npc; end
        if(fetch_fault) begin
            r.fault=1; r.cause=1; r.tval=second_fault ? pc+2 : pc; r.insn=0;
        end
        if(r.fault) begin r.we=0; r.load=0; r.store=0; end
    end
endmodule
