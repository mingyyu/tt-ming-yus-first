/*
 * Copyright (c) 2026 Ng Ming Yu
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

// Silicon Pocket Studio: 4-mode interactive Tiny Tapeout ASIC clocked at 1 MHz.
//   Mode 00: Chiptune synthesizer & 4-song jukebox with sub-octave bass
//   Mode 01: Silicon Reflex millisecond reaction-time game with Gold medal grading
//   Mode 10: Unbiased polyhedral dice, coin, 8-ball & hardware PRNG
//   Mode 11: Workbench PWM, 16-rate clock divider & 4/4 or 3/4 metronome
/* verilator lint_off DECLFILENAME */
module tt_um_mingyyu_pocket_studio (
    input  wire [7:0] ui_in,    // Dedicated inputs (DIP switches / external signals)
    output wire [7:0] uo_out,   // Dedicated outputs (7-segment display: {dp, g..a})
    input  wire [7:0] uio_in,   // IOs: Input path (unused)
    output reg  [7:0] uio_out,  // IOs: Output path (AUX[5:0] + audio[7:6])
    output wire [7:0] uio_oe,   // IOs: Enable path (1 = output)
    input  wire       ena,      // Design power/mux enable
    input  wire       clk,      // 1 MHz system clock
    input  wire       rst_n     // Active-low reset
);
/* verilator lint_on DECLFILENAME */

    assign uio_oe = 8'hFF;

    wire _unused = &{ena, uio_in, 1'b0};

    // -------------------------------------------------------------------------
    // 1. Compact Free-Running 1 MHz Timebase (20 DFFs)
    // -------------------------------------------------------------------------
    reg [9:0] ms_cnt;
    reg [9:0] sec_cnt;

    wire tick_1ms   = (ms_cnt == 10'd999);
    wire tick_15k   = (ms_cnt[5:0] == 6'd63);
    wire tick_2ms   = tick_1ms && sec_cnt[0];
    wire tick_16ms  = tick_1ms && (&sec_cnt[3:0]);
    wire tick_128ms = tick_1ms && (&sec_cnt[6:0]);

    wire ref_1khz = (ms_cnt < 10'd500);
    wire ref_1hz  = ~sec_cnt[9];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ms_cnt  <= 10'd0;
            sec_cnt <= 10'd0;
        end else if (tick_1ms) begin
            ms_cnt  <= 10'd0;
            sec_cnt <= sec_cnt + 10'd1;
        end else begin
            ms_cnt <= ms_cnt + 10'd1;
        end
    end

    // -------------------------------------------------------------------------
    // 2. Input Synchronizer & 2 ms Debouncer (24 DFFs; shared ui_deb bus)
    // -------------------------------------------------------------------------
    reg [7:0] ui_s1;
    reg [7:0] ui_deb;
    reg [7:0] ui_prev;

    wire [1:0] mode       = ui_deb[7:6];
    wire       mode_enter = (ui_deb[7:6] != ui_prev[7:6]);
    wire       ui_chg_05  = (ui_deb[5:0] != ui_prev[5:0]);
    wire       ui_rise_0  = ui_deb[0] & ~ui_prev[0];
    wire       ui_fall_0  = ~ui_deb[0] & ui_prev[0];
    wire       ui_rise_5  = ui_deb[5] & ~ui_prev[5];
    wire       ui_chg_3   = ui_deb[3] ^ ui_prev[3];
    wire       ui_chg_4   = ui_deb[4] ^ ui_prev[4];
    wire       ui_chg_5   = ui_deb[5] ^ ui_prev[5];
    wire       ui_chg_10  = (ui_deb[1:0] != ui_prev[1:0]);
    wire       ui_chg_20  = (ui_deb[2:0] != ui_prev[2:0]);
    wire       ui_chg_30  = (ui_deb[3:0] != ui_prev[3:0]);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ui_s1   <= 8'd0;
            ui_deb  <= 8'd0;
            ui_prev <= 8'd0;
        end else begin
            ui_s1   <= ui_in;
            ui_prev <= ui_deb;
            if (tick_2ms)
                ui_deb <= ui_s1;
        end
    end

    // -------------------------------------------------------------------------
    // 3. 12-bit Human-Jitter-Stirred Galois LFSR (12 DFFs)
    // -------------------------------------------------------------------------
    reg  [11:0] lfsr;
    wire        lfsr_fb   = lfsr[11] ^ lfsr[10] ^ lfsr[9] ^ lfsr[3] ^ ui_chg_05;
    wire [11:0] lfsr_next = {lfsr[10:0], lfsr_fb};
    wire        rng_bit   = lfsr[0] ^ lfsr[5] ^ lfsr[11];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            lfsr <= 12'hACE;
        else
            lfsr <= (lfsr_next == 12'd0) ? 12'hACE : lfsr_next;
    end

    // -------------------------------------------------------------------------
    // 4. Shared Working Registers & Compact BCD Incrementer (26 DFFs)
    // -------------------------------------------------------------------------
    reg [9:0]  work_cnt;
    reg [11:0] bcd_reg;
    reg [3:0]  aux_reg;

    wire       work_zero = (work_cnt == 10'd0);
    wire [9:0] work_dec  = work_cnt - 10'd1;

    function [11:0] bcd_inc;
        input [11:0] val;
        reg [3:0] d0, d1, d2;
        reg d0_9, d1_9, d2_9;
        begin
            d0   = val[3:0];
            d1   = val[7:4];
            d2   = val[11:8];
            d0_9 = (d0 == 4'd9);
            d1_9 = (d1 == 4'd9);
            d2_9 = (d2 == 4'd9);
            if (d0_9 && d1_9 && d2_9)
                bcd_inc = 12'h999;
            else if (d0_9)
                bcd_inc = d1_9 ? {d2 + 4'd1, 4'd0, 4'd0} : {d2, d1 + 4'd1, 4'd0};
            else
                bcd_inc = {d2, d1, d0 + 4'd1};
        end
    endfunction

    // -------------------------------------------------------------------------
    // 5. Mode 00: 16-Step Compressed Song ROM & Pentatonic Generator
    // -------------------------------------------------------------------------
    function [3:0] song_note;
        input [1:0] sel;
        input [3:0] step;
        begin
            case (sel)
                2'd0: begin // Ode to Joy (16 steps)
                    case (step)
                        4'd0, 4'd1, 4'd6, 4'd11, 4'd12: song_note = 4'd5;
                        4'd2, 4'd5:                     song_note = 4'd6;
                        4'd3, 4'd4:                     song_note = 4'd8;
                        4'd7, 4'd10, 4'd13:             song_note = 4'd3;
                        4'd8, 4'd9, 4'd14:              song_note = 4'd1;
                        default:                        song_note = 4'd0;
                    endcase
                end
                2'd1: begin // Never Gonna Give You Up (G major, 16 steps)
                    if (!step[2]) begin
                        case (step[1:0])
                            2'd1:    song_note = 4'd12; // B4
                            2'd2:    song_note = 4'd13; // C5
                            default: song_note = 4'd10; // A4
                        endcase
                    end else if (!step[3]) begin
                        case (step[1:0])
                            2'd2:    song_note = 4'd14; // D5
                            2'd3:    song_note = 4'd0;  // Rest
                            default: song_note = 4'd15; // E5
                        endcase
                    end else begin
                        case (step[1:0])
                            2'd2:    song_note = 4'd13; // C5
                            2'd3:    song_note = 4'd12; // B4
                            default: song_note = 4'd14; // D5
                        endcase
                    end
                end
                2'd2: begin // Music Box (Twinkle, 16 steps compressed)
                    if (step[2:0] == 3'b111) begin
                        song_note = 4'd0;
                    end else begin
                        case (step[3:1])
                            3'd0:       song_note = 4'd1;
                            3'd1, 3'd3: song_note = 4'd8;
                            3'd2:       song_note = 4'd10;
                            3'd4:       song_note = 4'd6;
                            3'd5:       song_note = 4'd5;
                            3'd6:       song_note = 4'd3;
                            default:    song_note = 4'd1;
                        endcase
                    end
                end
                default: song_note = 4'd1;
            endcase
        end
    endfunction

    function [3:0] pent_note;
        input [2:0] idx;
        begin
            case (idx)
                3'd0: pent_note = 4'd1;  // C4
                3'd1: pent_note = 4'd3;  // D4
                3'd2: pent_note = 4'd5;  // E4
                3'd3: pent_note = 4'd8;  // G4
                3'd4: pent_note = 4'd10; // A4
                3'd5: pent_note = 4'd13; // C5
                3'd6: pent_note = 4'd14; // D5
                3'd7: pent_note = 4'd15; // E5
            endcase
        end
    endfunction

    function [4:0] note_to_seg7;
        input [3:0] n;
        begin
            case (n)
                4'd0:         note_to_seg7 = 5'd23; // -
                4'd1, 4'd2,
                4'd13:        note_to_seg7 = 5'd12; // C
                4'd3, 4'd4,
                4'd14:        note_to_seg7 = 5'd13; // d
                4'd5, 4'd15:  note_to_seg7 = 5'd14; // E
                4'd6, 4'd7:   note_to_seg7 = 5'd15; // F
                4'd8, 4'd9:   note_to_seg7 = 5'd16; // G
                4'd10, 4'd11: note_to_seg7 = 5'd10; // A
                4'd12:        note_to_seg7 = 5'd11; // b
            endcase
        end
    endfunction

    // -------------------------------------------------------------------------
    // 6. Mode 10: Unbiased Rejection-Sampled Dice (Single Shared +1 Adder)
    // -------------------------------------------------------------------------
    reg       dice_cand_valid;
    reg [3:0] dice_raw;

    always @(*) begin
        case (ui_deb[2:0])
            3'd0: begin dice_cand_valid = 1'b1;               dice_raw = {3'b000, lfsr[0]};  end // Coin
            3'd1: begin dice_cand_valid = 1'b1;               dice_raw = {2'b00, lfsr[1:0]}; end // d4
            3'd2: begin dice_cand_valid = (lfsr[2:0] < 3'd6); dice_raw = {1'b0, lfsr[2:0]};  end // d6
            3'd3: begin dice_cand_valid = 1'b1;               dice_raw = {1'b0, lfsr[2:0]};  end // d8
            3'd4: begin dice_cand_valid = (lfsr[3:0] < 4'd10);dice_raw = lfsr[3:0];          end // d10
            3'd5: begin dice_cand_valid = (lfsr[3:0] < 4'd12);dice_raw = lfsr[3:0];          end // d12
            3'd6: begin dice_cand_valid = 1'b1;               dice_raw = lfsr[3:0];          end // d16
            3'd7: begin dice_cand_valid = (lfsr[2:0] < 3'd6); dice_raw = {1'b0, lfsr[2:0]};  end // 8-Ball
        endcase
    end

    wire       dice_plus1 = (ui_deb[2:0] == 3'd1) || (ui_deb[2:0] == 3'd2) ||
                            (ui_deb[2:0] == 3'd3) || (ui_deb[2:0] == 3'd5);
    wire [3:0] dice_cand  = dice_raw + {3'b000, dice_plus1};

    // -------------------------------------------------------------------------
    // 7. Mode 11: Compact Divider & 4-Base-BPM Double-Time Tables
    // -------------------------------------------------------------------------
    wire div_use_1ms = ~ui_deb[3];
    reg [8:0] div_reload;
    always @(*) begin
        case (ui_deb[2:0])
            3'd0: div_reload = 9'd499; // 1 Hz / 1 kHz
            3'd1: div_reload = 9'd249; // 2 Hz / 2 kHz
            3'd2: div_reload = 9'd99;  // 5 Hz / 5 kHz
            3'd3: div_reload = 9'd49;  // 10 Hz / 10 kHz
            3'd4: div_reload = 9'd19;  // 25 Hz / 25 kHz
            3'd5: div_reload = 9'd9;   // 50 Hz / 50 kHz
            3'd6: div_reload = 9'd4;   // 100 Hz / 100 kHz
            3'd7: div_reload = 9'd1;   // 250 Hz / 250 kHz
        endcase
    end

    reg [9:0] bpm_base;
    always @(*) begin
        case (ui_deb[1:0])
            2'd0: bpm_base = 10'd999; // 60 BPM  (x2 -> 499 = 120 BPM)
            2'd1: bpm_base = 10'd799; // 75 BPM  (x2 -> 399 = 150 BPM)
            2'd2: bpm_base = 10'd666; // 90 BPM  (x2 -> 333 = 180 BPM)
            2'd3: bpm_base = 10'd599; // 100 BPM (x2 -> 299 = 200 BPM)
        endcase
    end

    wire [9:0] bpm_reload = ui_deb[2] ? {1'b0, bpm_base[9:1]} : bpm_base;
    wire [9:0] m11_reload = ui_deb[5] ? bpm_reload : {1'b0, div_reload};

    // -------------------------------------------------------------------------
    // 8. Mode Signal Aliases & Audio Control Wiring
    // -------------------------------------------------------------------------
    wire [3:0] song_step    = bcd_reg[11:8];
    wire [3:0] gen_note     = bcd_reg[3:0];
    wire       m0_beat_fl   = aux_reg[0];
    wire [3:0] m0_juke_note = (ui_deb[1:0] == 2'd3) ? gen_note : song_note(ui_deb[1:0], song_step);
    wire [9:0] m0_beat_rel  = ui_deb[2] ? 10'd124 : 10'd249;

    wire [1:0] rfx_state     = aux_reg[1:0];
    wire [1:0] rfx_disp_idx  = aux_reg[3:2];
    wire [2:0] rfx_spin      = (work_cnt[7:5] >= 3'd6) ? {1'b0, work_cnt[6:5]} : work_cnt[7:5];
    wire       rfx_wait_tick = ui_deb[2] ? tick_1ms : tick_2ms;
    wire       rfx_gold      = (bcd_reg != 12'd0) && (bcd_reg[11:8] < 4'd2);
    wire       rfx_arm       = ui_rise_0 && ((rfx_state == 2'd0) || (rfx_state == 2'd3));
    wire [9:0] rfx_wait_load = ui_deb[2] ? {3'b001, lfsr[6:0]} : {1'b1, lfsr[8:0]};

    wire [3:0] dice_val     = bcd_reg[3:0];
    wire [3:0] dice_steps   = bcd_reg[7:4];
    wire       dice_pending = bcd_reg[8];
    wire       dice_settled = bcd_reg[9];

    wire [3:0] div_oct   = aux_reg[3:0];
    wire [1:0] met_beat  = aux_reg[1:0];
    wire       met_flash = aux_reg[2];
    wire [1:0] met_next  = (ui_deb[3] && (met_beat >= 2'd2)) ? 2'd0 : (met_beat + 2'd1);

    reg [3:0] synth_note1;
    reg       synth_oct_up;
    reg       synth_sub_en;
    reg [1:0] synth_wave;
    reg       env_trig;
    reg       env_hold;
    reg       env_fast;

    wire       audio_r;
    wire       audio_l;
    wire       raw_sq;
    wire [3:0] vu_level;

    audio_synth u_audio (
        .clk      (clk),
        .rst_n    (rst_n),
        .tick_15k (tick_15k),
        .tick_16ms(tick_16ms),
        .note1    (synth_note1),
        .oct_up   (synth_oct_up),
        .sub_en   (synth_sub_en),
        .wave_sel (synth_wave),
        .env_trig (env_trig),
        .env_hold (env_hold),
        .env_fast (env_fast),
        .audio_r  (audio_r),
        .audio_l  (audio_l),
        .raw_sq   (raw_sq),
        .vu_level (vu_level)
    );

    wire [3:0] m0_next_gen = (lfsr[5:3] == 3'd0) ? 4'd0 : pent_note(lfsr[2:0]);

    always @(*) begin
        synth_note1  = 4'd0;
        synth_oct_up = 1'b0;
        synth_sub_en = 1'b0;
        synth_wave   = 2'b11;
        env_trig     = 1'b0;
        env_hold     = 1'b0;
        env_fast     = 1'b0;

        case (mode)
            2'b00: begin
                if (ui_deb[5] == 1'b0) begin
                    synth_note1  = ui_deb[3:0];
                    synth_sub_en = 1'b1;
                    synth_wave   = ui_deb[4] ? 2'b01 : 2'b00;
                    env_hold     = (ui_deb[3:0] != 4'd0);
                    env_trig     = ui_chg_30 && (ui_deb[3:0] != 4'd0);
                end else begin
                    synth_note1  = m0_juke_note;
                    synth_oct_up = ui_deb[3] && work_cnt[5];
                    synth_sub_en = 1'b1;
                    synth_wave   = ui_deb[4] ? 2'b01 : 2'b00;
                    env_fast     = ui_deb[2];
                    if (mode_enter || ui_rise_5 || ui_chg_10 || (tick_1ms && work_zero))
                        env_trig = 1'b1;
                end
            end

            2'b01: begin
                if (!mode_enter) begin
                    case (rfx_state)
                        2'd0: begin // IDLE
                            synth_note1  = rfx_gold ? 4'd13 : 4'd8;
                            synth_oct_up = rfx_gold;
                            synth_sub_en = rfx_gold;
                            synth_wave   = 2'b00;
                            if (ui_rise_0) begin
                                synth_note1  = 4'd1;
                                synth_oct_up = 1'b0;
                                synth_sub_en = 1'b0;
                                env_fast     = 1'b1;
                                env_trig     = 1'b1;
                            end
                        end
                        2'd1: begin // WAIT
                            synth_note1 = 4'd1;
                            synth_wave  = 2'b10;
                            env_fast    = 1'b1;
                            if (ui_fall_0 || (rfx_wait_tick && work_zero))
                                env_trig = 1'b1;
                        end
                        2'd2: begin // GO
                            synth_note1  = 4'd10; // A5
                            synth_oct_up = 1'b1;
                            synth_wave   = 2'b10;
                            if (ui_fall_0 || (tick_1ms && (bcd_reg == 12'h999)))
                                env_trig = 1'b1;
                        end
                        2'd3: begin // FOUL
                            synth_note1  = 4'd1; // C4 + C3 sub-buzzer
                            synth_sub_en = 1'b1;
                            synth_wave   = 2'b10;
                            if (ui_rise_0) begin
                                env_fast = 1'b1;
                                env_trig = 1'b1;
                            end
                        end
                    endcase
                end
            end

            2'b10: begin
                synth_wave = 2'b00;
                if (dice_steps == 4'd0) begin
                    synth_note1  = 4'd13; // C5 landing + C4 sub chime
                    synth_sub_en = 1'b1;
                    env_fast     = 1'b0;
                end else begin
                    synth_note1  = 4'd8;  // G4 tumble click
                    synth_sub_en = 1'b0;
                    env_fast     = 1'b1;
                end

                if (!(mode_enter || ui_chg_3 || ui_chg_20)) begin
                    if (dice_pending && dice_cand_valid && (dice_steps == 4'd0))
                        env_trig = 1'b1;
                    else if ((dice_steps > 4'd0) && tick_1ms && work_zero) begin
                        env_fast = 1'b1;
                        env_trig = 1'b1;
                    end
                end
            end

            2'b11: begin
                if (ui_deb[5] == 1'b0) begin
                    if (ui_deb[4] == 1'b1) begin
                        synth_note1 = 4'd10;
                        synth_wave  = 2'b01;
                        env_fast    = 1'b1;
                        if (!(mode_enter || ui_chg_5 || ui_chg_4) && ui_chg_30)
                            env_trig = 1'b1;
                    end
                end else if (ui_deb[4] == 1'b1) begin
                    synth_note1  = (met_beat == 2'd0) ? 4'd13 : 4'd8;
                    synth_oct_up = 1'b1;
                    synth_wave   = 2'b10;
                    env_fast     = 1'b1;
                    if (mode_enter || ui_chg_5 || ui_chg_4 || (tick_1ms && work_zero))
                        env_trig = 1'b1;
                end
            end
        endcase
    end

    // -------------------------------------------------------------------------
    // 9. Main Sequential State Machine Across All 4 Modes
    // -------------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            work_cnt <= 10'd0;
            bcd_reg  <= 12'd0;
            aux_reg  <= 4'd0;
        end else begin
            case (mode)
                // -------------------------------------------------------------
                // Mode 00: Chiptune Synth & 4-Song Jukebox
                // -------------------------------------------------------------
                2'b00: begin
                    if (mode_enter) begin
                        work_cnt <= ui_deb[5] ? m0_beat_rel : 10'd0;
                        bcd_reg  <= {4'd0, 4'd0, 4'd1};
                        aux_reg  <= ui_deb[5] ? 4'h1 : 4'd0;
                    end else if (ui_deb[5] == 1'b1) begin
                        if (ui_rise_5 || ui_chg_10) begin
                            work_cnt   <= m0_beat_rel;
                            bcd_reg    <= {4'd0, 4'd0, 4'd1};
                            aux_reg[0] <= 1'b1;
                        end else if (tick_1ms) begin
                            if (work_zero) begin
                                work_cnt      <= m0_beat_rel;
                                bcd_reg[11:8] <= song_step + 4'd1;
                                bcd_reg[3:0]  <= m0_next_gen;
                                aux_reg[0]    <= 1'b1;
                            end else begin
                                work_cnt <= work_dec;
                                if (tick_128ms)
                                    aux_reg[0] <= 1'b0;
                            end
                        end
                    end else begin
                        work_cnt <= 10'd0;
                        aux_reg  <= 4'd0;
                    end
                end

                // -------------------------------------------------------------
                // Mode 01: Silicon Reflex Reaction-Time Game
                // -------------------------------------------------------------
                2'b01: begin
                    if (mode_enter) begin
                        aux_reg  <= 4'd0;
                        bcd_reg  <= 12'd0;
                        work_cnt <= 10'd499;
                    end else if (rfx_arm) begin
                        aux_reg[1:0] <= 2'd1; // -> WAIT
                        bcd_reg      <= 12'd0;
                        work_cnt     <= rfx_wait_load;
                    end else begin
                        case (rfx_state)
                            2'd0: begin // IDLE
                                if (tick_1ms && !ui_deb[1]) begin
                                    if (work_zero) begin
                                        work_cnt     <= 10'd499;
                                        aux_reg[3:2] <= rfx_disp_idx + 2'd1;
                                    end else begin
                                        work_cnt <= work_dec;
                                    end
                                end
                            end

                            2'd1: begin // WAIT
                                if (ui_fall_0) begin
                                    aux_reg[1:0] <= 2'd3; // -> FOUL
                                    work_cnt     <= 10'd999;
                                    bcd_reg      <= 12'd0;
                                end else if (rfx_wait_tick) begin
                                    if (work_zero) begin
                                        aux_reg[1:0] <= 2'd2;    // -> GO!
                                        bcd_reg      <= 12'h001; // minimum 1 ms score
                                    end else begin
                                        work_cnt <= work_dec;
                                    end
                                end
                            end

                            2'd2: begin // GO
                                if (ui_fall_0 || (tick_1ms && (bcd_reg == 12'h999))) begin
                                    aux_reg[1:0] <= 2'd0; // -> IDLE
                                    aux_reg[3:2] <= 2'd0;
                                    work_cnt     <= 10'd499;
                                end else if (tick_1ms) begin
                                    bcd_reg <= bcd_inc(bcd_reg);
                                end
                            end

                            2'd3: begin // FOUL
                                if (tick_1ms) begin
                                    if (work_zero) begin
                                        aux_reg[1:0] <= 2'd0; // -> IDLE
                                        work_cnt     <= 10'd499;
                                    end else begin
                                        work_cnt <= work_dec;
                                    end
                                end
                            end
                        endcase
                    end
                end

                // -------------------------------------------------------------
                // Mode 10: Unbiased Polyhedral Dice, Coin, 8-Ball & PRNG
                // -------------------------------------------------------------
                2'b10: begin
                    if (mode_enter || ui_chg_3 || ui_chg_20) begin
                        aux_reg        <= 4'd0;
                        bcd_reg[11:10] <= 2'b00;
                        bcd_reg[9]     <= 1'b0;              // settled = 0
                        bcd_reg[8]     <= 1'b1;              // pending = 1
                        bcd_reg[7:4]   <= ui_deb[4] ? 4'd0 : 4'd8;
                        work_cnt       <= ui_deb[4] ? 10'd0 : 10'd16;
                    end else begin
                        if (dice_pending && dice_cand_valid) begin
                            bcd_reg[3:0] <= dice_cand;
                            bcd_reg[8]   <= 1'b0;
                            if (dice_steps == 4'd0)
                                bcd_reg[9] <= 1'b1;          // settled = 1
                        end

                        if ((dice_steps > 4'd0) && tick_1ms) begin
                            if (work_zero) begin
                                bcd_reg[7:4] <= dice_steps - 4'd1;
                                bcd_reg[8]   <= 1'b1;
                                work_cnt     <= {3'd0, ~dice_steps[2:0], 4'b1111};
                            end else begin
                                work_cnt <= work_dec;
                            end
                        end
                    end
                end

                // -------------------------------------------------------------
                // Mode 11: Workbench PWM, Clock Divider & 4/4 or 3/4 Metronome
                // -------------------------------------------------------------
                2'b11: begin
                    if (mode_enter || ui_chg_5 || ui_chg_4) begin
                        work_cnt <= (ui_deb[5] || ui_deb[4]) ? m11_reload : 10'd0;
                        aux_reg  <= ui_deb[5] ? 4'b0100 : 4'd0;
                    end else if (ui_deb[5] == 1'b0) begin
                        if (ui_deb[4] == 1'b0) begin
                            work_cnt <= 10'd0;
                        end else if (ui_chg_30) begin
                            work_cnt <= m11_reload;
                        end else if (div_use_1ms ? tick_1ms : 1'b1) begin
                            if (work_zero) begin
                                work_cnt <= m11_reload;
                                aux_reg  <= div_oct + 4'd1;
                            end else begin
                                work_cnt <= work_dec;
                            end
                        end
                    end else begin
                        if (ui_chg_20) begin
                            work_cnt <= m11_reload;
                        end else if (tick_1ms) begin
                            if (work_zero) begin
                                work_cnt     <= m11_reload;
                                aux_reg[1:0] <= met_next;
                                aux_reg[2]   <= 1'b1;
                            end else begin
                                work_cnt <= work_dec;
                                if (tick_128ms)
                                    aux_reg[2] <= 1'b0;
                            end
                        end
                    end
                end
            endcase
        end
    end

    // -------------------------------------------------------------------------
    // 10. Output Multiplexing: 7-Segment Display & Bidirectional AUX Bus
    // -------------------------------------------------------------------------
    reg  [4:0] seg_code;
    reg        seg_dp;
    wire [6:0] seg_bits;

    seg7_decoder u_seg7 (
        .code(seg_code),
        .seg (seg_bits)
    );

    assign uo_out = {seg_dp, seg_bits};

    wire m0_live_sharp = (ui_deb[3:0] == 4'd2) || (ui_deb[3:0] == 4'd4) ||
                         (ui_deb[3:0] == 4'd7) || (ui_deb[3:0] == 4'd9) ||
                         (ui_deb[3:0] == 4'd11);

    wire [3:0] pwm_duty   = ui_deb[3:0];
    wire       pwm_main   = (pwm_duty == 4'd15) ? 1'b1 : (ms_cnt[7:4] < pwm_duty);
    wire       pwm_fast   = (pwm_duty == 4'd15) ? 1'b1 : (ms_cnt[3:0] < pwm_duty);
    wire [3:0] breath_lvl = sec_cnt[9] ? ~sec_cnt[8:5] : sec_cnt[8:5];
    wire       pwm_breath = (ms_cnt[7:4] < breath_lvl);

    always @(*) begin
        seg_code = 5'd24; // BLANK
        seg_dp   = 1'b0;
        uio_out  = {audio_r, audio_l, 6'b000000};

        case (mode)
            2'b00: begin
                if (ui_deb[5] == 1'b0) begin
                    seg_code = note_to_seg7(ui_deb[3:0]);
                    seg_dp   = m0_live_sharp;
                    uio_out  = {audio_r, audio_l, raw_sq, (ui_deb[3:0] != 4'd0), vu_level};
                end else begin
                    seg_code = note_to_seg7(m0_juke_note);
                    seg_dp   = m0_beat_fl && (m0_juke_note != 4'd0);
                    uio_out  = {audio_r, audio_l, raw_sq, seg_dp, vu_level};
                end
            end

            2'b01: begin
                case (rfx_state)
                    2'd0: begin // IDLE
                        if (bcd_reg == 12'd0) begin
                            seg_code = 5'd19; // 'r'
                            seg_dp   = ref_1hz;
                        end else begin
                            case (rfx_disp_idx)
                                2'd0: begin seg_code = {1'b0, bcd_reg[11:8]}; seg_dp = 1'b1; end
                                2'd1: begin seg_code = {1'b0, bcd_reg[7:4]};  seg_dp = 1'b0; end
                                2'd2: begin seg_code = {1'b0, bcd_reg[3:0]};  seg_dp = 1'b0; end
                                2'd3: begin seg_code = 5'd24;                 seg_dp = 1'b0; end
                            endcase
                        end
                    end
                    2'd1: begin // WAIT spinner
                        seg_code = 5'd25 + {2'b00, rfx_spin};
                        seg_dp   = 1'b0;
                    end
                    2'd2: begin // GO!
                        seg_code = 5'd8;
                        seg_dp   = 1'b1;
                    end
                    2'd3: begin // FOUL!
                        seg_code = 5'd15;
                        seg_dp   = 1'b1;
                    end
                endcase
                uio_out = {
                    audio_r,
                    audio_l,
                    raw_sq,
                    (rfx_state == 2'd0 && rfx_disp_idx == 2'd0),
                    (rfx_state == 2'd1),
                    (rfx_state == 2'd3),
                    rfx_gold,
                    (rfx_state == 2'd2)
                };
            end

            2'b10: begin
                if (ui_deb[2:0] == 3'd0) begin
                    seg_code = dice_val[0] ? 5'd18 : 5'd17; // 't' or 'H'
                end else if (ui_deb[2:0] == 3'd7) begin
                    case (dice_val[2:0])
                        3'd0:    seg_code = 5'd20; // Y
                        3'd1:    seg_code = 5'd21; // n
                        3'd2:    seg_code = 5'd10; // A
                        3'd3:    seg_code = 5'd12; // C
                        3'd4:    seg_code = 5'd13; // d
                        default: seg_code = 5'd22; // o
                    endcase
                end else begin
                    seg_code = {1'b0, dice_val};
                end
                seg_dp  = dice_settled;
                uio_out = {audio_r, audio_l, rng_bit, dice_settled, dice_val};
            end

            2'b11: begin
                if (ui_deb[5] == 1'b0) begin
                    if (ui_deb[4] == 1'b0) begin // PWM
                        seg_code = {1'b0, pwm_duty};
                        seg_dp   = ref_1hz;
                        uio_out  = {audio_r, audio_l, ref_1khz, ref_1hz, pwm_breath, pwm_fast, ~pwm_main, pwm_main};
                    end else begin // Clock Divider
                        seg_code = {1'b0, ui_deb[3:0]};
                        seg_dp   = div_oct[0];
                        uio_out  = {audio_r, audio_l, ref_1khz, ref_1hz, div_oct};
                    end
                end else begin // Metronome
                    seg_code = {3'b000, met_beat} + 5'd1;
                    seg_dp   = (met_beat == 2'd0) && met_flash;
                    uio_out  = {audio_r, audio_l, raw_sq, seg_dp, (4'b0001 << met_beat)};
                end
            end
        endcase
    end

endmodule
