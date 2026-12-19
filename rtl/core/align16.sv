// Consume aligned fetch words. A crossing instruction saves its low half
// while the word stream advances. Its upper half stays stable until issue.
module align16 #(parameter bit RESET_HIGH=0)(
    input logic clk,rst,redirect,target_high,
    input logic word_valid,word_fault,issue,
    input logic [31:0] word_pc,data,
    output logic pop,valid,second_fault,
    output logic [31:0] pc,raw,expanded,wide,
    output logic [15:0] halfword,
    output logic compressed
);
    logic high,split;
    logic [15:0] saved;
    wire [15:0] first=high ? data[31:16] : data[15:0];
    wire narrow=first[1:0]!=3 && !split;
    wire save=word_valid && high && !narrow && !split && !word_fault;
    wire [31:0] decoded;
    expand16 expand(.c(first),.insn(decoded));
    assign valid=word_valid && !save;
    assign pc=split ? word_pc-2 : {word_pc[31:2],high,1'b0};
    assign wide=split ? {data[15:0],saved} : data;
    assign raw=narrow ? {16'b0,first} : wide;
    assign halfword=first;
    assign compressed=narrow;
    assign expanded=narrow ? decoded : raw;
    assign second_fault=split && word_fault;
    assign pop=save || (issue && !split && (high || !narrow));
    always_ff @(posedge clk) begin
        if(rst || redirect) begin
            high<=rst ? RESET_HIGH : target_high;
            split<=0;
        end else if(save) begin
            saved<=first;
            split<=1;
            high<=0;
        end else if(issue) begin
            split<=0;
            high<=split || (!high && narrow);
        end
    end
endmodule
