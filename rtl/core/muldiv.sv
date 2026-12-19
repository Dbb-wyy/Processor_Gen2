// Blocking RV32M execution unit. op is funct3. Count the start and take
// edges in the EX occupancy. No combinational division or remainder.
module muldiv(
    input logic clk,rst,kill,start,take,
    input logic [2:0] op,
    input logic [31:0] a,b,
    output logic busy,done,
    output logic [31:0] value
);
    typedef enum logic [1:0] {IDLE,MULTIPLY,DIVIDE,RESULT} state_t;
    state_t state;
    logic [2:0] cmd;
    logic signed [32:0] x,y;
    (* use_dsp="yes" *) logic signed [65:0] product;
    logic [31:0] divisor,quotient,remainder;
    logic neg_q,neg_r;
    logic [4:0] step;
    wire [32:0] trial={remainder,quotient[31]}-{1'b0,divisor};
    wire [31:0] selected=cmd[1] ? remainder : quotient;
    assign busy=state!=IDLE;
    assign done=state==RESULT;
    always_comb begin
        if(!cmd[2]) value=cmd==0 ? product[31:0] : product[63:32];
        else if(cmd[1] ? neg_r : neg_q) value=-selected;
        else value=selected;
    end
    always_ff @(posedge clk) begin
        if(rst || kill) state<=IDLE;
        else case(state)
            IDLE: if(start) begin
                cmd<=op;
                if(!op[2]) begin
                    x<={(op==1 || op==2) && a[31],a};
                    y<={op==1 && b[31],b};
                    state<=MULTIPLY;
                end else begin
                    // Unsigned magnitude handles INT_MIN. With zero divisor
                    // every trial succeeds, leaving all ones and abs(a).
                    neg_r<=!op[0] && a[31];
                    neg_q<=!op[0] && (a[31]^b[31]) && b!=0;
                    quotient<=!op[0] && a[31] ? -a : a;
                    divisor<=!op[0] && b[31] ? -b : b;
                    remainder<=0;
                    step<=0;
                    state<=DIVIDE;
                end
            end
            MULTIPLY: begin
                product<=x*y;
                state<=RESULT;
            end
            DIVIDE: begin
                quotient<={quotient[30:0],!trial[32]};
                remainder<=trial[32] ? {remainder[30:0],quotient[31]} : trial[31:0];
                step<=step+1'b1;
                if(step==31) state<=RESULT;
            end
            RESULT: if(take) state<=IDLE;
        endcase
    end
endmodule
