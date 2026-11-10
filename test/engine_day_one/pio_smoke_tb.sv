`timescale 1ns/1ps

// Day-one black-box checks of the pinned Cramium PIO.  The optional hierarchy
// below is observation only: no assertion oracle depends on private state.
module pio_smoke_tb;
    localparam [11:0] CTRL = 12'h000, SYNC_BYPASS = 12'h038;
    localparam [11:0] PADOUT = 12'h03c, PADOE = 12'h040, CFGINFO = 12'h044;
    localparam [11:0] IMEM = 12'h048, CLKDIV = 12'h0c8, EXECCTRL = 12'h0cc;
    localparam [11:0] SM_ADDR = 12'h0d4, SM_INSTR = 12'h0d8, PINCTRL = 12'h0dc;
    localparam [31:0] SET_ONE_PIN_0 = 32'h0400_0000;
    localparam [31:0] SET_ONE_PIN_1 = 32'h0400_0020;
    localparam int APB_TIMEOUT = 20;

    logic clk = 0;
    always #10 clk = ~clk; // 50 MHz; pclk is this same wire.
`ifdef PIO_TOP_WRAPPER
    // Create a real external assertion edge in apply_reset; never assume the
    // wrapper's reset-release flip-flops have a useful pre-reset power-up value.
    logic resetn = 1;
`else
    logic resetn = 0;
`endif
    logic [11:0] PADDR = 0;
    logic PENABLE = 0, PWRITE = 0, PSEL = 0;
    logic [3:0] PSTRB = 0;
    logic [2:0] PPROT = 0;
    logic [31:0] PWDATA = 0;
    wire [31:0] PRDATA, gpio_out, gpio_dir;
    wire PREADY, PSLVERR, irq0, irq1;

    logic open_drain_mode = 0;
    logic peer_low = 0;
    // Independent ideal digital pull-up/low-only-peer model.  The engine's
    // output is NOT used as a replacement for the actual external input.
    wire engine_low = gpio_dir[0] && !gpio_out[0];
    wire scl_bus = !(engine_low || peer_low);
    wire [31:0] other_gpio = (gpio_out & gpio_dir) | ~gpio_dir;
    wire [31:0] gpio_in = open_drain_mode ?
        {other_gpio[31:1], scl_bus} : other_gpio;

`ifdef PIO_TOP_WRAPPER
    pio_day_one_top dut (
        .clk(clk), .resetn_ext(resetn),
        .gpio_in(gpio_in), .gpio_out(gpio_out), .gpio_dir(gpio_dir),
        .irq0(irq0), .irq1(irq1),
        .PADDR(PADDR), .PENABLE(PENABLE), .PWRITE(PWRITE), .PSTRB(PSTRB),
        .PWDATA(PWDATA), .PSEL(PSEL),
        .PRDATA(PRDATA), .PREADY(PREADY), .PSLVERR(PSLVERR)
    );
`else
    pio_ahb dut (
        .clk(clk), .pclk(clk), .resetn(resetn), .cmatpg(1'b0), .cmbist(1'b0),
        .gpio_in(gpio_in), .gpio_out(gpio_out), .gpio_dir(gpio_dir),
        .irq0(irq0), .irq1(irq1),
        .PADDR(PADDR), .PENABLE(PENABLE), .PWRITE(PWRITE), .PSTRB(PSTRB),
        .PPROT(PPROT), .PWDATA(PWDATA), .PSEL(PSEL), .APBACTIVE(1'b1),
        .PRDATA(PRDATA), .PREADY(PREADY), .PSLVERR(PSLVERR)
    );
`endif

    int clock_count = 0, checks = 0, transactions = 0;
    int max_apb_access_clocks = 0, last_apb_accept_cycle = 0;
    int trace_fd = 0, metrics_fd = 0, event_fd = 0;
    int phase = 0;
    string outdir = ".";
    bit inject_bad_readback, inject_apb_timeout, inject_apb_error;
    bit inject_bad_delay;
    int wait_release_clocks, forced_release_clocks, reset_release_clocks;
    logic [31:0] read_value;

    task automatic require(input bit condition, input string message);
        checks++;
        if (!condition) begin
            $display("FAIL cycle=%0d phase=%0d: %s", clock_count, phase, message);
            if (event_fd) $fwrite(event_fd, "FAIL cycle=%0d: %s\n", clock_count, message);
            $fatal(1, "%s", message);
        end
    endtask

    task automatic note(input string message);
        $display("PASS cycle=%0d: %s", clock_count, message);
        $fwrite(event_fd, "PASS cycle=%0d: %s\n", clock_count, message);
    endtask

    task automatic ticks(input int count);
        repeat (count) begin
            @(posedge clk);
            #2; // Observe after NBA and combinational settling.
        end
    endtask

    // APB controls change only on falling edges.  Ready/error/read data are
    // captured at the accepting rising edge, before NBA updates; then checked
    // after settling.  Bounded failure is deliberate, even on a stalled PIO.
    task automatic apb_transfer(
        input bit writing, input logic [11:0] address,
        input logic [31:0] data, output logic [31:0] result
    );
        bit completed;
        logic edge_ready, edge_error;
        logic [31:0] edge_read;
        int access_clocks;
        @(negedge clk);
        PADDR = address; PWDATA = data; PWRITE = writing;
        PSTRB = writing ? 4'hf : 4'h0;
        PSEL = 1; PENABLE = 0;
        @(negedge clk);
        PENABLE = 1;
        completed = 0;
        result = 0;
        access_clocks = 0;
        for (int n = 0; n < APB_TIMEOUT; n++) begin
            @(posedge clk);
            edge_ready = inject_apb_timeout ? 1'b0 : PREADY;
            edge_error = inject_apb_error ? 1'b1 : PSLVERR;
            edge_read = PRDATA;
            #2;
            access_clocks++;
            require(!$isunknown({edge_ready, edge_error}), "APB response has unknown bits");
            if (edge_ready) begin
                require(!edge_error, "APB_PSLVERR asserted");
                result = edge_read;
                last_apb_accept_cycle = clock_count;
                completed = 1;
                break;
            end
        end
        require(completed, "APB_TIMEOUT: no PREADY within 20 access clocks");
        transactions++;
        if (access_clocks > max_apb_access_clocks) max_apb_access_clocks = access_clocks;
        @(negedge clk);
        PSEL = 0; PENABLE = 0; PWRITE = 0; PSTRB = 0;
    endtask

    task automatic write_reg(input logic [11:0] address, input logic [31:0] value);
        logic [31:0] unused_read;
        apb_transfer(1, address, value, unused_read);
    endtask

    task automatic read_reg(input logic [11:0] address, output logic [31:0] value);
        apb_transfer(0, address, 0, value);
    endtask

    task automatic expect_reg(
        input logic [11:0] address, input logic [31:0] expected,
        input logic [31:0] mask, input string label
    );
        logic [31:0] actual;
        read_reg(address, actual);
        if (inject_bad_readback && address == IMEM) actual ^= 1;
        require((actual & mask) === (expected & mask),
            $sformatf("READBACK %s addr=%03x expected=%08x actual=%08x mask=%08x",
            label, address, expected, actual, mask));
    endtask

    // Control/forced-instruction CDC is not a one-cycle APB side effect.
    // Allow its documented pulse/ack pipeline to settle between commands.
    task automatic control(input logic [31:0] value);
        write_reg(CTRL, value);
        ticks(16);
    endtask

    task automatic force_instruction(input logic [15:0] instruction);
        write_reg(SM_INSTR, {16'b0, instruction});
        ticks(16);
    endtask

    task automatic apply_reset;
        @(negedge clk);
        PSEL = 0; PENABLE = 0; PWRITE = 0; PSTRB = 0;
        resetn = 0;
        ticks(1);
        require(gpio_dir === 32'b0, "reset must release all GPIO drivers on first clock");
        require(gpio_out === 32'b0, "reset must clear output latches on first clock");
        require(!$isunknown({gpio_out, gpio_dir, irq0, irq1}), "unknown external outputs after reset edge");
        reset_release_clocks = 1;
        ticks(7);
        @(negedge clk);
        resetn = 1;
        ticks(8);
        expect_reg(CTRL, 0, 32'hf, "all four machines disabled after reset");
        expect_reg(PADOE, 0, 32'hffff_ffff, "all drivers released after reset");
    endtask

    task automatic load_toggle(input int high_delay, input int low_delay);
        control(0);
        write_reg(SYNC_BYPASS, 0);
        write_reg(CLKDIV, 32'h0001_0000);
        write_reg(EXECCTRL, 32'h0000_1000); // wrap bottom=0, top=1.
        write_reg(PINCTRL, SET_ONE_PIN_0); // no side-set, SET pin 0/count 1.
        write_reg(IMEM, 32'('hE001 | (high_delay << 8)));
        write_reg(IMEM + 4, 32'('hE000 | (low_delay << 8)));
        expect_reg(IMEM, 32'('hE001 | (high_delay << 8)), 32'hffff, "toggle high instruction");
        expect_reg(IMEM + 4, 32'('hE000 | (low_delay << 8)), 32'hffff, "toggle low instruction");
        force_instruction(16'hE000); // SET PINS, 0.
        force_instruction(16'hE081); // SET PINDIRS, 1.
        force_instruction(16'h0000); // JMP 0, while disabled.
        expect_reg(SM_ADDR, 0, 32'h1f, "forced jump establishes PC 0");
        control(1);
        expect_reg(CTRL, 1, 32'hf, "only SM0 enabled");
    endtask

    task automatic check_toggle(
        input int high_ticks, input int low_ticks, input int periods,
        input string label
    );
        bit last_level, found_first;
        int previous_edge, intervals, expected_ticks;
        last_level = gpio_out[0];
        found_first = 0; previous_edge = 0; intervals = 0;
        for (int n = 0; n < ((high_ticks + low_ticks) * (periods + 3)); n++) begin
            ticks(1);
            require(gpio_dir[0] === 1'b1, "push-pull toggle output must stay enabled");
            if (gpio_out[0] != last_level) begin
                if (found_first) begin
                    expected_ticks = last_level ? high_ticks : low_ticks;
                    require(clock_count - previous_edge == expected_ticks,
                        $sformatf("TOGGLE_TIMING %s level=%0d expected=%0d actual=%0d",
                        label, last_level, expected_ticks, clock_count - previous_edge));
                    intervals++;
                end
                previous_edge = clock_count;
                last_level = gpio_out[0];
                found_first = 1;
                if (intervals == periods * 2) break;
            end
        end
        require(intervals == periods * 2, $sformatf("%s missing toggle edges", label));
        note($sformatf("%s: %0d full periods, high=%0d clocks low=%0d clocks",
            label, periods, high_ticks, low_ticks));
    endtask

    task automatic check_stopped;
        logic [31:0] pc_before, pc_after;
        bit held_level;
        control(0);
        read_reg(SM_ADDR, pc_before);
        held_level = gpio_out[0];
        repeat (20) begin
            ticks(1);
            require(gpio_out[0] == held_level, "disabled machine changed pin output");
            require(gpio_dir[0] == 1, "native disable unexpectedly released retained OE");
        end
        read_reg(SM_ADDR, pc_after);
        require(pc_after == pc_before, "disabled machine changed PC");
        expect_reg(CTRL, 0, 32'hf, "CTRL disabled");
        note("disable stops PC/pins but retains output-enable; it is not safe abort");
    endtask

    task automatic check_bus(input bit our_low, input bit peer_drives_low, input bit expected);
        peer_low = peer_drives_low;
        force_instruction(our_low ? 16'hE081 : 16'hE080);
        require(gpio_out[0] === 1'b0, "open-drain output latch must stay zero");
        require(gpio_dir[0] == our_low, "forced PINDIRS did not select low/release");
        require(gpio_in[0] == expected, "resolved bus disagrees with pull-up/independent peer");
        note($sformatf("open-drain engine_low=%0d peer_low=%0d resolved=%0d",
            our_low, peer_drives_low, gpio_in[0]));
    endtask

    task automatic setup_wait(input bit also_drive_low);
        control(0);
        write_reg(PINCTRL, SET_ONE_PIN_0);
        force_instruction(16'hE000); // Output value remains low.
        force_instruction(also_drive_low ? 16'hE081 : 16'hE080);
        write_reg(PINCTRL, SET_ONE_PIN_1);
        force_instruction(16'hE000); // Separate marker pin 1 initially low.
        force_instruction(16'hE081); // Marker is push-pull, outside OD wire.
        write_reg(CLKDIV, 32'h0001_0000);
        write_reg(EXECCTRL, 32'h0000_2000); // wrap top 2.
        write_reg(IMEM, 32'h0000_2080); // WAIT 1 GPIO 0 (synchronized SCL).
        write_reg(IMEM + 4, 32'h0000_E001); // SET marker high.
        write_reg(IMEM + 8, 32'h0000_0002); // JMP 2; retain marker.
        force_instruction(16'h0000);
        peer_low = 1;
        ticks(4); // Ensure SCL has propagated through both input stages.
        control(1);
    endtask

    task automatic check_wait_blocked(input int count);
        repeat (count) begin
            ticks(1);
            require(gpio_in[0] === 1'b0, "peer must really hold observed SCL low");
            require(gpio_out[1] === 1'b0, "WAIT completed while observed SCL low");
        end
        expect_reg(SM_ADDR, 0, 32'h1f, "WAIT remains at address 0");
    endtask

    always @(posedge clk) begin
        clock_count++;
        #1;
        if (resetn && phase > 0)
            require(!$isunknown({gpio_out, gpio_dir, irq0, irq1}), "unknown external outputs after reset settled");
        if (resetn && open_drain_mode)
            require(!(gpio_dir[0] && gpio_out[0]), "OPEN_DRAIN actively drove high");
        if (trace_fd) begin
`ifdef PIO_INTERNAL_TRACE
            $fwrite(trace_fd, "%0d,%0t,%0d,%b,%h,%h,%h,%b,%b,%b,%h,%h,%0d,%b,%b,%b,%0d,%h\n",
                clock_count, $time, phase, resetn, gpio_in, gpio_out, gpio_dir,
                peer_low, PSEL, PENABLE, PADDR, PRDATA,
                dut.rp_pio.pc[0], dut.rp_pio.en_sync[0],
                dut.rp_pio.mach[0].machine.penable, dut.rp_pio.mach[0].machine.enabled,
                dut.rp_pio.mach[0].machine.delay_cnt, dut.rp_pio.curr_instr[0]);
`else
            $fwrite(trace_fd, "%0d,%0t,%0d,%b,%h,%h,%h,%b,%b,%b,%h,%h\n",
                clock_count, $time, phase, resetn, gpio_in, gpio_out, gpio_dir,
                peer_low, PSEL, PENABLE, PADDR, PRDATA);
`endif
        end
    end

    initial begin : run
        int release_start, elapsed;
        bit marker_seen;
        if ($value$plusargs("OUTDIR=%s", outdir)) begin end
        inject_bad_readback = $test$plusargs("INJECT_BAD_READBACK");
        inject_apb_timeout = $test$plusargs("INJECT_APB_TIMEOUT");
        inject_apb_error = $test$plusargs("INJECT_APB_ERROR");
        inject_bad_delay = $test$plusargs("INJECT_BAD_DELAY");
        event_fd = $fopen({outdir, "/events.log"}, "w");
        trace_fd = $fopen({outdir, "/cycles.csv"}, "w");
        require(event_fd != 0 && trace_fd != 0, "cannot open evidence output files");
`ifdef PIO_INTERNAL_TRACE
        $fwrite(trace_fd, "cycle,time_ps,phase,resetn,gpio_in,gpio_out,gpio_oe,peer_low,psel,penable,paddr,prdata,sm0_pc,sm0_enable,sm0_tick,sm0_execution_enabled,sm0_delay,sm0_instr\n");
`else
        $fwrite(trace_fd, "cycle,time_ps,phase,resetn,gpio_in,gpio_out,gpio_oe,peer_low,psel,penable,paddr,prdata\n");
`endif
        $dumpfile({outdir, "/smoke.vcd"});
        $dumpvars(0, pio_smoke_tb);
        apply_reset();

        phase = 1;
        expect_reg(CFGINFO, 32'h0020_0404, 32'hffff_ffff, "32 words / four machines / FIFO depth four");
        write_reg(SYNC_BYPASS, 0);
        expect_reg(SYNC_BYPASS, 0, 32'hffff_ffff, "GPIO synchronizers retained");
        write_reg(CLKDIV, 32'h0012_3400);
        expect_reg(CLKDIV, 32'h0012_3400, 32'hffff_ffff, "ordinary configuration readback");
        write_reg(CLKDIV, 32'h0001_0000);
        // Address-decode coverage over every instruction slot, including 16-bit truncation.
        for (int n = 0; n < 32; n++)
            write_reg(IMEM + 12'(4*n), 32'hABCD_0000 | ((32'hA55A ^ (n * 32'h1021)) & 32'hffff));
        for (int n = 0; n < 32; n++)
            expect_reg(IMEM + 12'(4*n), (32'hA55A ^ (n * 32'h1021)) & 32'hffff,
                32'hffff_ffff, $sformatf("instruction slot %0d", n));
        note("APB identity/config and all 32 instruction words read back correctly");

        phase = 2;
        load_toggle(inject_bad_delay ? 4 : 3, 3);
        check_toggle(4, 4, 16, "SET [3] baseline");
        check_stopped();
        phase = 3;
        load_toggle(1, 5); // Same hardware, a different program: 2 high / 6 low.
        check_toggle(2, 6, 16, "reloaded asymmetric delay");
        check_stopped();

        phase = 4;
        write_reg(PINCTRL, SET_ONE_PIN_0);
        force_instruction(16'hE000);
        force_instruction(16'hE080);
        open_drain_mode = 1;
        check_bus(0, 0, 1);
        check_bus(1, 0, 0);
        check_bus(0, 1, 0);
        check_bus(1, 1, 0);
        check_bus(0, 0, 1);

        phase = 5;
        setup_wait(0);
        check_wait_blocked(20);
        expect_reg(CFGINFO, 32'h0020_0404, 32'hffff_ffff, "host read while WAIT blocked");
        @(negedge clk);
        peer_low = 0;
        release_start = clock_count;
        marker_seen = 0;
        for (int n = 1; n <= 16; n++) begin
            ticks(1);
            if (gpio_out[1]) begin
                wait_release_clocks = clock_count - release_start;
                marker_seen = 1;
                break;
            end
        end
        require(marker_seen, "WAIT did not complete within 16 clocks after peer released SCL");
        require(wait_release_clocks >= 3, "WAIT bypassed the two-stage input synchronization");
        note($sformatf("WAIT held at least 20 clocks; marker set %0d clocks after external release", wait_release_clocks));

        phase = 6;
        setup_wait(1); // Stall while our own SCL driver is also low.
        check_wait_blocked(20);
        expect_reg(PADOE, gpio_dir, 32'hffff_ffff, "OE status readable while stalled");
        control(0);
        expect_reg(CTRL, 0, 32'hf, "host disabled a stalled machine");
        ticks(20);
        require(gpio_dir[0] == 1 && gpio_out[0] == 0, "native disable should retain low drive for this imported core");
        require(gpio_out[1] == 0, "disabled WAIT program unexpectedly reached marker");
        write_reg(PINCTRL, SET_ONE_PIN_0);
        write_reg(SM_INSTR, 32'hE080);
        release_start = last_apb_accept_cycle;
        elapsed = 0;
        while (gpio_dir[0] && elapsed < 20) begin
            ticks(1);
            elapsed++;
        end
        require(gpio_dir[0] == 0, "forced SET PINDIRS 0 must release while execution disabled");
        forced_release_clocks = clock_count - release_start;
        ticks(16); // Finish the immediate CDC pulse/ack before any next action.
        require(gpio_in[0] == 0, "peer low must dominate even after our forced release");
        require(gpio_out[1] == 0, "forced instruction must not complete disabled WAIT program");
        note($sformatf("APB control works in WAIT; forced PINDIRS releases %0d clocks after accepted write; disable alone retains OE", forced_release_clocks));

        phase = 7;
        setup_wait(0);
        check_wait_blocked(20);
        apply_reset();
        require(gpio_out[1] == 0 && gpio_dir[1] == 0, "reset during WAIT must clear and release marker");
        require(gpio_in[0] == 0, "reset must not remove independent peer drive");
        note("reset during WAIT disables machines and releases every output at first clock");

        phase = 8;
        setup_wait(1);
        check_wait_blocked(20);
        require(gpio_dir[0] == 1 && gpio_out[0] == 0, "reset-low test precondition");
        apply_reset();
        require(gpio_dir == 0, "reset while driving low must release every output");
        @(negedge clk);
        peer_low = 0;
        ticks(3);
        require(gpio_in[0] == 1, "released bus must return high after peer releases");
        note("reset while driving low releases our driver; independent peer still controls wire");

        phase = 9;
        open_drain_mode = 0;
        load_toggle(3, 3);
        check_toggle(4, 4, 16, "repeatable restart after reset");
        check_stopped();
        force_instruction(16'hE080);
        require(gpio_dir[0] == 0, "leave test with output released");

        metrics_fd = $fopen({outdir, "/metrics.json"}, "w");
        require(metrics_fd != 0, "cannot open metrics");
        $fwrite(metrics_fd, "{\n  \"status\": \"PASS\",\n  \"clock_hz\": 50000000,\n  \"checks\": %0d,\n  \"apb_transactions\": %0d,\n  \"max_apb_access_clocks\": %0d,\n", checks, transactions, max_apb_access_clocks);
        $fwrite(metrics_fd, "  \"instruction_slots_checked\": 32,\n  \"baseline_periods\": 16,\n  \"baseline_high_clocks\": 4,\n  \"baseline_low_clocks\": 4,\n  \"reload_periods\": 16,\n  \"reload_high_clocks\": 2,\n  \"reload_low_clocks\": 6,\n  \"restart_periods\": 16,\n");
        $fwrite(metrics_fd, "  \"open_drain_cases\": 4,\n  \"wait_hold_clocks_min\": 20,\n  \"wait_release_to_marker_clocks\": %0d,\n  \"disable_releases_oe\": false,\n  \"forced_release_after_apb_accept_clocks\": %0d,\n  \"reset_release_clocks\": %0d,\n", wait_release_clocks, forced_release_clocks, reset_release_clocks);
`ifdef PIO_FOUR_STATE
`ifdef PIO_MAPPED_GOWIN
        $fwrite(metrics_fd, "  \"gpio_sync_bypass\": false,\n  \"native_watchdog_present\": false,\n  \"simulation\": \"Icarus four-state replay of mapped Gowin netlist with cells_sim.v; ideal digital pull-up\"\n}\n");
`else
        $fwrite(metrics_fd, "  \"gpio_sync_bypass\": false,\n  \"native_watchdog_present\": false,\n  \"simulation\": \"Icarus four-state replay of generic Slang/Yosys export; ideal digital pull-up\"\n}\n");
`endif
`else
        $fwrite(metrics_fd, "  \"gpio_sync_bypass\": false,\n  \"native_watchdog_present\": false,\n  \"simulation\": \"digital only; Verilator two-state, unknown checks are not four-state proof\"\n}\n");
`endif
        $fclose(metrics_fd);
        note($sformatf("ALL DAY-ONE FUNCTIONAL CHECKS PASSED: %0d assertions, %0d APB transfers", checks, transactions));
        $fclose(trace_fd);
        $fclose(event_fd);
        $finish;
    end

    initial begin
        #2_000_000;
        $fatal(1, "GLOBAL_TIMEOUT: smoke test exceeded 2 ms");
    end
endmodule
