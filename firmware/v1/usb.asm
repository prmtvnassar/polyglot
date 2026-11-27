; USB low speed (1.5 Mbit/s), host side: sends packets and decodes the device's answers.
; The host computer only says what to send; everything on the wire is done here.
;
; USB uses two wires, D+ and D-, driven in opposite directions. On a low-speed bus the idle
; state "J" is D- high (the device's 1.5 kilohm pull-up holds it there), and "K" is the opposite.
; Both low ("SE0") for 2 bits, then J, ends a packet. Bits are sent as changes: a 0 flips the
; line, a 1 keeps it, and after six 1s in a row a 0 is inserted, so the line changes at least every
; 7 bits; a receiver uses those changes to keep in step with a clock that may be 1.5% off.
; A packet is SYNC (00000001), a PID byte (packet type and its complement), the fields, a CRC.
; With no traffic, the host must send an end-of-packet at least every 1 ms (keep-alive), or the
; device goes to sleep after 3 ms.
;
; Host sends, per packet: its kind, the PID byte, then the fields:
;   kind 0  handshake (ACK, NAK, STALL)       nothing more; no answer expected
;   kind 1  data packet (DATA0, DATA1)        number of bytes (0-8), the bytes; the answer is captured
;   kind 2  token, no answer (OUT, SETUP)     device address (0-127), endpoint (0-15)
;   kind 3  token, answer expected (IN)       device address, endpoint
; Host gets back, for each answer: the PID byte, the data bytes, the 2 CRC bytes (data packets
; only; already checked here), then a status byte:
;   1 = good (CRC correct, or a handshake), 0 = CRC wrong or no answer within about 19 bits.
;
; Speed: .div 2 -> 30 MHz ticks, one bit = 20 ticks = 1.5 Mbit/s exactly.
;
; New in v1 (all in docs/isa.md section 11):
;   code nrzi, 20     line coder: 0 flips the line, six 1s get a 0 inserted, one bit every 20 ticks.
;                     in and out wait for that bit clock, so loop overhead never changes the timing.
;   out ..., pair     drives D- with the line level and D+ (the next pin) with the opposite, together.
;   out ..., rep      sends the whole byte in OSR (or the bits "bits" says) with one instruction.
;   crc usb5/usb16, mov osr, crc, crcok   the CRC unit.
;   eop dm            end of packet: SE0, SE0, J, then let go (and a last inserted 0 if one is due).
;   code hunt, 20     receive: skip the SYNC, decode, drop inserted 0s, push each byte to the host,
;                     and re-centre the sampling on every edge.
;   pull y, nowait    look for a host byte without stopping, so the keep-alive timer keeps running.
.div 2
.pin dm 0                       ; D-   ("pair" drives D+ = pin 1 with the opposite level)
.pin dp 1                       ; D+

        code nrzi, 20           ; NRZI with bit stuffing, one bit every 20 ticks, line starts at J

; ---- idle: wait for the host, with a keep-alive every 3 x 256 x 34 ticks = 0.87 ms ----
idle:   mov y, 2
outer:  mov x, 255
inner:  pull y, nowait          ; a packet from the host? Its first byte (the kind) lands in y
        jmp b, go
        jmp x--, inner   [31]
        jmp y--, outer
        eop dm                  ; nothing for 0.87 ms: keep-alive (an end-of-packet)
        jmp idle

; ---- send: SYNC and PID, then the fields of this kind ----
go:     code nrzi, 20           ; line level back to J, no 1s counted (receiving changes both)
        mov osr, 0x80           ; SYNC: 00000001, lowest bit first
        out dm, lsb, pair, crc, rep
        pull                    ; PID byte
        out dm, lsb, pair, crc, rep
        jmp y--, notack         ; kind 0: a handshake has nothing more
        jmp end
notack: jmp y--, token          ; kind 1 falls through: a data packet
        crc usb16
        pull y                  ; number of data bytes
        jmp y--, dbyte          ; one less, so the loop runs exactly that many times (0 skips it)
        jmp dcrc
dbyte:  pull
        out dm, lsb, pair, crc, rep
        jmp y--, dbyte
dcrc:   mov osr, crc            ; CRC-16, low byte first (the unit inverts it)
        out dm, lsb, pair, rep  ; no crc flag: the high byte is still in the CRC unit
        mov osr, crc
        out dm, lsb, pair, rep
        ld y, 1                 ; a data packet is always answered (ACK, NAK or STALL)
        jmp end
token:  crc usb5                ; kinds 2 and 3; y is now 0 (no answer) or 1 (answer)
        pull                    ; device address: 7 bits
        bits 7
        out dm, lsb, pair, crc, rep
        pull                    ; endpoint: 4 bits
        bits 4
        out dm, lsb, pair, crc, rep
        mov osr, crc            ; CRC-5 (mov sets 5 bits to send)
        out dm, lsb, pair, rep
end:    eop dm                  ; end of packet, then the wires are let go
        jmp y--, listen
        jmp idle

; ---- receive the answer ----
listen: code hunt, 20           ; decode from the next start of packet, skipping its SYNC
        ld y, 11                ; give up after 12 x 32 ticks, about 19 bits (USB allows 16-18)
look:   wait change, dm, 32     ; start of packet: D- leaves J. The next sample is half a bit later
        jmp b, sop
        jmp y--, look
status: push b                  ; status -> host: 1 good, 0 bad (b is 0 after a timeout)
        jmp idle
sop:    in dm, lsb, rep         ; SYNC, then the PID byte, which goes to the host
        crc usb16               ; the CRC covers what follows the PID
data:   in dm, lsb, crc         ; one bit; every 8 data bits go to the host. b = 1: end of packet
        jmp b, check
        jmp data
check:  wait 1, dm      [31]    ; let the device finish its end of packet (D- back high)...
        crcok                   ; b = 1 if the CRC is right, or if no data came (a handshake)
        jmp status      [31]    ; ...and keep at least 2 bits of quiet before we send again
