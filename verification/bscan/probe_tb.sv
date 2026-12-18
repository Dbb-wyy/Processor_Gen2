`timescale 1ns/1ps
module probe_tb;
    logic tck=0, tdi=0, tms=1;
    wire tdo;
    JTAG_SIME2 #(.PART_NAME("7A35T")) tap(.TCK(tck),.TMS(tms),.TDI(tdi),.TDO(tdo));
    bscan_probe dut();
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
    task automatic dr(input logic [63:0] data, input int n, input logic [31:0] expected, input bit check_out=1);
        logic [63:0] got;
        tick(1); tick(0); tick(0);
        for(int i=0;i<n;i++) begin
            if(i<64) got[i]=tdo;
            tick(i==n-1,i<64 ? data[i] : 1'b0);
        end
        tick(1); tick(0);
        if(check_out && got !== {expected,32'h12345678})
            $fatal(1,"got %h expected %h_12345678",got,expected);
    endtask
    initial begin
        #500; reset_tap(); select_ir(3);
        dr(0,64,0);
        dr(64'h55555555_57524954,64,0);
        dr(64'haaaaaaaa_57524954,64,'h55555555);
        dr(0,64,'haaaaaaaa);
        dr(64'h11111111_57524954,63,0,0);
        dr(64'h22222222_aea492a8,65,0,0);
        dr(0,64,'haaaaaaaa);
        select_ir(2);
        dr(64'h33333333_57524954,64,0,0);
        select_ir(3); dr(0,64,'haaaaaaaa);
        reset_tap(); select_ir(3); dr(0,64,0);
        $display("PASS: USER2 capture/shift/update, readback, length, deselect, TAP reset");
        $finish;
    end
endmodule
