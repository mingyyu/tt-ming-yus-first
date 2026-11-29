/*
 * Copyright (c) 2026 Ng Ming Yu
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

// 7-segment display decoder for Tiny Tapeout common-cathode display (active-HIGH).
// Output bit order: seg[6:0] = {g, f, e, d, c, b, a}
module seg7_decoder (
    input  wire [4:0] code,
    output reg  [6:0] seg
);

    always @(*) begin
        case (code)
            5'd0:    seg = 7'b0111111; // 0
            5'd1:    seg = 7'b0000110; // 1
            5'd2:    seg = 7'b1011011; // 2
            5'd3:    seg = 7'b1001111; // 3
            5'd4:    seg = 7'b1100110; // 4
            5'd5:    seg = 7'b1101101; // 5
            5'd6:    seg = 7'b1111101; // 6
            5'd7:    seg = 7'b0000111; // 7
            5'd8:    seg = 7'b1111111; // 8
            5'd9:    seg = 7'b1101111; // 9
            5'd10:   seg = 7'b1110111; // A
            5'd11:   seg = 7'b1111100; // b
            5'd12:   seg = 7'b0111001; // C
            5'd13:   seg = 7'b1011110; // d
            5'd14:   seg = 7'b1111001; // E
            5'd15:   seg = 7'b1110001; // F
            5'd16:   seg = 7'b0111101; // G
            5'd17:   seg = 7'b1110110; // H
            5'd18:   seg = 7'b1111000; // t
            5'd19:   seg = 7'b1010000; // r
            5'd20:   seg = 7'b1101110; // Y
            5'd21:   seg = 7'b1010100; // n
            5'd22:   seg = 7'b1011100; // o
            5'd23:   seg = 7'b1000000; // -
            5'd24:   seg = 7'b0000000; // BLANK
            5'd25:   seg = 7'b0000001; // ring seg a
            5'd26:   seg = 7'b0000010; // ring seg b
            5'd27:   seg = 7'b0000100; // ring seg c
            5'd28:   seg = 7'b0001000; // ring seg d
            5'd29:   seg = 7'b0010000; // ring seg e
            5'd30:   seg = 7'b0100000; // ring seg f
            default: seg = 7'b0000000; // BLANK
        endcase
    end

endmodule
