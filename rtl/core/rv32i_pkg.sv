package rv32i_pkg;
    typedef enum logic [3:0] {
        INVALID, REG_OP, IMM_OP, LUI, AUIPC, JAL, JALR, BRANCH,
        LOAD, STORE, FENCE, ECALL, EBREAK, MD_OP
    } kind_t;
    typedef struct packed {
        kind_t kind;
        logic [2:0] f3;
        logic alt, use_a, use_b, we;
        logic [4:0] ra,rb,rd;
        logic [31:0] imm;
    } decode_t;
    typedef struct packed {
        logic [31:0] pc,insn,npc,value;
        logic [4:0] rd;
        logic we,load,store;
        logic [2:0] f3;
        logic [3:0] mask;
        logic [31:0] wdata;
        logic fault;
        logic [3:0] cause;
        logic [31:0] tval;
    } result_t;

    function automatic decode_t decode(input logic [31:0] i, input logic m_en);
        decode_t d;
        logic [6:0] f7;
        d='0;
        f7=i[31:25];
        d.f3=i[14:12];
        d.ra=i[19:15]; d.rb=i[24:20]; d.rd=i[11:7];
        d.imm={{20{i[31]}},i[31:20]};
        case(i[6:0])
            7'h33: begin
                d.alt=i[30];
                if(m_en && f7==1) d.kind=MD_OP;
                if(f7==0 || (f7==32 && (d.f3==0 || d.f3==5))) d.kind=REG_OP;
            end
            7'h13: begin
                d.alt=i[30] && d.f3==5;
                case(d.f3)
                    1: if(f7==0) d.kind=IMM_OP;
                    5: if(f7==0 || f7==32) d.kind=IMM_OP;
                    default: d.kind=IMM_OP;
                endcase
            end
            7'h37,7'h17: begin
                d.kind=i[5] ? LUI : AUIPC;
                d.imm={i[31:12],12'b0};
            end
            7'h6f: begin
                d.kind=JAL;
                d.imm={{12{i[31]}},i[19:12],i[20],i[30:21],1'b0};
            end
            7'h67: if(d.f3==0) d.kind=JALR;
            7'h63: begin
                if(d.f3!=2 && d.f3!=3) d.kind=BRANCH;
                d.imm={{20{i[31]}},i[7],i[30:25],i[11:8],1'b0};
            end
            7'h03: if(d.f3<=2 || d.f3==4 || d.f3==5) d.kind=LOAD;
            7'h23: begin
                if(d.f3<=2) d.kind=STORE;
                d.imm={{20{i[31]}},i[31:25],i[11:7]};
            end
            7'h0f: if(d.f3==0) d.kind=FENCE;
            7'h73: begin
                if(i==32'h00000073) d.kind=ECALL;
                if(i==32'h00100073) d.kind=EBREAK;
            end
            default: d.kind=INVALID;
        endcase
        d.use_a=d.kind inside {MD_OP,REG_OP,IMM_OP,JALR,BRANCH,LOAD,STORE};
        d.use_b=d.kind inside {MD_OP,REG_OP,BRANCH,STORE};
        d.we=d.rd!=0 && (d.kind inside {MD_OP,REG_OP,IMM_OP,LUI,AUIPC,JAL,JALR,LOAD});
        return d;
    endfunction

    function automatic logic [31:0] load_value(input logic [31:0] raw,
        input logic [1:0] offset,input logic [2:0] f3);
        logic [31:0] v;
        v=raw >> {offset,3'b0};
        case(f3)
            0: return {{24{v[7]}},v[7:0]};
            1: return {{16{v[15]}},v[15:0]};
            4: return {24'b0,v[7:0]};
            5: return {16'b0,v[15:0]};
            default: return v;
        endcase
    endfunction
endpackage
