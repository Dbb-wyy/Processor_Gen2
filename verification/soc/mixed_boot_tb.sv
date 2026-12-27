module mixed_boot_tb;
    localparam int HZ=100000000;
    localparam int UART_DIV=(HZ+57600)/115200;
    localparam int BOOT_SHELL=1,BOOT_FLASH=3;
    bit clk,external_rst=1,uart_rx_i=1,dmi_valid;
    always #1 clk=!clk;
    logic [31:0] dout,oe;
    logic [3:0] pwm,flash_in;
    logic uart_tx_o,cs_n,sck,mosi,miso,scl_low,sda_low;
    logic flash_cs_n,flash_sck,flash_drive,flash_out,dmi_done;
    logic [40:0] dmi_request;
    logic [33:0] dmi_response;
    core_types_pkg::trace_t trace;

    io_soc #(.CLK_HZ(HZ),.DEBUG_EN(1),.ROM_FILE("boot.mem"))
        dut(.pins(0),.scl_i(!scl_low),.sda_i(!sda_low),.*);
    sdhc_model card(.present(1'b1),.*);
    flash_model flash(.*);

    string scenario;
    int cycles,sd_selects,sd_clock_edges,sd_reads,sd_packet_reads,flash_selects;
    logic [31:0] boot_lba;
    bit launched;
    byte unsigned uart_packet[2048];

    always @(negedge cs_n) if(!external_rst) sd_selects++;
    always @(posedge sck) if(!external_rst) sd_clock_edges++;
    always @(negedge flash_cs_n) if(!external_rst) begin
        flash_selects++;
        if(scenario=="sd-to-flash")
            assert(sd_packet_reads>0 && cs_n) else $fatal(1,"Flash selected before SD packet read completed");
    end
    always @(posedge clk) if(!external_rst) begin
        cycles++;
        assert(!card.writing && card.writes==0) else $fatal(1,"ROM attempted an SD write");
        if(card.reads!=sd_reads) begin
            sd_reads=card.reads;
            if(card.arg==boot_lba) sd_packet_reads++;
        end
        if(trace.valid) begin
            assert(trace.kind==core_types_pkg::RETIRE)
                else $fatal(1,"trap pc=%x cause=%x",trace.pc,trace.cause);
            if(trace.pc>=soc_map_pkg::MAIN_RAM_BASE &&
               trace.pc-soc_map_pkg::MAIN_RAM_BASE<soc_map_pkg::MAIN_RAM_SIZE) launched=1;
        end
        if(cycles>5000000)
            $fatal(1,"timeout %s pc=%x SD reads=%0d Flash words=%0d",scenario,trace.pc,sd_reads,flash.words);
    end

    task automatic dmi_write(input logic [6:0] address,input int value);
        dmi_request={address,value,2'd2}; dmi_valid=1;
        @(posedge clk);
        assert(dmi_done && dmi_response[1:0]==0);
        @(negedge clk); dmi_valid=0;
        repeat(3) @(negedge clk);
    endtask
    task automatic set_boot_mode(input int mode);
        dmi_write('h10,1); dmi_write('h71,mode);
        dmi_write('h10,3); dmi_write('h10,1);
    endtask
    task automatic send_byte(input byte value);
        uart_rx_i=0; repeat(UART_DIV) @(negedge clk);
        for(int i=0;i<8;i++) begin
            uart_rx_i=value[i]; repeat(UART_DIV) @(negedge clk);
        end
        uart_rx_i=1; repeat(UART_DIV) @(negedge clk);
    endtask
    task automatic receive(input string message);
        byte actual;
        for(int k=0;k<message.len();k++) begin
            @(negedge uart_tx_o);
            repeat(UART_DIV/2) @(negedge clk); assert(!uart_tx_o);
            for(int bit_index=0;bit_index<8;bit_index++) begin
                repeat(UART_DIV) @(negedge clk); actual[bit_index]=uart_tx_o;
            end
            assert(actual==message[k])
                else $fatal(1,"%s UART byte %0d: expected %02x got %02x",scenario,k,message[k],actual);
            repeat(UART_DIV) @(negedge clk); assert(uart_tx_o);
        end
    endtask
    task automatic upload_packet;
        int fd,size;
        fd=$fopen("uart.bin","rb");
        assert(fd!=0) else $fatal(1,"missing simulated UART packet");
        size=$fread(uart_packet,fd);
        assert(size>16 && $fgetc(fd)==-1) else $fatal(1,"invalid simulated UART packet size");
        $fclose(fd);
        fork
            begin for(int i=0;i<4;i++) send_byte(uart_packet[i]); end
            receive("H");
        join
        fork
            begin for(int i=4;i<16;i++) send_byte(uart_packet[i]); end
            receive("D");
        join
        fork
            begin for(int i=16;i<size;i++) send_byte(uart_packet[i]); end
            receive("K");
        join
    endtask

    initial begin
        assert($value$plusargs("case=%s",scenario) && $test$plusargs("fs"));
        repeat(5) @(negedge clk);
        // The fixture places BOOT.BIN in cluster 3, directly after the root cluster.
        boot_lba=32'({card.disk[15],card.disk[14]}) +
                 {card.disk[39],card.disk[38],card.disk[37],card.disk[36]} * 32'(card.disk[16]) + 1;
        external_rst=0;
        case(scenario)
            "sd-first": begin
                receive("MIXED SD\r\n");
                assert(sd_packet_reads>0 && flash_selects==0 && flash.words==0);
            end
            "force-flash": begin
                set_boot_mode(BOOT_FLASH);
                receive("G2R1 flash OK\r\nMIXED FLASH\r\n");
                assert(sd_selects==0 && sd_clock_edges==0 && sd_reads==0);
                assert(flash_selects==flash.words && flash.words==(flash.size+3)/4);
            end
            "sd-to-flash": begin
                receive("MIXED FLASH\r\n");
                assert(sd_packet_reads>0 && flash_selects==flash.words && flash.words==(flash.size+3)/4);
            end
            "strict-sd": begin
                set_boot_mode(BOOT_SHELL);
                receive("G2R1 shell FALLBACK UART\r\n");
                assert(!launched && sd_packet_reads>0 && flash_selects==0);
                upload_packet();
                receive("MIXED UART\r\n");
                assert(flash_selects==0 && flash.words==0);
            end
            default: $fatal(1,"unknown mixed boot case %s",scenario);
        endcase
        assert(launched && card.writes==0 && dut.boot_mode==0);
        $display("PASS mixed boot %s SD selects=%0d clocks=%0d reads=%0d packet_reads=%0d writes=%0d Flash selects=%0d words=%0d",
                 scenario,sd_selects,sd_clock_edges,sd_reads,sd_packet_reads,card.writes,flash_selects,flash.words);
        $finish;
    end
endmodule
