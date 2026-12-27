// Extended SoC. Keep the M09 board wrapper independent of unassigned pins.
module io_soc #(parameter string ROM_FILE="", RAM_FILE="",parameter int CLK_HZ=50000000, parameter bit DEBUG_EN=0)(
    input logic clk,external_rst,uart_rx_i,miso,scl_i,sda_i,
    input logic [31:0] pins,
    input logic [40:0] dmi_request,
    input logic dmi_valid,
    output logic [33:0] dmi_response,
    output logic dmi_done,
    input logic [3:0] flash_in,
    output logic flash_cs_n,flash_sck,flash_drive,flash_out,
    output logic [31:0] dout,oe,
    output logic [3:0] pwm,
    output logic uart_tx_o,cs_n,sck,mosi,scl_low,sda_low,
    output core_types_pkg::trace_t trace
);
    import core_types_pkg::*;
    import soc_map_pkg::*;
    logic rst,halted,fetch_ready,inst_ready,cpu_ready,cpu_take;
    fetch_req_t fetch;
    data_req_t cpu,dma;
    rsp_t inst,cpu_rsp,dma_rsp;
    lite_pkg::apb_t p;
    lite_pkg::apb_rsp_t q,uart_q,tx_rsp,timer_q,plic_q,gpio_q,t0_q,t1_q,sys_q,spi_q,i2c_q,dma_q;
    logic msip,mtip,meip,rx_irq,spi_irq,i2c_irq,t0_irq,t1_irq,gpio_irq;
    logic [1:0] freeze_timer;
    logic [7:0] owned,ack,dma_irq,request;
    logic [3:0][31:0] rx;
    logic [31:0] tx;
    logic dma_ready,dma_take;
    logic halt_req,resume_req,resume_ack,reg_ready,reg_take,debug_mode;
    logic bus_idle,dma_idle,dbg_ready,dbg_take,ndmreset;
    logic [2:0] boot_mode;
    logic boot_mode_take;
    debug_req_t reg_req;
    rsp_t reg_rsp,dbg_rsp;
    data_req_t dbg;
    if(DEBUG_EN) begin : debug
        debug_module dm(.request(dmi_request),.valid(dmi_valid),.response(dmi_response),.done(dmi_done),.*);
    end else begin : no_debug
        assign halt_req=0; assign resume_req=0; assign reg_req='0; assign reg_take=0;
        assign dbg='0; assign dbg_take=0; assign debug_mode=0; assign ndmreset=0;
        assign dmi_response=0; assign dmi_done=0;
        assign boot_mode=0;
    end
    core32 #(.DEBUG_EN(DEBUG_EN),.M_EN(1),.C_EN(1),.SYS_EN(1)) core(.clk_i(clk),.rst_i(rst),.if_req_o(fetch),.if_req_ready_i(fetch_ready),
        .if_rsp_i(inst),.if_rsp_ready_o(inst_ready),.d_req_o(cpu),.d_req_ready_i(cpu_ready),
        .d_rsp_i(cpu_rsp),.d_rsp_ready_o(cpu_take),.msip_i(msip),.mtip_i(mtip),.meip_i(meip),
        .halt_req_i(halt_req),.resume_req_i(resume_req),.halted_o(halted),.resume_ack_o(resume_ack),
        .dbg_req_i(reg_req),.dbg_req_ready_o(reg_ready),.dbg_rsp_o(reg_rsp),.dbg_rsp_ready_i(reg_take),.trace_o(trace));
    fabric #(.EARLY_GRANT(1),.ROM_FILE(ROM_FILE),.RAM_FILE(RAM_FILE)) bus(
        .idle(bus_idle),.*);
    lite_pkg::apb_rsp_t flash_q;
    flash_reader flash(.q(flash_q),.*);
    sysctrl sys(.external_rst(external_rst || ndmreset),.q(sys_q),.*);
    gpio32 gpio(.irq(gpio_irq),.q(gpio_q),.*);
    pwm_timer timer0(.freeze(freeze_timer[0]),.irq(t0_irq),.q(t0_q),.pwm(pwm[1:0]),.*);
    pwm_timer #(.BASE(TIMER1_BASE)) timer1(.freeze(freeze_timer[1]),.irq(t1_irq),.q(t1_q),.pwm(pwm[3:2]),.*);
    mtimer #(.CLK_HZ(CLK_HZ)) timer(.freeze(halted),.q(timer_q),.*);
    wire [31:0] sources={18'b0,dma_irq,gpio_irq,t1_irq,t0_irq,i2c_irq,spi_irq,rx_irq};
    plic32 controller(.q(plic_q),.*);
    dma8 engine(.q(dma_q),.irq(dma_irq),.pause(halted),.idle(dma_idle),.*);
    assign request[7:6]=0;
    assign rx[3]=0;
    for(genvar i=0;i<3;i++) assign rx[i][31:8]=0;
    uart_rx #(.CLK_HZ(CLK_HZ)) receiver(.rx(uart_rx_i),.irq(rx_irq),.q(uart_q),
        .dma_owned(owned[0]),.dma_pop(ack[0]),.dma_valid(request[0]),.dma_data(rx[0][7:0]),.*);
    uart_tx #(.CLK_HZ(CLK_HZ)) serial(.tx(uart_tx_o),.q(tx_rsp),
        .dma_owned(owned[1]),.dma_push(ack[1]),.dma_ready(request[1]),.dma_data(tx[7:0]),.*);
    spi_host spi(.freeze(halted && dma_idle),.q(spi_q),.irq(spi_irq),
        .rx_owned(owned[2]),.rx_take(ack[2]),.rx_valid(request[2]),.rx_data(rx[1][7:0]),
        .tx_owned(owned[3]),.tx_valid(ack[3]),.tx_ready(request[3]),.tx_data(tx[7:0]),.*);
    i2c_host i2c(.q(i2c_q),.irq(i2c_irq),
        .rx_owned(owned[4]),.rx_take(ack[4]),.rx_valid(request[4]),.rx_data(rx[2][7:0]),
        .tx_owned(owned[5]),.tx_valid(ack[5]),.tx_ready(request[5]),.tx_data(tx[7:0]),.*);
    always_comb begin
        case(p.addr[31:12])
            UART0_BASE[31:12]: q=uart_q;
            QSPI_BASE[31:12]: q=flash_q;
            GPIO_BASE[31:12]: q=gpio_q;
            SPI0_BASE[31:12]: q=spi_q;
            I2C0_BASE[31:12]: q=i2c_q;
            TIMER0_BASE[31:12]: q=t0_q;
            TIMER1_BASE[31:12]: q=t1_q;
            SYSCTRL_BASE[31:12],WDT_BASE[31:12]: q=sys_q;
            DMA_BASE[31:12]: q=dma_q;
            default: q=p.addr[31:24]==PLIC_BASE[31:24] ? plic_q : timer_q;
        endcase
    end
endmodule
