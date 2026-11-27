; I2C controller read from a register: START, address+write, register, repeated START,
; address+read, N bytes, STOP. N comes from the host, so one program reads any length.
;
; The rules, the timing (SCL low 6 + high 4 ticks) and the speeds are the same as i2c_write.asm:
;   .div 6 -> 1 MHz,  .div 15 -> 400 kHz,  .div 60 -> 100 kHz.
; A controller reading acknowledges every byte it wants more after (pulls SDA low on the 9th
; clock) and leaves the last one unacknowledged, which tells the target to stop sending.
;
; Host sends four bytes: (address << 1), register, (address << 1) | 1, N (1-255).
; Host gets back: the N bytes, then one status byte (0 = every byte acknowledged).
; If the target refuses, the host gets only a status byte that is not 0, and must drop the bytes
; of that transfer the program did not take (the program cannot know how many the host sent).
.div 6
.side scl 0 od
.pin sda 1

start:  pull             side 1         ; address + write: wait for the host before touching the bus
        ld y, 3          side 1         ; three bytes to send; y is counted down twice per byte (see "next")
        set sda, 0       side 1 [3]     ; START: SDA falls while SCL is high, held 4 ticks
        jmp wbits        side 0         ; SCL falls; the first byte is already in OSR

; ---- send one byte, then read the acknowledge ----
wbyte:  pull             side 0         ; SCL low. Next byte to send -> OSR
wbits:  ld x, 7          side 0
wbit:   out sda, msb, od side 0 [4]     ; SDA = next bit, SCL low 6 ticks
        wait 1, scl      side 1 [1]     ; let SCL go, wait until it is high (stretching), high 4 ticks
        jmp x--, wbit    side 0
        set sda, z       side 0 [4]     ; 9th clock: let go of SDA for the target's answer
        wait 1, scl      side 1
        in sda, msb      side 1         ; 0 = acknowledged. Into ISR and b
        jmp b, stop      side 0         ; refused: stop
        jmp y--, next    side 0         ; bytes 1 and 2 go to "next"; after byte 3, y is 0: read

; ---- read N bytes ----
read:   pull y           side 0         ; host: N (SCL stays low until it arrives, which I2C allows)
        jmp y--, rbyte   side 0         ; one less, so exactly N bytes are read
rbyte:  set sda, z       side 0         ; let go of SDA: the target drives it now
        ld x, 7          side 0 [3]     ; SCL low 6 ticks before the first bit
rbit:   wait 1, scl      side 1         ; let SCL go, wait until it is high
        in sda, msb      side 1         ; sample SDA while SCL is high (high = 4 ticks)
        jmp x--, rbit    side 0 [5]     ; SCL low 6 ticks; the target puts its next bit on SDA
        push             side 0         ; byte -> host
        jmp y--, ack     side 0         ; more wanted: acknowledge
        wait 1, scl      side 1 [3]     ; last byte: 9th clock with SDA let go = "no more"
        ld x, 0          side 0         ; SCL falls (a do-nothing step, so SDA only moves once SCL is low)

stop:   set sda, 0       side 0 [4]     ; SDA low while SCL is low...
        wait 1, scl      side 1 [2]     ; ...SCL high for 5 ticks...
        set sda, z       side 1 [5]     ; ...STOP: SDA rises while SCL is high. Bus free 6+ ticks
        push             side 1         ; status -> host
        jmp start        side 1

ack:    set sda, 0       side 0 [3]     ; pull SDA low = "send me another"
        wait 1, scl      side 1 [1]
        jmp rbyte        side 0

; ---- after an acknowledged byte while sending ----
next:   jmp y--, wbyte   side 0         ; after the address: send the register byte
        set sda, z       side 0 [4]     ; after the register: repeated START. SDA high while SCL is low...
        wait 1, scl      side 1 [3]     ; ...SCL high for 6 ticks (setup >= 4.7 us at 100 kHz)...
        set sda, 0       side 1 [3]     ; ...SDA falls while SCL is high: START again, held 4 ticks
        jmp wbyte        side 0
