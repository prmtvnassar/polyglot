; USB low speed (1.5 Mbit/s) host. Host sends, per packet: kind, PID, then the fields:
;   0 handshake          nothing more; no answer
;   1 data               byte count (0-8), the bytes; answered
;   2 token              address (0-127), endpoint (0-15); no answer
;   3 token (IN)         address, endpoint; answered
; Host gets, per answer: PID, data bytes and their 2 CRC bytes (checked here), then a status:
; 1 = good, 0 = CRC wrong or no answer within about 19 bits.
; .div 2: one bit = 20 ticks. While idle, an end of packet every 0.87 ms keeps the device awake.
.div 2
.pin dm 0                       ; D- ("pair" drives D+, pin 1, opposite)
.pin dp 1

idle:   code nrzi, 20           ; line at J, no 1s counted
        mov y, 2
outer:  mov x, 255
inner:  pull y, nowait          ; kind -> y
        jmp b, go
        jmp x--, inner   [31]
        jmp y--, outer
        eop dm                  ; keep-alive
        jmp idle

go:     mov osr, 0x80           ; SYNC
        out dm, lsb, pair, rep
        pull                    ; PID
        out dm, lsb, pair, rep
        jmp y--, notack
        jmp end                 ; kind 0
notack: jmp y--, token
        crc usb16               ; kind 1
        pull y                  ; byte count
dnext:  jmp y--, dbyte
        mov osr, crc            ; CRC-16 low byte
        out dm, lsb, pair, rep
        ld y, 1                 ; a data packet is answered
        jmp crc1
token:  crc usb5                ; kinds 2 and 3: y = 0 or 1
        pull                    ; address
        bits 7
        out dm, lsb, pair, crc, rep
        pull                    ; endpoint
        bits 4
        out dm, lsb, pair, crc, rep
crc1:   mov osr, crc            ; CRC-5, or CRC-16 high byte
        out dm, lsb, pair, rep
end:    eop dm
        jmp y--, listen
        jmp idle

dbyte:  pull
        out dm, lsb, pair, crc, rep
        jmp dnext

listen: code hunt, 20           ; skip the answer's SYNC
        ld y, 11                ; give up after 12 x 32 ticks
look:   wait change, dm, 32
        jmp b, sop
        jmp y--, look
status: push b
        jmp idle
sop:    in dm, lsb, rep         ; PID -> host
        crc usb16
data:   in dm, lsb, crc         ; every 8 bits -> host; b = 1 at end of packet
        jmp b, check
        jmp data
check:  wait 1, dm      [31]    ; the device's end of packet...
        crcok
        jmp status      [31]    ; ...and 2 bits of quiet before sending again
