`timescale 1ns/1ps
// USER2 and USER3 share the physical TAP. No system clock gates the TAP.
module dtm_probe(input wire clk);
    wire cap,shift,upd,cs_sel,dmi_sel,tck,tdi,trst,tdo;
    BSCANE2 #(.JTAG_CHAIN(2)) cs (
        .CAPTURE(cap),.SHIFT(shift),.UPDATE(upd),.SEL(cs_sel),.TCK(tck),
        .TDI(tdi),.TDO(tdo),.RESET(trst),.DRCK(),.RUNTEST(),.TMS());
    BSCANE2 #(.JTAG_CHAIN(3)) dmi (
        .SEL(dmi_sel),.TDO(tdo),.CAPTURE(),.SHIFT(),.UPDATE(),.TCK(),
        .TDI(),.RESET(),.DRCK(),.RUNTEST(),.TMS());
    wire [40:0] request;
    wire [33:0] response;
    wire valid,done;
    scan_dtm transport(.*);
    mock_dmi target(.*);
endmodule

module mock_dmi(input wire clk,valid,input wire [40:0] request,
                output logic [33:0] response,output logic done);
    logic [31:0] scratch=0, writes=0;
    logic [19:0] wait_left=0;
    wire [6:0] addr=request[40:34];
    wire wr=request[1:0]==2;
    wire [31:0] data=request[33:2];
    always_comb begin
        done=valid && (addr!=7'h41 || wait_left==1);
        case(addr)
            7'h04: response={scratch,2'b00};
            7'h11: response={32'h00000c82,wr,1'b0}; // mock dmstatus
            7'h40: response={writes,wr,1'b0};
            7'h41: response={32'hdcba0123,wr,1'b0};
            7'h42: response={32'h0,2'b00}; // mock peripheral reset
            default: response=34'd2;
        endcase
    end
    always_ff @(posedge clk) begin
        if(valid && addr==7'h41 && !done)
            wait_left <= wait_left==0 ? 20'd500000 : wait_left-1'b1;
        else wait_left<=0;
        if(done && wr && addr==4) begin
            scratch<=data;
            writes<=writes+1;
        end
        if(done && wr && addr==7'h42) begin
            scratch<=0;
            writes<=0;
        end
    end
endmodule
