module sd_tb #(parameter int HZ=50000000, parameter bit BOOT=0);
    bit clk,external_rst=1,uart_rx_i=1;
    always #1 clk=!clk;
    localparam int DIV=(HZ+57600)/115200;
    logic [31:0] dout,oe;
    logic [3:0] pwm;
    logic uart_tx_o,cs_n,sck,mosi,scl_low,sda_low;
    core_types_pkg::trace_t trace;
    logic miso;
    io_soc #(.CLK_HZ(HZ),.ROM_FILE(BOOT ? "rv32imc_zicsr_zifencei/boot/image.mem" : "rv32i/jump/image.mem"),
        .RAM_FILE(BOOT ? "" : "rv32imc_zicsr_zifencei/app/image.mem"))
        dut(.dmi_request('0),.dmi_valid(1'b0),.dmi_response(),.dmi_done(),
            .flash_in(4'hf),.flash_cs_n(),.flash_sck(),.flash_drive(),.flash_out(),.pins(32'ha5),.scl_i(!scl_low),.sda_i(!sda_low),.*);
    sdhc_model card(.present(dout!=1),.*);
    int cycles,rx,tx;
    always @(posedge clk) if(!external_rst) begin
        cycles++;
        if(dut.ack[2]) rx++;
        if(dut.ack[3]) tx++;
        if(trace.valid && trace.kind!=core_types_pkg::RETIRE && !($test$plusargs("shell") && (trace.kind==core_types_pkg::INTERRUPT || (trace.kind==core_types_pkg::EXCEPTION && trace.cause==11))))
            $fatal(1,"trap pc=%x cause=%x tval=%x",trace.pc,trace.cause,trace.tval);
        if(dout[31] || cycles>30000000) $fatal(1,"error %h pc=%x",dout,trace.pc);
    end
    task automatic send_byte(input byte value);
        uart_rx_i=0; repeat(DIV) @(negedge clk);
        for(int i=0;i<8;i++) begin uart_rx_i=value[i]; repeat(DIV) @(negedge clk); end
        uart_rx_i=1; repeat(DIV) @(negedge clk);
    endtask
    task automatic receive_byte(input byte value);
        @(negedge uart_tx_o);
        repeat(DIV/2) @(negedge clk); assert(!uart_tx_o);
        for(int i=0;i<8;i++) begin
            repeat(DIV) @(negedge clk); assert(uart_tx_o==value[i]);
        end
        repeat(DIV) @(negedge clk); assert(uart_tx_o);
    endtask
    task automatic exchange(input string cmd,input string response);
        fork
            begin for(int i=0;i<cmd.len();i++) send_byte(cmd[i]); end
            begin for(int i=0;i<response.len();i++) receive_byte(response[i]); end
        join
    endtask
    bit launched;
    always @(posedge clk) if(trace.valid && trace.pc>=soc_map_pkg::MAIN_RAM_BASE) launched<=1;
    initial begin
        string msg;
        msg="GEN2 RV32I C PASS 43\r\n";
        repeat(5) @(negedge clk); external_rst=0;
        if(BOOT) begin
            if($test$plusargs("shell")) begin
                exchange("", "rv:/> ");
                exchange("unknown\r\n","unknown\r\nERR\r\nrv:/> ");
                exchange("put hello\r","put hello\r\nOK\r\nrv:/> ");
                exchange("gex\010t\n","gex\010 \010t\r\nhello\r\nrv:/> ");
                if($test$plusargs("shell_input")) begin
                    exchange("pwd\n","pwd\r\n/\r\nrv:/> ");
                    exchange("ls -h\n","ls -h\r\nls [DIR]     List files and directories\r\nrv:/> ");
                    exchange("clear\n","clear\r\n\033[2J\033[Hrv:/> ");
                    exchange("mkdir DOC\n","mkdir DOC\r\nOK\r\nrv:/> ");
                    exchange("cd doc\n","cd doc\r\nrv:/DOC> ");
                    exchange("put local\n","put local\r\nOK\r\nrv:/DOC> ");
                    exchange("get\n","get\r\nlocal\r\nrv:/DOC> ");
                    exchange("ls\n","ls\r\nNOTE.TXT\r\nrv:/DOC> ");
                    exchange("cd ..\n","cd ..\r\nrv:/> ");
                    exchange("tree\n","tree\r\n/\r\n|-- BOOT.BIN\r\n|-- APP.BIN\r\n|-- NOTE.TXT\r\n|-- DOC/\r\n|   |-- NOTE.TXT\r\nrv:/> ");
                    exchange("cd /DOC\n","cd /DOC\r\nrv:/DOC> ");
                    exchange("cd BAD\n","cd BAD\r\nERR\r\nrv:/DOC> ");
                    exchange("pwd\n","pwd\r\n/DOC\r\nrv:/DOC> ");
                    $display("PASS directory prompt, pwd, ls, tree, cd, clear, help and local notes");
                end
                exchange("boot\n","boot\r\nOK\r\n");
                if ($test$plusargs("shell_input")) begin
                    exchange("", "GEN2 UART | help | Ctrl+C: shell\r\napp> ");
                    exchange("hex\010llo\r\n","hex\010 \010llo\r\nYou typed: hello\r\napp> ");
                    exchange("upper Rv32\n","upper Rv32\r\nRV32\r\napp> ");
                    exchange("len hello world\r","len hello world\r\n11\r\napp> ");
                    $display("PASS interactive APP.BIN UART input, editing, upper and len");
                end else exchange("",msg);
                exchange("\003","^C\r\nrv:/> ");
                exchange("get\r\n","get\r\nhello\r\nrv:/> ");
                assert(card.writes>0 && rx>0 && tx>0 && dut.sys.cause==2 && !dut.sys.bootsel);
                $display("PASS SD Shell echo and editing, put/get, APP.BIN and Ctrl+C return");
            end else if($test$plusargs("bad")) begin
                wait(card.reads>=3);
                repeat(250000) @(negedge clk);
                fork
                    begin send_byte("G"); send_byte("2"); send_byte("U"); send_byte("1"); end
                    receive_byte("H");
                join
                assert(!launched);
                $display("PASS corrupt SD CRC rejected, UART recovery handshake");
            end else begin
                for(int j=0;j<msg.len();j++) receive_byte(msg[j]);
                assert(launched);
                $display("PASS ROM -> FAT32 BOOT.BIN -> GCC hello UART");
            end
            if(!$test$plusargs("shell")) assert(card.writes==0 && rx==0 && tx==0);
            $finish;
        end else begin
        wait(dout==3);
        if($test$plusargs("fs")) begin
            assert(cs_n && card.writes>=3 && card.reads>=4 && tx==card.writes*512 && rx==card.reads*512);
            $display("PASS FatFs FAT32 LOG.BIN 777 bytes remount + compare, reads=%0d writes=%0d",card.reads,card.writes);
            $finish;
        end else begin
        assert(cs_n && card.reads==2 && card.writes==1);
        if($test$plusargs("dma")) begin assert(rx==1024 && tx==512); end
        else begin assert(rx==0 && tx==0); end
        $display("PASS SDHC CMD24/17 512-byte compare + removal/reinit, DMA RX=%0d TX=%0d",rx,tx);
        $finish;
        end
        end
    end
endmodule
