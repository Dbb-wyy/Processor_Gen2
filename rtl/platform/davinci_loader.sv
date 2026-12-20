// M09 bring-up, no USER chains. FPGA configuration JTAG remains native.
module davinci_loader(
    input logic sys_clk,sys_rst_n,uart_rxd,
    output logic uart_txd
);
    (* ASYNC_REG="TRUE" *) logic [3:0] reset_pipe='1;
    always_ff @(posedge sys_clk or negedge sys_rst_n)
        if(!sys_rst_n) reset_pipe<='1;
        else reset_pipe<={reset_pipe[2:0],1'b0};
    logic soc_reset=1;
    always_ff @(posedge sys_clk) soc_reset<=reset_pipe[3];
    mini_soc #(.ROM_FILE("loader.mem"),.MACHINE(1),.RX_EN(1)) soc(
        .clk(sys_clk),.rst(soc_reset),.sources(32'b0),
        .uart_rx_i(uart_rxd),.uart_tx_o(uart_txd),.trace());
endmodule
