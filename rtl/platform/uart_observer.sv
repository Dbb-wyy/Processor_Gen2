// M07 test instrument. Watch only the TX wire, never the CPU or APB.
// Sample the middle of each 8N1 bit using the 50 MHz board clock.
module uart_observer(input wire clk,rst,tx, output logic matched,again,failed);
    localparam logic [175:0] EXPECTED={"GEN2 RV32I C PASS 43",8'h0d,8'h0a};
    logic [8:0] delay_count;
    logic [3:0] phase;
    logic [7:0] data;
    logic [4:0] index;
    always_ff @(posedge clk) begin
        if(rst) begin
            phase<=0; index<=0;
            matched<=0;again<=0;failed<=0;
        end else if(phase==0) begin
            if(!tx) begin
                delay_count<=216;
                phase<=1;
            end
        end else if(delay_count!=0) delay_count<=delay_count-1'b1;
        else begin
            delay_count<=433;
            phase<=phase+1'b1;
            case(phase)
                1: if(tx) begin failed<=1;phase<=0;end
                10: begin
                    phase<=0;
                    if(!tx || data!=EXPECTED[175-index*8-:8]) failed<=1;
                    if(index==21) begin
                        index<=0; matched<=1; again<=matched;
                    end else index<=index+1'b1;
                end
                default: data<={tx,data[7:1]};
            endcase
        end
    end
endmodule
