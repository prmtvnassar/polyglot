; JTAG: read a chip's 32-bit IDCODE. TMS 1,1,1,1,1 resets the TAP, then 0,1,0,0 walks to Shift-DR
; (one `mov osr` + 8 `out`); 32 bits are clocked out lowest first, TMS 1 on the last, then
; Update-DR and back to Run-Test/Idle. TDO is read before each rising TCK. Four bytes per host byte.
; check: {"kind":"jtag","pins":{"tck":0,"tms":1,"tdi":2,"tdo":3}}
.div 6
.side tck 0
.pin tms 1
.pin tdi 2
.pin tdo 3
        set tdi, 0      side 0
next:   pull            side 0
        mov osr, 95     side 0          ; TMS 1 1 1 1 1 0 1 0, lowest first
        ld x, 7         side 0
nav:    out tms, lsb    side 0 [3]
        jmp x--, nav    side 1 [3]
        set tms, 0      side 0 [3]      ; Capture-DR -> Shift-DR
        jmp sh          side 1 [3]
sh:     ld y, 2         side 0 [1]      ; TDO shows bit 0 after this fall
byte:   ld x, 7         side 0
bit:    in tdo, lsb     side 0
        jmp x--, low    side 1 [3]      ; rising TCK: the TAP shifts
        push            side 0
        jmp y--, byte   side 0
        ld x, 6         side 0 [1]      ; last byte: 7 bits, then the last bit with TMS 1
lbit:   in tdo, lsb     side 0
        jmp x--, llow   side 1 [3]
        set tms, 1      side 0 [2]
        in tdo, lsb     side 0
        jmp up          side 1 [3]      ; Shift-DR -> Exit1-DR
up:     push            side 0 [3]
        jmp upd         side 1 [3]      ; -> Update-DR
upd:    set tms, 0      side 0 [3]
        jmp next        side 1 [3]      ; -> Run-Test/Idle
low:    jmp bit         side 0 [2]
llow:   jmp lbit        side 0 [2]
