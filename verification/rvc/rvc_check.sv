// Match every architecturally active ID field against expansion + RV32I.
module rvc_check(input logic [15:0] c, output logic [31:0] insn, output logic mismatch);
    import rv32i_pkg::*;
    expand16 reference(.c,.insn);
    decode_t a,b;
    always_comb begin
        a=decode(insn,1'b0,1'b1);
        b=decode16(c);
        mismatch=a.kind!=b.kind || a.use_a!=b.use_a || a.use_b!=b.use_b || a.we!=b.we ||
                 (a.use_a && a.ra!=b.ra) || (a.use_b && a.rb!=b.rb) || (a.we && a.rd!=b.rd);
        if(a.kind inside {IMM_OP,REG_OP,LOAD,STORE,BRANCH}) mismatch |= a.f3!=b.f3;
        if(a.kind inside {IMM_OP,REG_OP}) mismatch |= a.alt!=b.alt;
        if(a.kind inside {IMM_OP,LOAD,STORE,BRANCH,LUI,JAL,JALR}) mismatch |= a.imm!=b.imm;
    end
endmodule
