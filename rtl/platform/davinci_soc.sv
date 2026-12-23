`timescale 1ns/1ps
module davinci_soc #(parameter bit DEBUG_EN=1, parameter string ROM_FILE="boot.mem")(
    input wire sys_clk,sys_rst_n,uart_rxd,sd_cd,sd_miso,
    input wire [1:0] key,
    output wire [1:0] led,
    output wire uart_txd,sd_clk,sd_mosi,sd_cs,flash_cs_n,
    inout wire iic_scl,iic_sda,
    inout wire [3:0] flash_dq,
    output wire [3:0] pwm_pin
);
    wire refclk,fb,feedback,raw,clk,locked;
    IBUF reference(.I(sys_clk),.O(refclk));
    MMCME2_BASE #(.CLKIN1_PERIOD(20.0),.DIVCLK_DIVIDE(1),
        .CLKFBOUT_MULT_F(16.0),.CLKOUT0_DIVIDE_F(8.0)) mmcm(
        .CLKIN1(refclk),.CLKFBIN(feedback),.CLKFBOUT(fb),.CLKOUT0(raw),
        .LOCKED(locked),.RST(!sys_rst_n),.PWRDWN(1'b0));
    BUFG feedback_buffer(.I(fb),.O(feedback));
    BUFG system_buffer(.I(raw),.O(clk));
    (* ASYNC_REG="TRUE" *) logic [3:0] reset_pipe='1;
    wire reset_request=!sys_rst_n || !locked;
    always_ff @(posedge clk or posedge reset_request)
        if(reset_request) reset_pipe<='1;
        else reset_pipe<={reset_pipe[2:0],1'b0};
    // Clock CCLK with CS high before the first user transaction.
    logic [5:0] startup_count=0;
    always_ff @(posedge clk) begin
        if(reset_pipe[3]) startup_count<=0;
        else if(!startup_count[5]) startup_count<=startup_count+1'b1;
    end
    wire external_rst=reset_pipe[3] || !startup_count[5];
    wire [40:0] dmi_request;
    wire [33:0] dmi_response;
    wire dmi_valid,dmi_done;
    if(DEBUG_EN) begin : user_scan
        wire cap,shift,upd,cs_sel,dmi_sel,tck,tdi,trst,tdo;
        BSCANE2 #(.JTAG_CHAIN(2)) cs(.CAPTURE(cap),.SHIFT(shift),.UPDATE(upd),
            .SEL(cs_sel),.TCK(tck),.TDI(tdi),.TDO(tdo),.RESET(trst));
        BSCANE2 #(.JTAG_CHAIN(3)) dmi(.SEL(dmi_sel),.TDO(tdo));
        scan_dtm dtm(.request(dmi_request),.response(dmi_response),.valid(dmi_valid),.done(dmi_done),.*);
    end else begin : no_scan
        assign dmi_valid=0;
        assign dmi_request=0;
    end
    wire flash_sck,flash_drive,flash_out,flash_select;
    wire cclk=startup_count[5] ? flash_sck : startup_count[2];
    STARTUPE2 startup(.CLK(1'b0),.GSR(1'b0),.GTS(1'b0),.KEYCLEARB(1'b1),
        .PACK(1'b0),.USRCCLKO(cclk),.USRCCLKTS(1'b0),.USRDONEO(1'b1),.USRDONETS(1'b1));
    assign flash_cs_n=external_rst || flash_select;
    assign flash_dq[0]=flash_drive && !external_rst ? flash_out : 1'bz;
    wire scl_low,sda_low;
    assign iic_scl=scl_low ? 1'b0 : 1'bz;
    assign iic_sda=sda_low ? 1'b0 : 1'bz;
    wire [31:0] dout,oe;
    wire [3:0] pwm;
    // Register pad data and enables together, after the 32-bit comparisons.
    logic [3:0] pwm_q=0,pwm_oe=0;
    logic [1:0] led_q=0;
    always_ff @(posedge clk) begin
        pwm_q<=pwm;
        pwm_oe<=external_rst ? 0 : oe[11:8];
        led_q<=external_rst ? 0 : dout[1:0] & oe[1:0];
    end
    assign led=led_q;
    for(genvar i=0;i<4;i++) assign pwm_pin[i]=pwm_oe[i] ? pwm_q[i] : 1'bz;
    // Keep asynchronous assertion off BRAM enables. The startup counter
    // samples reset_pipe and holds the SoC in reset for 32 startup clocks.
    io_soc #(.CLK_HZ(100000000),.DEBUG_EN(DEBUG_EN),.ROM_FILE(ROM_FILE)) soc(
        .uart_rx_i(uart_rxd),.uart_tx_o(uart_txd),.pins({29'b0,sd_cd,key}),
        .cs_n(sd_cs),.sck(sd_clk),.mosi(sd_mosi),.miso(sd_miso),
        .scl_i(iic_scl),.sda_i(iic_sda),.flash_cs_n(flash_select),.flash_in(flash_dq),
        .external_rst(!startup_count[5]),.trace(),.*);
endmodule
