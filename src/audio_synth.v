/*
 * Copyright (c) 2026 Ng Ming Yu
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

// Ultra-compact 15 kHz concert-pitch NCO + 1-bit sub-octave bass + 1 MHz sigma-delta DAC.
module audio_synth (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       tick_15k,
    input  wire       tick_16ms,
    input  wire [3:0] note1,
    input  wire       oct_up,
    input  wire       sub_en,
    input  wire [1:0] wave_sel,
    input  wire       env_trig,
    input  wire       env_hold,
    input  wire       env_fast,
    output reg        audio_r,
    output wire       audio_l,
    output wire       raw_sq,
    output wire [3:0] vu_level
);

    // 15 kHz concert-pitch tuning table (C4..E5 + rest)
    function [7:0] note_word;
        input [3:0] n;
        begin
            case (n)
                4'd0:  note_word = 8'd0;   // Rest
                4'd1:  note_word = 8'd71;  // C4  (260.0 Hz)
                4'd2:  note_word = 8'd76;  // C#4 (278.3 Hz)
                4'd3:  note_word = 8'd80;  // D4  (293.0 Hz)
                4'd4:  note_word = 8'd85;  // D#4 (311.3 Hz)
                4'd5:  note_word = 8'd90;  // E4  (329.6 Hz)
                4'd6:  note_word = 8'd95;  // F4  (347.9 Hz)
                4'd7:  note_word = 8'd101; // F#4 (369.9 Hz)
                4'd8:  note_word = 8'd107; // G4  (391.8 Hz)
                4'd9:  note_word = 8'd113; // G#4 (413.8 Hz)
                4'd10: note_word = 8'd120; // A4  (439.5 Hz)
                4'd11: note_word = 8'd127; // A#4 (465.1 Hz)
                4'd12: note_word = 8'd135; // B4  (494.4 Hz)
                4'd13: note_word = 8'd143; // C5  (523.7 Hz)
                4'd14: note_word = 8'd160; // D5  (585.9 Hz)
                4'd15: note_word = 8'd180; // E5  (659.2 Hz)
            endcase
        end
    endfunction

    // Pure-shift envelope attenuation (zero adders)
    function [3:0] scale_env4;
        input [3:0] val;
        input [1:0] e_hi;
        begin
            case (e_hi)
                2'd0: scale_env4 = 4'd0;
                2'd1: scale_env4 = {2'b00, val[3:2]};
                2'd2: scale_env4 = {1'b0, val[3:1]};
                2'd3: scale_env4 = val;
            endcase
        end
    endfunction

    reg [11:0] phase1;
    reg        sub_oct;
    reg [2:0]  env;
    reg        env_half;
    reg [3:0]  sd_r;

    wire [7:0]  nw        = note_word(note1);
    wire [8:0]  w1        = oct_up ? {nw, 1'b0} : {1'b0, nw};
    wire [12:0] phase_sum = {1'b0, phase1} + {4'b0, w1};

    // Phase accumulator, sub-octave divider & AD envelope (async active-low reset)
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            phase1   <= 12'd0;
            sub_oct  <= 1'b0;
            env      <= 3'd0;
            env_half <= 1'b0;
        end else begin
            if (tick_15k) begin
                phase1 <= phase_sum[11:0];
                if (phase_sum[12])
                    sub_oct <= ~sub_oct;
            end

            if (env_trig) begin
                env      <= 3'd7;
                env_half <= 1'b0;
            end else if (env_hold) begin
                env      <= (note1 != 4'd0) ? 3'd7 : 3'd0;
                env_half <= 1'b0;
            end else if (tick_16ms && (env != 3'd0)) begin
                if (env_fast || env_half) begin
                    env      <= env - 3'd1;
                    env_half <= 1'b0;
                end else begin
                    env_half <= 1'b1;
                end
            end
        end
    end

    wire v1_active = (note1 != 4'd0) && (wave_sel != 2'b11);

    reg [2:0] v1_raw;
    always @(*) begin
        case (wave_sel)
            2'b00:   v1_raw = (phase1[11:10] == 2'b00) ? 3'd7 : 3'd0;            // 25% NES pulse
            2'b01:   v1_raw = phase1[11] ? ~phase1[10:8] : phase1[10:8];         // Warm triangle
            2'b10:   v1_raw = phase1[11] ? 3'd7 : 3'd0;                          // 50% square
            default: v1_raw = 3'd0;                                              // Mute
        endcase
    end

    wire [1:0] sub_raw   = (v1_active && sub_en && sub_oct) ? 2'd3 : 2'd0;
    wire [3:0] mix_r_raw = v1_active ? ({1'b0, v1_raw} + {2'b00, sub_raw}) : 4'd0;
    wire [3:0] mix_r     = scale_env4(mix_r_raw, env[2:1]);
    wire [4:0] sum_r     = {1'b0, sd_r} + {1'b0, mix_r};

    // 1 MHz 1st-order sigma-delta DAC (mix_r==0 => sum_r[4]==0 cleanly)
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sd_r    <= 4'd0;
            audio_r <= 1'b0;
        end else begin
            sd_r    <= sum_r[3:0];
            audio_r <= sum_r[4];
        end
    end

    assign audio_l  = (v1_active && (env != 3'd0)) ? (sub_en ? sub_oct : audio_r) : 1'b0;
    assign raw_sq   = (v1_active && (env != 3'd0)) ? phase1[11] : 1'b0;
    assign vu_level = {env[2] & env[1], env[2], env[2] | env[1], |env};

endmodule
