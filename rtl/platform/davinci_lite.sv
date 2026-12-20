module davinci_lite(
    input logic sys_clk,sys_rst_n,
    output logic uart_txd
);
    // 50 MHz bring-up. No PLL or gated clock. Active low asynchronous
    // assertion and synchronous release into the only application domain.
    (* ASYNC_REG="TRUE" *) logic [3:0] reset_pipe='1;
    always_ff @(posedge sys_clk or negedge sys_rst_n)
        if(!sys_rst_n) reset_pipe<='1;
        else reset_pipe<={reset_pipe[2:0],1'b0};
    // No asynchronously preset flop may drive BRAM control. Both edges
    // of the reset seen by the synchronous SoC come from this final FF.
    logic soc_reset=1;
    always_ff @(posedge sys_clk) soc_reset<=reset_pipe[3];
    mini_soc #(.ROM_FILE("jump.mem"),.RAM_FILE("app.mem")) soc(
        .clk(sys_clk),.rst(soc_reset),.sources(32'b0),.uart_rx_i(1'b1),.uart_tx_o(uart_txd),.trace());
    wire matched,again,failed;
    uart_observer monitor(.clk(sys_clk),.rst(soc_reset),.tx(uart_txd),.*);
`ifdef SYNTHESIS
    // Three sticky single-bit status flags. No UPDATE or data-in path.
    wire tck,sel,cap,shift;
    logic [31:0] sr=0;
    (* ASYNC_REG="TRUE" *) logic [2:0] meta=0,flags=0;
    BSCANE2 #(.JTAG_CHAIN(2)) observer_chain(
        .SEL(sel),.TCK(tck),.CAPTURE(cap),.SHIFT(shift),.TDO(sr[0]),
        .DRCK(),.RESET(),.RUNTEST(),.TDI(),.TMS(),.UPDATE());
    always_ff @(posedge tck) begin
        meta<={failed,again,matched};
        flags<=meta;
        if(sel && cap) sr<={16'h0706,13'd0,flags};
        else if(sel && shift) sr<={1'b0,sr[31:1]};
    end
`endif
endmodule
