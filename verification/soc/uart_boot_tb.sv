module uart_boot_tb;
    bit clk,rst_n;
    wire tx;
    always #10 clk=!clk;
    davinci_lite board(.sys_clk(clk),.sys_rst_n(rst_n),.uart_txd(tx));
    always @(posedge clk)
        if(board.soc.trace.valid && board.soc.trace.kind!=core_types_pkg::RETIRE)
            $fatal(1,"trap at %h: %d",board.soc.trace.pc,board.soc.trace.cause);
    task automatic receive(input string line);
        byte data;
        for(int n=0;n<line.len();n++) begin
            @(negedge tx);
            #4340;
            if(tx!==0) $fatal(1,"bad start");
            for(int k=0;k<8;k++) begin
                #8681;
                data[k]=tx;
            end
            #8681;
            if(tx!==1 || data!=line[n]) $fatal(1,"byte %0d got %x want %x",n,data,line[n]);
        end
    endtask
    initial begin
        repeat(200) #1000000;$fatal(1,"serial timeout");
    end
    initial begin
        repeat(8) @(negedge clk);
        rst_n=1;
        if($test$plusargs("bubble")) begin
            receive("\r\n=== RV32I Bubble Sort Demo ===\r\n");
            receive("Before: 8 3 6 2 9 1 5 4 7\r\n");
            receive("After : 1 2 3 4 5 6 7 8 9\r\n");
            receive("Check : PASS\r\n");
            assert(board.failed); // legacy payload must not match the M07 signature
            $display("PASS: first generation bubble sort, all UART bytes");
            $finish;
        end
        receive("GEN2 RV32I C PASS 43\r\n");
        repeat(4) @(posedge clk);
        assert(board.matched && !board.failed);
        @(negedge clk);rst_n=0;
        repeat(10) @(negedge clk);
        rst_n=1;
        receive("GEN2 RV32I C PASS 43\r\n");
        repeat(4) @(posedge clk);
        assert(board.matched && !board.again && !board.failed);
        receive("GEN2 RV32I C PASS 43\r\n");
        repeat(4) @(posedge clk);
        assert(board.again && !board.failed);
        $display("PASS: 50 MHz C boot and warm reset, UART 115200 8N1 decoded three lines");
        $finish;
    end
endmodule
