// Verilog starts with end-point or "wire" and then
// assigns such wire to the logical operation that does its

module and_gate (
    input1,
    input2,
    and_result
);

  input input1;
  input input2;
  output and_result;


  wire and_result;
  assign and_result = input1 & input2;

endmodule
