`include "timescale.vh"
module acc_kernel(
    clk,
    rst,
    i_kernel,         // kernel weights
    i_neuron_state,
    i_valid,
    i_neuron_param,
    i_time,
    i_x_pos,
    i_y_pos,
    o_spike_data,     // packed {spike,i,j,time}
    o_neuron_state,
    o_valid,
    o_done
);
    `include "defines_param.vh"

    localparam integer CNT_I_WIDTH = $clog2(KX);
    localparam integer CNT_J_WIDTH = $clog2(KY);
    localparam integer RUN_TICKS = 11;
    localparam integer RUNCNT_W  = $clog2(RUN_TICKS);
    localparam integer LAT = 2;

    input                                       clk;
    input                                       rst;
    input   [STATE_WIDTH-1:0]                   i_neuron_state;
    input   [NEURON_PARAM-1:0]                  i_neuron_param;
    input   [TIME_WIDTH-1:0]                    i_time;
    input                                       i_valid;
    input   signed  [WEIGHT_WIDTH-1:0]          i_kernel [KX-1:0] [KY-1:0];
    input   [I_F_WIDTH-1:0]                     i_x_pos;
    input   [I_F_WIDTH-1:0]                     i_y_pos;

    output  [I_F_WIDTH+I_F_WIDTH+TIME_WIDTH:0]  o_spike_data;
    output  [STATE_WIDTH-1:0]                   o_neuron_state;
    output                                      o_done;
    output                                      o_valid;

    reg     [RUNCNT_W-1:0]                      r_run_cnt;
    reg                                         r_running;
    reg                                         r_done_pulse;
    reg     [CNT_I_WIDTH-1:0]                   r_cnt_i;
    reg     [CNT_J_WIDTH-1:0]                   r_cnt_j;
    reg                                         r_processing;

    wire    [I_F_WIDTH-1:0]                     w_x_pos;
    wire    [I_F_WIDTH-1:0]                     w_y_pos;
    wire    [TIME_WIDTH-1:0]                    w_time;
    wire                                        w_spike;
    wire                                        w_processing;
    wire                                        w_neuron_out_valid;
    wire    signed  [WEIGHT_WIDTH-1:0]          w_weight;
    wire    [CNT_I_WIDTH-1:0]                   w_cnt_i;
    wire    [CNT_J_WIDTH-1:0]                   w_cnt_j; 

    reg [I_F_WIDTH-1:0] x_d1, x_d2;
    reg [I_F_WIDTH-1:0] y_d1, y_d2;
    reg [TIME_WIDTH-1:0] t_d1, t_d2;
    wire starting  = (!r_processing) && i_valid;
    wire shift_en  = r_processing || w_neuron_out_valid || starting;
    // process done
    always @(posedge clk or negedge rst) begin
        if (!rst) begin
            r_run_cnt    <= '0;
            r_running    <= 1'b0;
            r_done_pulse <= 1'b0;
        end 
        else begin
            r_done_pulse <= 1'b0;  // 펄스 기본 0

            if (starting) begin
                r_run_cnt <= '0;
                r_running <= 1'b1;
            end else if (r_running) begin
                if (r_run_cnt == RUN_TICKS-1) begin
                    r_running    <= 1'b0;
                    r_done_pulse <= 1'b1;   // 12번째 사이클에 done
                end else begin
                    r_run_cnt <= r_run_cnt + 1'b1;
                end
            end
        end
    end
    // process cnt

    always @(posedge clk or negedge rst) begin
        if (!rst) begin
            r_processing <= 1'b0;
            r_cnt_i      <= 0;
            r_cnt_j      <= 0;
        end
        else if (i_valid) begin
            r_processing <= 1'b1;
            r_cnt_i      <= 0;
            r_cnt_j      <= 0;
        end
        else if (r_processing) begin
            if (r_cnt_j == KY-1) begin
                r_cnt_j <= 0;
            if (r_cnt_i == KX-1) begin
                r_processing <= 1'b0;
                r_cnt_i      <= 0;
            end
            else begin
                r_cnt_i <= r_cnt_i + 1;
            end
            end
            else begin
                r_cnt_j <= r_cnt_j + 1;
            end
        end
    end

    assign w_processing = r_processing;
    assign w_cnt_i      = r_cnt_i;
    assign w_cnt_j      = r_cnt_j;       
    assign w_weight = i_kernel[w_cnt_i][w_cnt_j];       
    assign w_x_pos  = i_x_pos + w_cnt_i - PAD_X;      
    assign w_y_pos  = i_y_pos + w_cnt_j - PAD_Y;
    assign w_time   = i_time;

    // neuron instance
    neuron u0_neuron(
        .clk            (clk                ),
        .rst            (rst                ),
        .i_weight       (w_weight           ),
        .i_neuron_state (i_neuron_state     ),
        .i_valid        (w_processing       ),
        .i_neuron_param (i_neuron_param     ),
        .i_time         (i_time             ),
        .o_spike        (w_spike            ),
        .o_valid        (w_neuron_out_valid ),
        .o_neuron_state (o_neuron_state     )
    );

    // i_time이 진행 중 변할 수 있으니 시작 시간은 캡처 권장
    reg [TIME_WIDTH-1:0] start_time;

    always @(posedge clk or negedge rst) begin
        if (!rst) begin
            x_d1 <= '0; x_d2 <= '0;
            y_d1 <= '0; y_d2 <= '0;
            t_d1 <= '0; t_d2 <= '0;
            start_time <= '0;
        end else begin
            if (!r_processing && i_valid) begin
                start_time <= i_time; // 시작 시각 캡처
            end

            if (shift_en) begin
                if (r_processing || starting) begin
                    // starting이면 (0,0) 즉시 로드, 아니면 w_* 사용
                    x_d1 <= starting ? (i_x_pos - PAD_X) : w_x_pos;
                    y_d1 <= starting ? (i_y_pos - PAD_Y) : w_y_pos;
                    t_d1 <= starting ?  i_time           : start_time;
                end
                // 공통 쉬프트 (드레인 포함)
                x_d2 <= x_d1;
                y_d2 <= y_d1;
                t_d2 <= t_d1;
            end
        end
    end
    //output wrap

    assign      o_valid         = w_neuron_out_valid ;
    assign      o_spike_data    = {w_spike, x_d2, y_d2, t_d2}; 
    assign      o_done          = r_done_pulse;

endmodule