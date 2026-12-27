module basic_tb;
    import soc_map_pkg::*;
    bit clk,external_rst=1,halted;
    always #1 clk=!clk;
    lite_pkg::apb_t p;
    lite_pkg::apb_rsp_t g,t0,t1,s,q;
    logic [31:0] pins,dout,oe;
    logic rst,gi,i0,i1;
    logic [1:0] a,b,freeze_timer;
    gpio32 gpio(.q(g),.irq(gi),.*);
    pwm_timer timer0(.q(t0),.irq(i0),.pwm(a),.freeze(freeze_timer[0]),.*);
    pwm_timer #(.BASE(TIMER1_BASE)) timer1(.q(t1),.irq(i1),.pwm(b),.freeze(freeze_timer[1]),.*);
    sysctrl sys(.boot_mode(3'd0),.boot_mode_take(),.q(s),.*);
    always_comb case(p.addr[15:12])
        1:q=g;
        4:q=t0;
        5:q=t1;
        default:q=s;
    endcase
    task automatic access(input logic [31:0] addr,data,input bit write=1,err=0,input logic [3:0] be=15);
        p='{sel:1,enable:0,addr:addr,wdata:data,write:write,strb:be,prot:0};
        @(negedge clk); p.enable=1;
        @(posedge clk);
        assert(q.ready && q.err==err && (write || err || q.rdata==data))
            else $fatal(1,"addr=%h got=%h err=%b expected=%h",addr,q.rdata,q.err,data);
        @(negedge clk); p='0;
    endtask
    initial begin
        repeat(3) @(negedge clk); external_rst=0;
        access(SYSCTRL_CAUSE_ADDR,1,0);
        access(GPIO_OE_ADDR,15);
        access(GPIO_OUT_ADDR,5);
        access(GPIO_SET_ADDR,10);
        access(GPIO_CLR_ADDR,12);
        access(GPIO_OUT_ADDR,99,1,1,3);
        access(GPIO_IN_ADDR,1,1,1);
        access(GPIO_SET_ADDR,0,0,1);
        access(GPIO_BASE+32,0,0,1);
        assert(dout==3 && oe==15);
        access(GPIO_RISE_ADDR,1);
        access(GPIO_FALL_ADDR,2);
        pins=3; repeat(3) @(negedge clk); assert(gi);
        access(GPIO_PENDING_ADDR,1,0);
        pins=0; @(negedge clk);
        access(GPIO_PENDING_ADDR,3);
        access(GPIO_PENDING_ADDR,2,0);
        access(GPIO_PENDING_ADDR,2); assert(!gi);
        access(TIMER0_PSC_ADDR,1);
        access(TIMER0_TOP_ADDR,3);
        access(TIMER0_CMPA_ADDR,1);
        access(TIMER0_CMPB_ADDR,3);
        access(TIMER0_CTRL_ADDR,15);
        for(int k=0;k<8;k++) begin
            assert(a=={k<6,k<2} && !i0 && !i1);
            @(negedge clk);
        end
        assert(i0 && a==3);
        halted=1;
        access(TIMER0_FLAG_ADDR,1);
        access(TIMER0_COUNT_ADDR,0,0);
        access(TIMER1_TOP_ADDR,2);
        access(TIMER1_CMPA_ADDR,2);
        access(TIMER1_CMPB_ADDR,1);
        access(TIMER1_CTRL_ADDR,31);
        repeat(10) @(negedge clk); assert(!i0 && !i1 && b==3);
        halted=0;
        @(negedge clk); assert(b==1);
        @(negedge clk); assert(b==0);
        @(negedge clk); assert(i1 && !i0);
        access(TIMER1_CTRL_ADDR,30,0);
        access(TIMER1_FLAG_ADDR,1);
        repeat(8) @(negedge clk); assert(!i1 && i0);
        access(SYSCTRL_RESET_ADDR,0,1,1);
        access(SYSCTRL_RESET_ADDR,32'h52535421); assert(rst);
        @(negedge clk); assert(!rst && !i0 && oe==0);
        access(SYSCTRL_CAUSE_ADDR,2,0);
        access(WDT_KEY_ADDR,'ha55a,1,1);
        access(WDT_LOAD_ADDR,8);
        access(WDT_KEY_ADDR,'ha55a);
        halted=1;
        access(WDT_LOAD_ADDR,5,1,1);
        access(WDT_KEY_ADDR,0,1,1);
        repeat(10) @(negedge clk);
        access(WDT_COUNT_ADDR,8,0);
        halted=0; repeat(6) @(negedge clk);
        access(WDT_KEY_ADDR,'ha55a); assert(!rst);
        repeat(7) @(negedge clk); assert(!rst);
        @(negedge clk); assert(rst);
        @(negedge clk); assert(!rst);
        access(SYSCTRL_CAUSE_ADDR,4,0);
        access(WDT_COUNT_ADDR,0,0);
        $display("PASS GPIO edges + W1C race, dual timer 4 PWM, freeze, software reset, WDT reload and cause");
        $finish;
    end
endmodule
