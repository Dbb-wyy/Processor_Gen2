module irq_boot_tb #(parameter int HZ=100000000);
    import core_types_pkg::*;
    import soc_map_pkg::*;
    bit clk,rst=1;
    logic [31:0] sources=0;
    logic tx;
    trace_t t;
    always #1 clk=!clk;
    mini_soc #(.MACHINE(1),.CLK_HZ(HZ),.ROM_FILE("rv32i/jump/image.mem"),
               .RAM_FILE("rv32imc_zicsr_zifencei/app/image.mem"))
        dut(.clk,.rst,.sources,.trace(t),.uart_rx_i(1'b1),.uart_tx_o(tx));
    int cycles,interrupts,returns,claims,completions;
    logic [31:0] expected_pc,return_pc;
    always @(posedge clk) if(!rst) begin
        cycles++;
        if(cycles>200000) $fatal(1,"timeout pc=%x irq=%d",expected_pc,interrupts);
        if(t.valid) begin
            assert(t.pc==expected_pc) else $fatal(1,"PC %x expected %x",t.pc,expected_pc);
            expected_pc=t.next_pc;
            if(t.kind==EXCEPTION) $fatal(1,"trap pc=%x cause=%x tval=%x",t.pc,t.cause,t.tval);
            if(t.kind==INTERRUPT) begin
                assert(returns==interrupts && !t.rd_we && t.insn_bytes==0);
                case(interrupts)
                    0: assert(t.cause==32'h80000003);
                    1: assert(t.cause==32'h80000007);
                    2: assert(t.cause==32'h8000000b);
                    default: $fatal(1,"duplicate IRQ");
                endcase
                return_pc=t.pc;
                interrupts++;
            end
            if(t.insn==32'h30200073) begin
                assert(t.next_pc==return_pc && interrupts==returns+1);
                returns++;
            end
            if(t.mem_addr==PLIC_CLAIM_COMPLETE_ADDR) begin
                if(t.mem_rmask!=0) begin assert(t.mem_rdata==32); claims++; end
                if(t.mem_wmask!=0) begin assert(t.mem_wdata==32); completions++; end
            end
        end
    end
    localparam int DIV=(HZ+57600)/115200;
    initial begin
        string message;
        message="IRQ PASS\r\n";
        repeat(5) @(negedge clk);
        rst=0; sources=32'h80000000;
        @(negedge clk); sources=0;
        for(int n=0;n<message.len();n++) begin
            @(negedge tx);
            repeat(DIV/2) @(negedge clk);
            assert(!tx);
            for(int j=0;j<8;j++) begin
                repeat(DIV) @(negedge clk);
                assert(tx==message[n][j]) else $fatal(1,"UART byte %d bit %d",n,j);
            end
            repeat(DIV) @(negedge clk);
            assert(tx);
        end
        assert(interrupts==3 && returns==3 && claims==1 && completions==1);
        $display("PASS: %0d Hz C boot, MSIP -> MTIP -> MEIP, ID 32, 3 MRETs, UART IRQ PASS",HZ);
        $finish;
    end
endmodule
