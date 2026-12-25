// Rules the engine must keep, written from docs/isa.md. Checked three ways from this one file:
//   formal      (FORMAL defined)  SymbiYosys proves each rule for every program, every state, every input
//   simulation  Icarus and Verilator print "ASSERT FAIL <rule>" if a rule breaks during any test
// verification/verify.sh includes this file inside module polyglot_core in a scratch copy of the engine.
// The design file is never edited.
//
// The rules read only the ports, the registers and `tick`. They decode the instruction word themselves
// (names start with f_), so a wrong decode wire in the design cannot hide itself.
//
// Rule names:  t_ exact timing   s_ pin safety   c_ instruction correctness (against isa_spec.v)
//              m_ program memory   r_ reachable (formal cover: the proof tool must find a way to get there)

`ifdef FORMAL
  `define F_RULE(id, c)  id: assert(c)
  `define F_REACH(id, c) id: cover(c)
`else
  `define F_RULE(id, c)  begin if (!(c)) $display("ASSERT FAIL %s", `"id`"); end
  `define F_REACH(id, c)
`endif
  // Never write `else` after an F_RULE line: in simulation the rule is an `if`, and the `else` would join it.

  // ---- the word being tried, decoded here from docs/isa.md sections 3, 4 and 11 ----
  wire [15:0] f_w     = mem[pc];
  wire [2:0]  f_op    = f_w[15:13];
  wire [7:0]  f_a     = f_w[7:0];
  wire [2:0]  f_pin   = f_a[2:0];
  wire [4:0]  f_d     = sen ? {1'b0, f_w[11:8]} : f_w[12:8];   // with side-set on, delays are 0-15
  wire        f_try   = tick && dly == 5'd0;                   // an instruction is tried on this clock
  wire        f_timed = f_op == 3'd1 && f_a[4];                // wait with a time limit
  wire        f_stall = (f_op == 3'd1 && pin_in[f_pin] != f_a[3] && !(f_timed && wc == f_d))
                     || (f_op == 3'd6 && !f_a[0] && !tx_valid);
  wire [4:0]  f_post  = (f_op == 3'd7 || f_timed) ? 5'd0 : f_d;  // ctl and timed wait have no delay
  wire        f_setup = f_op == 3'd7 && f_w[11:8] == 4'd10;      // the side-set set-up word
  wire        f_obit  = f_a[3] ? osr[7] : osr[0];                // the bit `out` sends

  // every engine register except the divider and the program, as one value
  wire [51:0] f_core  = {rpc, x, y, osr, isr, ocnt, icnt, b, par, sen, sod, spin};   // what a stall must not touch
  wire [83:0] f_state = {pc, wc, f_core, pin_out, pin_oe, dly};

  // ---- the values one clock ago ----
  reg         f_pv = 1'b0;          // one clock has passed, so the values below mean something
  reg         f_rstd = 1'b0;        // a reset has been seen
  reg         f_p_rst, f_p_tick, f_p_try, f_p_stall, f_p_setup, f_p_obit;
  reg  [15:0] f_p_w;
  reg  [83:0] f_p_state;
  wire [5:0]  f_p_pc;    wire [4:0] f_p_wc, f_p_dly;   wire [51:0] f_p_core;   wire [7:0] f_p_out, f_p_oe;
  assign {f_p_pc, f_p_wc, f_p_core, f_p_out, f_p_oe, f_p_dly} = f_p_state;
  wire        f_p_sen  = f_p_core[4];
  wire        f_p_sod  = f_p_core[3];
  wire [2:0]  f_p_spin = f_p_core[2:0];
  wire [7:0]  f_p_isr  = f_p_core[21:14];
  wire [2:0]  f_p_op   = f_p_w[15:13];
  wire [7:0]  f_p_a    = f_p_w[7:0];
  wire [2:0]  f_p_pin  = f_p_a[2:0];
  wire [2:0]  f_p_pin1 = f_p_pin + 3'd1;

  // pins the last tried instruction was allowed to touch
  wire [7:0]  f_m_own  = (f_p_op == 3'd2 || f_p_op == 3'd3) ? (8'd1 << f_p_pin) : 8'd0;
  wire [7:0]  f_m_next = (f_p_op == 3'd2 || f_p_op == 3'd3) && f_p_a[5] ? (8'd1 << f_p_pin1) : 8'd0;
  wire [7:0]  f_m_side = f_p_sen ? ((8'd1 << f_p_spin) | (f_p_setup ? (8'd1 << f_p_pin) : 8'd0)) : 8'd0;
  wire [7:0]  f_m_all  = f_m_own | f_m_next | f_m_side;
  wire [7:0]  f_moved  = (pin_out ^ f_p_out) | (pin_oe ^ f_p_oe);

  // ---- shadow of the divider (section 2: every div clocks make one tick) ----
  reg         f_dok = 1'b0;         // the two values below are valid
  reg  [15:0] f_dref, f_dcnt;       // the divider value this count started with; clocks since then
  wire [15:0] f_dper = f_dref == 16'd0 ? 16'd1 : f_dref;   // a divider of 0 acts as 1

  // ---- shadow of the delay (section 2: every instruction takes 1 tick plus its delay) ----
  reg  [4:0]  f_hold;

  // ---- one program slot, any slot (the proof tool picks it) ----
`ifdef FORMAL
  (* anyconst *) reg [5:0] f_slot;
`else
  reg [5:0] f_slot = 6'd5;
`endif
  reg         f_mv = 1'b0;
  reg  [15:0] f_mword;

`ifdef F_SPEC
  // ---- what docs/isa.md says the next state is: isa_spec.v, written by the independent spec reader ----
  wire [5:0]  f_n_pc, f_n_rpc;   wire [4:0] f_n_dly, f_n_wc;
  wire [7:0]  f_n_x, f_n_y, f_n_osr, f_n_isr, f_n_out, f_n_oe, f_s_rxd;
  wire [3:0]  f_n_ocnt;          wire [2:0] f_n_icnt, f_n_spin;
  wire        f_n_b, f_n_par, f_n_sen, f_n_sod, f_s_pop, f_s_push, f_s_unspec;
  isa_spec f_spec (
      .tick(tick), .word(f_w), .pin_in(pin_in), .tx_valid(tx_valid), .tx_data(tx_data),
      .pc(pc), .rpc(rpc), .dly(dly), .wc(wc), .x(x), .y(y), .osr(osr), .isr(isr), .ocnt(ocnt), .icnt(icnt),
      .b(b), .par(par), .sen(sen), .sod(sod), .spin(spin), .pin_out(pin_out), .pin_oe(pin_oe),
      .n_pc(f_n_pc), .n_rpc(f_n_rpc), .n_dly(f_n_dly), .n_wc(f_n_wc), .n_x(f_n_x), .n_y(f_n_y),
      .n_osr(f_n_osr), .n_isr(f_n_isr), .n_ocnt(f_n_ocnt), .n_icnt(f_n_icnt), .n_b(f_n_b), .n_par(f_n_par),
      .n_sen(f_n_sen), .n_sod(f_n_sod), .n_spin(f_n_spin), .n_pin_out(f_n_out), .n_pin_oe(f_n_oe),
      .tx_pop(f_s_pop), .rx_push(f_s_push), .rx_data(f_s_rxd), .unspec(f_s_unspec));
  // the state isa_spec.v expects after this clock, and whether it says the document does not define this step
  reg  [5:0]  f_e_pc, f_e_rpc;   reg [4:0] f_e_dly, f_e_wc;
  reg  [7:0]  f_e_x, f_e_y, f_e_osr, f_e_isr, f_e_out, f_e_oe;
  reg  [3:0]  f_e_ocnt;          reg [2:0] f_e_icnt, f_e_spin;
  reg         f_e_b, f_e_par, f_e_sen, f_e_sod, f_e_skip;
`endif

  always @(posedge clk) begin
    f_pv      <= 1'b1;
    f_p_rst   <= !rst_n;   f_p_tick  <= tick;     f_p_try <= f_try;   f_p_stall <= f_stall;
    f_p_setup <= f_setup;  f_p_obit  <= f_obit;   f_p_w   <= f_w;     f_p_state <= f_state;
    if (!rst_n) f_rstd <= 1'b1;

    if (!run || tick) begin f_dok <= 1'b1; f_dref <= div; f_dcnt <= 16'd0; end
    else f_dcnt <= f_dcnt + 16'd1;

    if (!rst_n) f_hold <= 5'd0;
    else if (tick) begin
      if (f_hold != 5'd0) f_hold <= f_hold - 5'd1;
      else if (!f_stall)  f_hold <= f_post;
    end

    if (prog_we && prog_addr == f_slot) begin f_mv <= 1'b1; f_mword <= prog_data; end

    // ================= exact timing =================
    // A tick comes exactly every div clocks, counted from the last tick or from the start.
    if (f_dok) begin
      `F_RULE(t_divider, tick == (run && f_dcnt + 16'd1 == f_dper));
      `F_RULE(t_divider_count, divcnt == f_dref - f_dcnt && f_dcnt < f_dper);   // helps the proof by induction
    end
    // An instruction with delay n is followed by exactly n ticks on which no instruction is tried.
    if (f_rstd) `F_RULE(t_delay, dly == f_hold);
    if (f_pv && !f_p_rst) begin
      // Nothing changes between ticks.
      if (!f_p_tick) `F_RULE(t_quiet_between_ticks, f_state == f_p_state);
      // On a delay tick only the delay counter changes, by one.
      if (f_p_tick && f_p_dly != 5'd0)
        `F_RULE(t_quiet_in_delay, f_state[83:5] == f_p_state[83:5] && dly == f_p_dly - 5'd1);
      // A stalled instruction is tried again: same address, no delay, nothing moved but the wait count
      // and the side-set pin (section 2: nothing changes during a stall).
      if (f_p_try && f_p_stall) begin
        `F_RULE(t_stall_stays, pc == f_p_pc && dly == 5'd0);
        `F_RULE(t_stall_quiet, f_core == f_p_core);
      end
    end
    // The host sees a byte move only on a tick that tries an instruction.
    if (rst_n) `F_RULE(t_host_only_on_try, !(tx_pop || rx_push) || f_try);

    // ================= pin safety =================
    if (f_pv && f_p_rst) begin
      // Reset lets go of every pin and goes to slot 0 with side-set off.
      `F_RULE(s_reset_lets_go, pin_oe == 8'd0);
      `F_RULE(s_reset_state, {pc, rpc, wc, dly, x, y, osr, isr, ocnt, icnt, b, par, sen, pin_out} == 0);
    end
    if (f_pv && !f_p_rst && f_p_try) begin
      // An instruction moves only its own pin, the next pin (both, pair) and the side-set pin.
      `F_RULE(s_only_named_pins_move, (f_moved & ~f_m_all) == 8'd0);
      // Open-drain out never drives high: a 0 pulls low, a 1 lets go (unless side-set owns that pin).
      if (f_p_op == 3'd3 && f_p_a[4] && !(f_p_sen && f_p_spin == f_p_pin))
        `F_RULE(s_out_od_never_high, pin_oe[f_p_pin] == !f_p_obit && !pin_out[f_p_pin]);
      // The side-set set-up word. docs/isa.md does not give its bits (finding F-02), so isa_spec.v skips it;
      // these two rules use the layout the assembler emits: bit 4 on, bit 3 open drain, bits 2-0 pin.
      if (f_p_setup) `F_RULE(s_setup_loads, {sen, sod, spin} == f_p_a[4:0]);
      // With side-set already on, the new pin and mode apply on the set-up word's own tick.
      if (f_p_setup && f_p_sen)
        `F_RULE(s_setup_writes_new_pin, pin_oe[f_p_pin] == !(f_p_a[3] && f_p_w[12]) && pin_out[f_p_pin] == (f_p_w[12] && !f_p_a[3]));
      // Side-set wins on its pin, on every try, stalled or not. Open drain: side 1 lets go, never high.
      if (f_p_sen && !f_p_setup) begin
        if (f_p_sod)  `F_RULE(s_side_od_never_high, pin_oe[f_p_spin] == !f_p_w[12] && !pin_out[f_p_spin]);
        if (!f_p_sod) `F_RULE(s_side_wins, pin_oe[f_p_spin] && pin_out[f_p_spin] == f_p_w[12]);
      end
    end

    // ================= program memory =================
    // A slot holds the last word written to it, whatever the engine does.
    if (f_mv) `F_RULE(m_slot_keeps_word, mem[f_slot] == f_mword);

`ifdef F_SPEC
    // ================= instruction correctness =================
    // After every clock, every register equals what docs/isa.md (as read by isa_spec.v) says.
    f_e_pc <= f_n_pc;   f_e_rpc <= f_n_rpc;   f_e_dly <= f_n_dly;   f_e_wc <= f_n_wc;   f_e_x <= f_n_x;   f_e_y <= f_n_y;
    f_e_osr <= f_n_osr; f_e_isr <= f_n_isr;   f_e_out <= f_n_out;   f_e_oe <= f_n_oe;   f_e_ocnt <= f_n_ocnt;
    f_e_icnt <= f_n_icnt; f_e_spin <= f_n_spin; f_e_b <= f_n_b;     f_e_par <= f_n_par; f_e_sen <= f_n_sen;
    f_e_sod <= f_n_sod; f_e_skip <= f_s_unspec;
    if (f_pv && !f_p_rst && !f_e_skip) begin
      `F_RULE(c_pc,      pc      == f_e_pc);
      `F_RULE(c_rpc,     rpc     == f_e_rpc);
      `F_RULE(c_wc,      wc      == f_e_wc);
      `F_RULE(c_dly,     dly     == f_e_dly);
      `F_RULE(c_x,       x       == f_e_x);
      `F_RULE(c_y,       y       == f_e_y);
      `F_RULE(c_osr,     osr     == f_e_osr);
      `F_RULE(c_isr,     isr     == f_e_isr);
      `F_RULE(c_ocnt,    ocnt    == f_e_ocnt);
      `F_RULE(c_icnt,    icnt    == f_e_icnt);
      `F_RULE(c_b,       b       == f_e_b);
      `F_RULE(c_par,     par     == f_e_par);
      `F_RULE(c_sen,     sen     == f_e_sen);
      `F_RULE(c_sod,     sod     == f_e_sod);
      `F_RULE(c_spin,    spin    == f_e_spin);
      `F_RULE(c_pin_out, (pin_out & pin_oe) == (f_e_out & f_e_oe));   // the level of a let-go pin cannot reach the pin, so it is not compared
      `F_RULE(c_pin_oe,  pin_oe  == f_e_oe);
    end
`ifndef FORMAL
    // In simulation, say what differed: the word, then each register as engine/document.
    if (f_pv && !f_p_rst && !f_e_skip && {pc, rpc, wc, dly, x, y, osr, isr, ocnt, icnt, b, par, sen, sod, spin, pin_out & pin_oe, pin_oe}
        != {f_e_pc, f_e_rpc, f_e_wc, f_e_dly, f_e_x, f_e_y, f_e_osr, f_e_isr, f_e_ocnt, f_e_icnt, f_e_b, f_e_par, f_e_sen, f_e_sod, f_e_spin, f_e_out & f_e_oe, f_e_oe})
      $display("SPEC DIFF word=%04x try=%0d stall=%0d side=%0d%0d%0d before: oe=%02x out=%02x | engine/document pc %0d/%0d rpc %0d/%0d wc %0d/%0d dly %0d/%0d x %0d/%0d y %0d/%0d osr %02x/%02x isr %02x/%02x ocnt %0d/%0d icnt %0d/%0d b %0d/%0d par %0d/%0d out %02x/%02x oe %02x/%02x",
        f_p_w, f_p_try, f_p_stall, f_p_sen, f_p_sod, f_p_spin, f_p_oe, f_p_out, pc, f_e_pc, rpc, f_e_rpc, wc, f_e_wc, dly, f_e_dly, x, f_e_x, y, f_e_y, osr, f_e_osr, isr, f_e_isr,
        ocnt, f_e_ocnt, icnt, f_e_icnt, b, f_e_b, par, f_e_par, pin_out, f_e_out, pin_oe, f_e_oe);
`endif
    if (rst_n && !f_s_unspec) begin
      `F_RULE(c_tx_pop,  tx_pop  == f_s_pop);
      `F_RULE(c_rx_push, rx_push == f_s_push);
      if (rx_push) `F_RULE(c_rx_data, rx_data == f_s_rxd);
    end
`endif

    // ================= reachable =================
    // The proof tool must find a real run, from reset, that gets to each of these. A rule nobody can
    // reach proves nothing, so an unreachable one is a hole in the rules above.
    if (f_rstd && f_pv && !f_p_rst && f_p_try && !f_p_stall) begin
      `F_REACH(r_jmp_counts_down,  f_p_op == 3'd0 && f_p_a[7:6] == 2'd1 && x == 8'd3);
      `F_REACH(r_wait_gives_up,    f_p_op == 3'd1 && f_p_a[4] && f_p_wc == 5'd3 && !b);
      `F_REACH(r_set_both,         f_p_op == 3'd2 && f_p_a[5] && pin_oe == 8'h81);
      `F_REACH(r_out_rep_last_bit, f_p_op == 3'd3 && f_p_a[7] && ocnt == 4'd0 && pc != f_p_pc);
      `F_REACH(r_in_rep_byte,      f_p_op == 3'd4 && f_p_a[5] && icnt == 3'd0 && isr == 8'hA5);
      `F_REACH(r_ld_y,             f_p_op == 3'd5 && y == 8'd127);
      `F_REACH(r_pull_x,           f_p_op == 3'd6 && f_p_a[2:0] == 3'b010 && x == 8'hC3);
      `F_REACH(r_push,             f_p_op == 3'd6 && f_p_a[0] && isr == 8'd0 && f_p_isr == 8'h5A);
      `F_REACH(r_mov_osr_isr,      f_p_w == 16'hE330 && osr == 8'h96 && ocnt == 4'd8);
      `F_REACH(r_out_b,            f_p_op == 3'd7 && f_p_w[11:8] == 4'd4 && b && ocnt == 4'd6);
      `F_REACH(r_mov_b_par,        f_p_op == 3'd7 && f_p_w[11:8] == 4'd5 && b && !par);
      `F_REACH(r_call,             f_p_op == 3'd7 && f_p_w[11:8] == 4'd8 && pc == 6'd40 && rpc == 6'd3);
      `F_REACH(r_ret,              f_p_op == 3'd7 && f_p_w[11:8] == 4'd11 && pc == 6'd3 && f_p_pc == 6'd41);
      `F_REACH(r_cmp_equal,        f_p_op == 3'd7 && f_p_w[11:8] == 4'd12 && b && isr == 8'h3C);
      `F_REACH(r_side_od_lets_go,  f_p_sen && f_p_sod && f_p_w[12] && !pin_oe[f_p_spin] && f_p_oe[f_p_spin]);
      `F_REACH(r_pc_wraps,         f_p_pc == 6'd63 && pc == 6'd0 && f_p_op == 3'd2);
      `F_REACH(r_longest_delay,    f_p_op == 3'd2 && dly == 5'd31);
    end
  end
