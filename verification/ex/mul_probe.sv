// Isolated resource probe. No CPU handshake or pipeline control.
module mul_probe(input logic clk, input logic [31:0] a,b,
                 input logic signed_a,signed_b, output logic [63:0] product);
  logic signed [32:0] x,y;
  (* use_dsp = "yes" *) logic signed [65:0] p;
  always_ff @(posedge clk) begin
    x <= {signed_a & a[31],a};
    y <= {signed_b & b[31],b};
    p <= x*y;
    product <= p[63:0];
  end
endmodule
