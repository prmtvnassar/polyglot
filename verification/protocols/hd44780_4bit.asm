; HD44780 character LCD, 4-bit bus: each host byte is written as a character (RS = 1), high nibble
; then low nibble on D7-D4, each latched by a pulse on E. There is no parallel `out`, so the four
; data pins take four instructions. 1 us ticks; 40 us between characters.
; check: {"kind":"hd44780","pins":{"rs":0,"e":1,"d4":2,"d5":3,"d6":4,"d7":5}}
.div 60
.pin rs 0
.pin e 1
.pin d4 2
.pin d5 3
.pin d6 4
.pin d7 5
        set e, 0
        set rs, 1               ; data register: characters
next:   pull
        ld x, 1                 ; two nibbles
nib:    out d7, msb
        out d6, msb
        out d5, msb
        out d4, msb
        set e, 1        [1]     ; 2 us enable pulse
        set e, 0
        jmp x--, nib
        jmp wait1       [31]    ; the display needs 37 us per character
wait1:  jmp next        [3]
