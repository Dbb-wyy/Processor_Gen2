package rv32i_pkg;
    typedef enum logic [3:0] {
        INVALID, REG_OP, IMM_OP, LUI, AUIPC, JAL, JALR, BRANCH,
        LOAD, STORE, FENCE, ECALL, EBREAK, MD_OP, SYSTEM_OP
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
        logic we,load,store,csr,mret,refetch;
        logic [2:0] f3;
        logic [3:0] mask;
        logic [31:0] wdata;
        logic fault;
        logic [3:0] cause;
        logic [31:0] tval;
    } result_t;

    function automatic decode_t decode(input logic [31:0] i, input logic m_en,sys_en);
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
            7'h0f: begin
                if(d.f3==0) d.kind=FENCE;
                if(sys_en && d.f3==1) d.kind=SYSTEM_OP;
            end
            7'h73: begin
                if(sys_en && (d.f3[1:0]!=0 || i==32'h30200073 || i==32'h10500073))
                    d.kind=SYSTEM_OP;
                if(i==32'h00000073) d.kind=ECALL;
                if(i==32'h00100073) d.kind=EBREAK;
            end
            default: d.kind=INVALID;
        endcase
        d.use_a=d.kind inside {MD_OP,REG_OP,IMM_OP,JALR,BRANCH,LOAD,STORE};
        d.use_b=d.kind inside {MD_OP,REG_OP,BRANCH,STORE};
        d.we=d.rd!=0 && (d.kind inside {MD_OP,REG_OP,IMM_OP,LUI,AUIPC,JAL,JALR,LOAD});
        if(d.kind==SYSTEM_OP && i[6:0]==7'h73 && d.f3!=0) begin
            d.use_a=!d.f3[2];
            d.we=d.rd!=0;
        end
        return d;
    endfunction

    function automatic logic legal_csr(input logic [31:0] i);
        logic [11:0] addr;
        logic writes;
        addr=i[31:20];
        writes=i[13:12]==1 || i[19:15]!=0;
        case(addr)
            12'hf11,12'hf12,12'hf13,12'hf14: return !writes;
            12'h300,12'h301,12'h304,12'h305,12'h30a,12'h310,12'h31a,
            12'h320,12'h340,12'h341,12'h342,12'h343,12'h344,
            12'hb00,12'hb80,12'hb02,12'hb82: return 1;
            default: return addr inside {[12'hb03:12'hb1f],[12'hb83:12'hb9f],[12'h323:12'h33f]};
        endcase
    endfunction

    // Decode the integer C subset in parallel with the 32-bit instruction.
    // Unused source fields default to x0. Register classes p/q are x8..x15.
    function automatic decode_t decode16(input logic [15:0] c);
        decode_t d;
        logic [4:0] rd,rs,p,q;
        logic [31:0] imm;
        d='0;
        rd=c[11:7]; rs=c[6:2];
        p={2'b01,c[9:7]}; q={2'b01,c[4:2]};
        imm={{27{c[12]}},rs};
        case({c[1:0],c[15:13]})
            5'b00_000: begin // ADDI4SPN
                if(|c[12:5]) d.kind=IMM_OP;
                d.ra=2; d.rd=q;
                d.imm={22'b0,c[10:7],c[12:11],c[5],c[6],2'b0};
            end
            5'b00_010,5'b00_110: begin // LW, SW
                d.kind=c[15] ? STORE : LOAD;
                d.ra=p; d.rd=q; d.rb=q; d.f3=2;
                d.imm={25'b0,c[5],c[12:10],c[6],2'b0};
            end
            5'b01_000,5'b01_010: begin // ADDI, LI
                d.kind=IMM_OP; d.ra=c[14] ? 0 : rd; d.rd=rd; d.imm=imm;
            end
            5'b01_001,5'b01_101: begin // JAL, J
                d.kind=JAL; d.rd={4'b0,!c[15]};
                d.imm={{21{c[12]}},c[8],c[10:9],c[6],c[7],c[2],c[11],c[5:3],1'b0};
            end
            5'b01_011: begin
                d.rd=rd;
                if(rd==2) begin // ADDI16SP
                    if(imm!=0) d.kind=IMM_OP;
                    d.ra=2; d.imm={{23{c[12]}},c[4:3],c[5],c[2],c[6],4'b0};
                end else begin
                    if(imm!=0) d.kind=LUI;
                    d.imm=imm<<12;
                end
            end
            5'b01_100: begin
                d.ra=p; d.rd=p;
                case(c[11:10])
                    0,1: begin
                        if(!c[12]) d.kind=IMM_OP;
                        d.f3=5; d.alt=c[10]; d.imm={20'b0,1'b0,c[10],5'b0,rs};
                    end
                    2: begin d.kind=IMM_OP; d.f3=7; d.imm=imm; end
                    3: begin
                        if(!c[12]) d.kind=REG_OP;
                        d.rb=q; d.alt=c[6:5]==0;
                        case(c[6:5])
                            0: d.f3=0;
                            1: d.f3=4;
                            2: d.f3=6;
                            3: d.f3=7;
                        endcase
                    end
                endcase
            end
            5'b01_110,5'b01_111: begin // BEQZ, BNEZ
                d.kind=BRANCH; d.ra=p; d.f3={2'b0,c[13]};
                d.imm={{24{c[12]}},c[6:5],c[2],c[11:10],c[4:3],1'b0};
            end
            5'b10_000: begin
                if(!c[12]) d.kind=IMM_OP;
                d.ra=rd; d.rd=rd; d.f3=1; d.imm={27'b0,rs};
            end
            5'b10_010: begin
                if(rd!=0) d.kind=LOAD;
                d.ra=2; d.rd=rd; d.f3=2;
                d.imm={24'b0,c[3:2],c[12],c[6:4],2'b0};
            end
            5'b10_100: begin
                if(rs!=0) begin // MV, ADD
                    d.kind=REG_OP; d.rd=rd; d.rb=rs; d.ra=c[12] ? rd : 0;
                end else if(rd!=0) begin // JR, JALR
                    d.kind=JALR; d.ra=rd; d.rd={4'b0,c[12]};
                end else if(c[12]) d.kind=EBREAK;
            end
            5'b10_110: begin
                d.kind=STORE; d.ra=2; d.rb=rs; d.f3=2;
                d.imm={24'b0,c[8:7],c[12:9],2'b0};
            end
            default: d.kind=INVALID;
        endcase
        d.use_a=d.kind inside {REG_OP,IMM_OP,JALR,BRANCH,LOAD,STORE};
        d.use_b=d.kind inside {REG_OP,BRANCH,STORE};
        d.we=d.rd!=0 && (d.kind inside {REG_OP,IMM_OP,LUI,JAL,JALR,LOAD});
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
