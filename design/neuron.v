
`include "timescale.vh"
module neuron(
    clk,
    rst,
    i_weight,
    i_neuron_state,
    i_valid,
    i_neuron_param,
    i_time,
    o_spike,
    o_valid,
    o_neuron_state
);
    `include "defines_param.vh"

    localparam LATENCY = 2;
    input                           clk;
    input                           rst;
    input   signed  [WEIGHT_WIDTH-1 : 0]  i_weight;
    input   [STATE_WIDTH-1 : 0]     i_neuron_state;
    input                           i_valid;
    input   [NEURON_PARAM-1 : 0]    i_neuron_param;
    input   [TIME_WIDTH-1 : 0]      i_time;
    output                          o_spike;
    output                          o_valid;
    output  [STATE_WIDTH-1 : 0]     o_neuron_state;

    wire    [TIME_WIDTH-1 : 0]      w_last_update;

    assign  w_last_update           = i_neuron_state[STATE_WIDTH-1 : VOLTAGE_WIDTH];


    wire    [7 : 0]                 w_threshold_voltage;
    wire    [7 : 0]                 w_leakage_voltage;

    reg     [7 : 0]                 r_threshold_voltage;
    reg     signed [WEIGHT_WIDTH-1 : 0]    r_weight;

    assign  w_threshold_voltage      = i_neuron_param[7:0];
    assign  w_leakage_voltage        = i_neuron_param[15:8];

    // pipline
    reg     [LATENCY-1 : 0] r_valid;

    always @(posedge clk or negedge rst) begin
        if (!rst) begin
            r_valid <= {LATENCY{1'b0}};
        end
        else begin
            r_valid[LATENCY-2] <= i_valid;
            r_valid[LATENCY-1] <= r_valid[LATENCY-2];
        end
    end

    // leaky
    reg         [TIME_WIDTH-1 : 0]  r_time;
    reg  signed [VOLTAGE_WIDTH-1:0] r_post_leak_voltage;
    wire        [TIME_WIDTH-1:0]    w_dt = i_time - w_last_update;
    wire signed [VOLTAGE_WIDTH-1:0] w_post_leak_voltage = $signed(i_neuron_state[VOLTAGE_WIDTH-1:0]) - $signed({{(VOLTAGE_WIDTH-8){1'b0}}, w_leakage_voltage}) * $signed(w_dt);


    always @(posedge clk or negedge rst) begin
        if (!rst) begin
            r_post_leak_voltage <= {VOLTAGE_WIDTH{1'b0}};
            r_weight            <= 0;
            r_threshold_voltage <= 0;
            r_time              <= 0;
        end
        else begin
            if (i_valid) begin
                r_post_leak_voltage <= w_post_leak_voltage;
                r_weight            <= i_weight;
                r_threshold_voltage <= w_threshold_voltage;
                r_time              <= i_time;
            end
        end
    end
    // update
    wire    signed [VOLTAGE_WIDTH-1 : 0]   w_voltage;
    reg                             r_spike;
    reg     [STATE_WIDTH-1 : 0]     r_neuron_state;


    assign w_voltage = r_post_leak_voltage + r_weight;

    wire signed [VOLTAGE_WIDTH-1:0] w_thr_ext = {{(VOLTAGE_WIDTH-8){1'b0}}, w_threshold_voltage};

    always @(posedge clk or negedge rst) begin
        if (!rst)begin
            r_spike <= 1'b0;
        end
        else begin
            r_spike <= 1'b0; 
            r_neuron_state <= 16'b0;
            if (r_valid[LATENCY-2]) begin
                if (w_thr_ext > w_voltage) begin
                    r_neuron_state <= {r_time, w_voltage};
                end
                else if (w_thr_ext <= w_voltage) begin
                    r_neuron_state <= {r_time, w_voltage-w_thr_ext};
                    r_spike <= 1'b1;
                end
            end
        end
    end
    assign  o_valid         = r_valid[LATENCY-1];
    assign  o_spike         = r_spike;
    assign  o_neuron_state  = r_neuron_state;
    
endmodule