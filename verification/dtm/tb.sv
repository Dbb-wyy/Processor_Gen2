`timescale 1ns/1ps
module dtm_tb;
    logic tck=0, tdi=0, tms=1;
    wire tdo;
    JTAG_SIME2 #(.PART_NAME("7A35T")) tap(.TCK(tck),.TMS(tms),.TDI(tdi),.TDO(tdo));
    logic clk=0; always #10 clk=~clk;
    dtm_probe dut(.clk(clk));
    task automatic tick(input bit mode, input bit data=0);
        tms=mode; tdi=data; #50; tck=1; #50; tck=0; #20;
    endtask
    task automatic reset_tap;
        repeat(8) tick(1);
        tick(0);
    endtask
    task automatic select_ir(input logic [5:0] ir);
        tick(1); tick(1); tick(0); tick(0);
        for(int i=0;i<6;i++) tick(i==5,ir[i]);
        tick(1); tick(0);
    endtask
    task automatic dr(input logic [40:0] data,input int n,output logic [40:0] got);
        got=0;
        tick(1);tick(0);tick(0);
        for(int i=0;i<n;i++) begin
            got[i]=tdo; tick(i==n-1,data[i]);
        end
        tick(1);tick(0);
    endtask
    logic [40:0] rx;
    task automatic cs(input logic [31:0] command,input logic [1:0] expected);
        select_ir(3); dr(command,32,rx);
        if(rx!=={9'd0,17'd0,3'd3,expected,6'd7,4'd1}) $fatal(1,"DTMCS %h",rx);
        select_ir(34);
    endtask
    task automatic check_reg(input logic [6:0] addr,input logic [31:0] value);
        dr({addr,32'd0,2'd1},41,rx);
        repeat(3) tick(0);
        dr(0,41,rx);
        if(rx!=={addr,value,2'd0}) $fatal(1,"addr %h got %h want %h",addr,rx,value);
    endtask
    initial begin
        #500; reset_tap(); cs(0,0);
        dr({7'h04,32'hcafef00d,2'd2},41,rx);
        repeat(3) tick(0);
        check_reg(4,'hcafef00d);
        check_reg('h40,1);
        dr({7'h7f,32'd0,2'd1},41,rx);
        repeat(3) tick(0); dr(0,41,rx);
        if(rx[1:0]!==2) $fatal(1,"no fail");
        cs('h10000,2);
        dr({7'h41,32'd0,2'd1},41,rx);
        dr({7'h04,32'hbad,2'd2},41,rx);
        if(rx[1:0]!==3) $fatal(1,"no busy");
        #11000000;
        repeat(3) tick(0); // Resume the advertised idle clocks after TCK stops.
        cs('h10000,3);
        check_reg('h40,1);
        dr({7'h41,32'd0,2'd1},41,rx);
        #11000000;
        repeat(3) tick(0); // Resume the advertised idle clocks after TCK stops.
        dr(0,41,rx);
        if(rx!=={7'h41,32'hdcba0123,2'd0}) $fatal(1,"TCK stop %h",rx);
        dr({7'h41,32'd0,2'd1},41,rx);
        reset_tap(); #11000000; cs(0,0);
        check_reg(4,'hcafef00d);
        check_reg('h40,1);
        dr({7'h42,32'd1,2'd2},41,rx);
        repeat(3) tick(0); check_reg(4,0); check_reg('h40,0);
        $display("PASS: USER2/3 transport, failure, busy, TCK stop, TAP reset, target clear");
        $finish;
    end
endmodule
