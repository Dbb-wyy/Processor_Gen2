// RV32 integer C. Zero is the illegal sentinel. Quadrant 3 belongs to
// the full-width fetch path. The caller preserves the raw halfword and PC.
module expand16(input logic [15:0] c, output logic [31:0] insn);
    wire [4:0] rd=c[11:7],rs=c[6:2];
    wire [4:0] p={2'b01,c[9:7]},q={2'b01,c[4:2]};
    wire [11:0] imm={{7{c[12]}},c[6:2]};
    wire [11:0] small_sp={2'b0,c[10:7],c[12:11],c[5],c[6],2'b0};
    wire [11:0] large_sp={{3{c[12]}},c[4:3],c[5],c[2],c[6],4'b0};
    wire [11:0] off={5'b0,c[5],c[12:10],c[6],2'b0};
    wire [11:0] lwsp={4'b0,c[3:2],c[12],c[6:4],2'b0};
    wire [11:0] swsp={4'b0,c[8:7],c[12:9],2'b0};
    wire [20:0] j={{10{c[12]}},c[8],c[10:9],c[6],c[7],c[2],c[11],c[5:3],1'b0};
    wire [12:0] b={{5{c[12]}},c[6:5],c[2],c[11:10],c[4:3],1'b0};
    always_comb begin
        insn=0;
        case({c[1:0],c[15:13]})
            5'b00_000: if(small_sp!=0) insn={small_sp,5'd2,3'b000,q,7'h13};
            5'b00_010: insn={off,p,3'b010,q,7'h03};
            5'b00_110: insn={off[11:5],q,p,3'b010,off[4:0],7'h23};
            5'b01_000: insn={imm,rd,3'b000,rd,7'h13};
            5'b01_001,5'b01_101:
                insn={j[20],j[10:1],j[11],j[19:12],4'b0,!c[15],7'h6f};
            5'b01_010: insn={imm,5'd0,3'b000,rd,7'h13};
            5'b01_011: if(imm!=0) begin
                if(rd==2) insn={large_sp,rd,3'b000,rd,7'h13};
                else insn={{8{c[12]}},imm,rd,7'h37};
            end
            5'b01_100: case(c[11:10])
                0,1: if(!c[12]) insn={1'b0,c[10],5'b0,rs,p,3'b101,p,7'h13};
                2: insn={imm,p,3'b111,p,7'h13};
                3: if(!c[12]) case(c[6:5])
                    0: insn={7'h20,q,p,3'b000,p,7'h33};
                    1: insn={7'h00,q,p,3'b100,p,7'h33};
                    2: insn={7'h00,q,p,3'b110,p,7'h33};
                    3: insn={7'h00,q,p,3'b111,p,7'h33};
                endcase
            endcase
            5'b01_110,5'b01_111:
                insn={b[12],b[10:5],5'b0,p,2'b0,c[13],b[4:1],b[11],7'h63};
            5'b10_000: if(!c[12]) insn={7'b0,rs,rd,3'b001,rd,7'h13};
            5'b10_010: if(rd!=0) insn={lwsp,5'd2,3'b010,rd,7'h03};
            5'b10_100: begin
                if(rs!=0) insn={7'b0,rs,(c[12]?rd:5'd0),3'b0,rd,7'h33};
                else if(rd!=0) insn={12'b0,rd,3'b0,4'b0,c[12],7'h67};
                else if(c[12]) insn=32'h00100073;
            end
            5'b10_110: insn={swsp[11:5],rs,5'd2,3'b010,swsp[4:0],7'h23};
            default: insn=0;
        endcase
    end
endmodule
