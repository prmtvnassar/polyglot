### "Engine" = read instructions we decide and wiggle/read pins as needed
### .asm for the order and usage of the ISA to emulate a particular protocol
### .v for decides the underlying hardware itself
###  engine.js assembles .sdm and turns into assembly; it also simulates as a soft copy of the engine (runs each number tick by tick; mainly for understanding)
    - ref-only-learning/sim.html visualizes this 
    - programs.test.js runs programs on the simulator and diffs against expected
    - verilog.test.js runs the same program on the simulator and the Verilog and checks if they match
    