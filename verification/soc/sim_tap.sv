// Simulation-only stand-in for the FPGA TAP. Only IDCODE, BYPASS and
// the two USER scan paths are modeled. No bitstream programming.
module sim_tap(input logic clk,external_rst,tck,tms,tdi,output logic tdo);
    typedef enum logic [3:0] {RESET,IDLE,SD,CD,SHD,E1D,PD,E2D,UD,SI,CI,SHI,E1I,PI,E2I,UI} tap_t;
    tap_t state=RESET;
    logic [5:0] ir=9,irshift;
    logic [31:0] dr;
    logic user_tdo;
    logic [40:0] dmi_request;
    logic [33:0] dmi_response;
    logic dmi_valid,dmi_done;
    scan_dtm dtm(.cap(state==CD),.shift(state==SHD),.upd(state==UD),
        .cs_sel(ir==3),.dmi_sel(ir==34),.trst(state==RESET),.tdo(user_tdo),
        .request(dmi_request),.valid(dmi_valid),.response(dmi_response),.done(dmi_done),.*);
    io_soc #(.DEBUG_EN(1),.ROM_FILE("loop.mem")) soc(.uart_rx_i(1'b1),.miso(1'b1),
        .scl_i(1'b1),.sda_i(1'b1),.pins('0),.flash_in('1),.flash_cs_n(),.flash_sck(),
        .flash_drive(),.flash_out(),.dout(),.oe(),.pwm(),.uart_tx_o(),.cs_n(),.sck(),
        .mosi(),.scl_low(),.sda_low(),.trace(),.*);
    always_ff @(negedge tck)
        tdo<=state==SHI ? irshift[0] : (ir==3 || ir==34) ? user_tdo : dr[0];
    always_ff @(posedge tck) begin
        case(state)
            RESET: begin state<=tms ? RESET : IDLE; ir<=9; end
            IDLE: state<=tms ? SD : IDLE;
            SD: state<=tms ? SI : CD;
            CD: begin state<=tms ? E1D : SHD; dr<=ir==9 ? 32'h0362d093 : 0; end
            SHD: begin state<=tms ? E1D : SHD; dr<=ir==9 ? {tdi,dr[31:1]} : {31'b0,tdi}; end
            E1D: state<=tms ? UD : PD;
            PD: state<=tms ? E2D : PD;
            E2D: state<=tms ? UD : SHD;
            UD: state<=tms ? SD : IDLE;
            SI: state<=tms ? RESET : CI;
            CI: begin state<=tms ? E1I : SHI; irshift<=1; end
            SHI: begin state<=tms ? E1I : SHI; irshift<={tdi,irshift[5:1]}; end
            E1I: state<=tms ? UI : PI;
            PI: state<=tms ? E2I : PI;
            E2I: state<=tms ? UI : SHI;
            UI: begin state<=tms ? SD : IDLE; ir<=irshift; end
        endcase
    end
endmodule
