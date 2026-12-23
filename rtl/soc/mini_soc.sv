module mini_soc #(parameter string ROM_FILE="", RAM_FILE="",
    parameter bit MACHINE=0, RX_EN=0, parameter int CLK_HZ=50000000)(
    input logic clk,rst,uart_rx_i,
    input logic [31:0] sources,
    output logic uart_tx_o,
    output core_types_pkg::trace_t trace
);
    import core_types_pkg::*;
    logic fetch_ready,inst_ready,cpu_ready,cpu_take;
    fetch_req_t fetch;
    data_req_t cpu;
    rsp_t inst,cpu_rsp;
    lite_pkg::apb_t p;
    lite_pkg::apb_rsp_t q;
    logic msip,mtip,meip;
    core32 #(.M_EN(MACHINE),.C_EN(MACHINE),.SYS_EN(MACHINE)) core(.clk_i(clk),.rst_i(rst),.if_req_o(fetch),.if_req_ready_i(fetch_ready),
        .if_rsp_i(inst),.if_rsp_ready_o(inst_ready),.d_req_o(cpu),.d_req_ready_i(cpu_ready),
        .d_rsp_i(cpu_rsp),.d_rsp_ready_o(cpu_take),.msip_i(msip),.mtip_i(mtip),.meip_i(meip),
        .halt_req_i('0),.resume_req_i('0),.halted_o(),.resume_ack_o(),
        .dbg_req_i('0),.dbg_req_ready_o(),.dbg_rsp_o(),.dbg_rsp_ready_i('0),.trace_o(trace));
    fabric #(.ROM_FILE(ROM_FILE),.RAM_FILE(RAM_FILE)) bus(
        .debug_mode(1'b0),.dma('0),.dbg('0),.dma_ready(),.dbg_ready(),
        .dma_rsp(),.dbg_rsp(),.dma_take(1'b0),.dbg_take(1'b0),.idle(),.*);
    lite_pkg::apb_rsp_t uart_q,tx_rsp;
    logic rx_irq;
    if(RX_EN) begin : receive
        uart_rx #(.CLK_HZ(CLK_HZ)) receiver(.rx(uart_rx_i),.irq(rx_irq),.q(uart_q),.dma_owned(1'b0),.dma_pop(1'b0),.dma_valid(),.dma_data(),.*);
    end else begin : tx_only
        assign uart_q=tx_rsp;
        assign rx_irq=0;
    end
    uart_tx #(.CLK_HZ(CLK_HZ)) serial(.q(tx_rsp),.tx(uart_tx_o),.dma_owned(1'b0),.dma_push(1'b0),.dma_ready(),.dma_data(8'b0),.*);
    if(MACHINE) begin : irqs
        import soc_map_pkg::*;
        lite_pkg::apb_rsp_t timer_q,plic_q;
        mtimer #(.CLK_HZ(CLK_HZ)) timer(.freeze(1'b0),.q(timer_q),.*);
        plic32 controller(.sources(sources | {31'b0,rx_irq}),.q(plic_q),.*);
        always_comb begin
            if(p.addr[31:24]==PLIC_BASE[31:24]) q=plic_q;
            else if(p.addr[31:12]==UART0_BASE[31:12]) q=uart_q;
            else q=timer_q;
        end
    end else begin : base
        assign q=uart_q;
        assign msip=0; assign mtip=0; assign meip=0;
    end
endmodule
