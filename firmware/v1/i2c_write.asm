; I2C controller write: START, address byte, data bytes, STOP. Any number of bytes per transfer.
;
; Both lines are open drain: a device pulls a line low or lets go, and a pull-up resistor makes it 1.
; SDA may change only while SCL is low, except for the two markers: START (SDA falls while SCL is
; high) and STOP (SDA rises while SCL is high). The receiver acknowledges each byte by pulling SDA
; low on a 9th clock. A busy target may hold SCL low (clock stretching), so after letting go of SCL
; we wait until it really is high before timing the high half.
;
; Speed: SCL low 6 ticks + high 4 ticks = 10 ticks. All three standard speeds, same program:
;   .div 6  -> 0.1 us ticks, 1 MHz   (Fast-mode Plus: low >= 0.5 us, high >= 0.26 us)
;   .div 15 -> 0.25 us ticks, 400 kHz (Fast-mode:     low >= 1.3 us, high >= 0.6 us)
;   .div 60 -> 1 us ticks, 100 kHz    (Standard-mode: low >= 4.7 us, high >= 4.0 us)
; (minimums from NXP UM10204, the I2C-bus specification). The 4-tick high counts from when the
; engine sees SCL high, 2 ticks after it lets go, so a slow rise only stretches the clock.
;
; New in v1:
;   .side scl 0 od   every instruction also sets SCL: "side 0" pulls it low, "side 1" lets it go.
;   pull y           the host says how many bytes; the old program had the count written in.
;
; Host sends: the number of bytes (1-255, the address byte counts), then (address << 1) | 0,
; then the data bytes.
; Host gets back one status byte: the acknowledge bits, 0 = every byte acknowledged.
.div 6
.side scl 0 od
.pin sda 1

start:  pull y           side 1         ; bytes in this transfer (the address byte counts)
        jmp y--, go      side 1         ; one less, so the byte loop runs exactly that many times
go:     set sda, 0       side 1 [3]     ; START: SDA falls while SCL is high, held 4 ticks
byte:   pull             side 0         ; SCL low. The next byte -> OSR
        ld x, 7          side 0
bit:    out sda, msb, od side 0 [4]     ; SDA = next bit (0 pulls low, 1 lets go). SCL low 1 + 5 = 6 ticks
        wait 1, scl      side 1 [1]     ; let SCL go; wait until it is high (stretching); high for 4 ticks
        jmp x--, bit     side 0         ; SCL falls: next bit
        set sda, z       side 0 [4]     ; 9th clock: let go of SDA so the target can acknowledge
        wait 1, scl      side 1
        in sda, msb      side 1         ; 0 = acknowledged, 1 = not. Goes into ISR and b
        jmp b, stop      side 0         ; not acknowledged: give up on this transfer
        jmp y--, byte    side 0         ; more bytes?
stop:   set sda, 0       side 0 [4]     ; SDA low while SCL is low...
        wait 1, scl      side 1 [2]     ; ...SCL high for 5 ticks before the STOP...
        set sda, z       side 1 [5]     ; ...STOP: SDA rises while SCL is high. Bus free for 6+ ticks
        push             side 1         ; status -> host
        jmp start        side 1
