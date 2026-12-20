module loader_tb;
    bit clk,rst_n,rx=1;
    logic tx;
    always #1 clk=!clk;
    davinci_loader dut(.sys_clk(clk),.sys_rst_n(rst_n),.uart_rxd(rx),.uart_txd(tx));
    localparam int DIV=434;
    bit allowed;
    int launches,cycles;
    logic [7:0] received[0:127];
    int produced,consumed;
    initial forever begin
        byte d;
        @(negedge tx);
        repeat(DIV/2) @(negedge clk);
        assert(!tx);
        for(int i=0;i<8;i++) begin
            repeat(DIV) @(negedge clk);
            d[i]=tx;
        end
        repeat(DIV) @(negedge clk);
        assert(tx);
        received[produced]=d;
        produced++;
    end
    task automatic check_byte(input byte expected);
        while(produced==consumed) @(negedge clk);
        assert(received[consumed]==expected)
            else $fatal(1,"reply %0d expected %x got %x",consumed,expected,received[consumed]);
        consumed++;
    endtask
    task automatic put(input byte d);
        rx=0; repeat(DIV) @(negedge clk);
        for(int i=0;i<8;i++) begin rx=d[i]; repeat(DIV) @(negedge clk); end
        rx=1; repeat(DIV) @(negedge clk);
    endtask
    task automatic send(input string path,input byte reply);
        int file,n;
        byte frame[0:2047];
        file=$fopen(path,"rb");
        assert(file!=0);
        n=$fread(frame,file);
        $fclose(file);
        for(int i=0;i<4;i++) put(frame[i]);
        check_byte("H");
        for(int i=4;i<16;i++) put(frame[i]);
        if(n>16) begin
            check_byte("D");
            for(int i=16;i<n;i++) put(frame[i]);
        end
        check_byte(reply);
        allowed=reply=="K";
    endtask
    always @(posedge clk) begin
        cycles++;
        if(cycles>40000000) $fatal(1,"timeout @%x received=%d",dut.soc.core.ipc,produced);
        if(!dut.soc_reset && dut.soc.trace.valid) begin
            assert(dut.soc.trace.kind==core_types_pkg::RETIRE)
                else $fatal(1,"trap %x at %x",dut.soc.trace.cause,dut.soc.trace.pc);
            if(dut.soc.trace.pc>=soc_map_pkg::MAIN_RAM_BASE) begin
                assert(allowed) else $fatal(1,"unverified application executed");
                if(dut.soc.trace.pc==soc_map_pkg::MAIN_RAM_BASE) launches++;
            end
        end
    end
    initial begin
        string msg;
        msg="GEN2 RV32I C PASS 43\r\n";
        repeat(8) @(negedge clk); rst_n=1;
        repeat(2000) @(negedge clk);
        put("G"); put("2"); put("U"); put("1");
        check_byte("H");
        put(8'h10);
        check_byte("E");
        assert(cycles>=25000000) else $fatal(1,"early frame timeout");
        send("bad_length.pkt","E");
        send("bad_entry.pkt","E");
        send("bad_crc.pkt","E");
        assert(launches==0);
        send("return_rom.pkt","K"); check_byte("A");
        repeat(2000) @(negedge clk);
        allowed=0;
        send("hello.pkt","K");
        for(int j=0;j<msg.len();j++) check_byte(msg[j]);
        assert(launches==2);
        repeat(DIV) @(negedge clk);
        rst_n=0; repeat(8) @(negedge clk);
        rst_n=1; allowed=0;
        repeat(2000) @(negedge clk);
        send("return_rom.pkt","K"); check_byte("A");
        assert(launches==3);
        $display("PASS: G2U1 115200 8N1 reject timeout/size/entry/CRC, run A and B, reset then reload A");
        $finish;
    end
endmodule
