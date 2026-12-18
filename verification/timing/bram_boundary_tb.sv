// Timing experiment only. No CPU, RVC decoder or actual BRAM primitive.
// Two synchronous ports, one outstanding per port, no output pipeline register.
module bram_boundary_tb;
  logic clk=0;
  logic [31:0] mem[0:15];
  logic [31:0] instr, data;
  logic [3:0] ia=0, da=8;
  logic if_accept=0, d_accept=0;
  always_ff @(posedge clk) begin
    if (if_accept) instr <= mem[ia];
    if (d_accept) data <= mem[da];
  end
  task automatic edge_step;
    #5 clk=1; #5 clk=0;
  endtask
  initial begin
    mem[0]=32'h00042283; // lw t0,0(s0)
    mem[1]=32'h00528333; // add t1,t0,t0
    mem[2]=32'h00000013;
    mem[3]=32'h00100073;
    mem[8]=21;
    if_accept=1;
    edge_step(); // end IF1, now ID1
    assert(instr==32'h00042283);
    ia=1;
    edge_step(); // EX1, ID2
    assert(instr==32'h00528333);
    if_accept=0; ia=2;
    edge_step(); // MEM1, EX bubble, ID2 held
    assert(instr==32'h00528333);
    if_accept=1; d_accept=1;
    edge_step(); // WB1 and EX2: WB forwarding path is combinational
    assert(instr==32'h00000013 && data==21 && data+data==42);
    if_accept=0; d_accept=0; ia=3; da=9;
    repeat (3) begin
      edge_step();
      assert(instr==32'h00000013 && data==21);
    end
    // 32-bit instruction at byte offset 2 across two fetched words
    mem[4]=32'h02930001;
    mem[5]=32'h00010010;
    if_accept=1; ia=4;
    edge_step();
    begin
      logic [15:0] lo;
      lo=instr[31:16]; ia=5;
      edge_step();
      assert({instr[15:0],lo}==32'h00100293);
    end
    $display("PASS: consecutive fetch, hold, parallel read, WB data, split word");
    $finish;
  end
endmodule
