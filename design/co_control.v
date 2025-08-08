`include "timescale.vh"
module co_control(
    clk,
    rst,
    i_kernel,
    i_neuron_param,
    i_neuron_state,
    i_valid,
    i_time,
    i_x_pos,
    i_y_pos,
    o_spike_data,
    o_neuron_state
);
    `include "defines_param.vh"
    localparam integer GROUPS       = (CO + NUM_UNITS - 1) / NUM_UNITS;
    localparam integer KERNEL_TICKS = KX * KY;   

    integer i, j, v;

    localparam S_IDLE  = 3'd0;
    localparam S_LOAD  = 3'd1;
    localparam S_START = 3'd2;
    localparam S_RUN   = 3'd3;
    localparam S_NEXT  = 3'd4;

    input                                       clk;
    input                                       rst;
    input signed    [WEIGHT_WIDTH-1:0]          i_kernel            [KX-1:0] [KY-1:0] [CO-1:0];
    input           [STATE_WIDTH-1:0]           i_neuron_state;
    input           [NEURON_PARAM-1:0]          i_neuron_param;
    input                                       i_valid;
    input           [TIME_WIDTH-1:0]            i_time;
    input           [I_F_WIDTH-1:0]             i_x_pos;
    input           [I_F_WIDTH-1:0]             i_y_pos;
    
    output  [I_F_WIDTH+I_F_WIDTH+TIME_WIDTH:0]  o_spike_data        [NUM_UNITS-1:0];
    output          [STATE_WIDTH-1:0]           o_neuron_state      [NUM_UNITS-1:0]; 

    reg             [2:0]                       r_curr_state;
    reg             [$clog2(GROUPS)-1:0]        r_group_idx; //batch idx
    reg signed      [WEIGHT_WIDTH-1:0]          r_kbuf              [0:NUM_UNITS-1][KX-1:0][KY-1:0];
    reg                                         r_start_pulse       [0:NUM_UNITS-1];

    wire            [15:0]                      w_ch_base = r_group_idx * NUM_UNITS;
    wire            [15:0]                      w_ch_id             [0:NUM_UNITS-1];
    wire                                        w_kernel_done       [0:NUM_UNITS-1];
    wire                                        w_kernel_valid      [0:NUM_UNITS-1];
    reg             [2:0]                       r_next_state;
    
    // next-state
    always @(*) begin
        case (r_curr_state)
            S_IDLE : r_next_state = (i_valid) ? S_LOAD : S_IDLE;
            S_LOAD : r_next_state = S_START;
            S_START: r_next_state = S_RUN;
            S_RUN  : r_next_state = (w_kernel_done[0] == 1) ? S_NEXT : S_RUN;
            S_NEXT : r_next_state = (r_group_idx == GROUPS-1) ? S_IDLE : S_LOAD;
            default: r_next_state = S_IDLE;
        endcase
    end
    // state update
    always @(posedge clk or negedge rst) begin
        if (!rst) begin
            r_curr_state <= S_IDLE;
        end
        else begin
            r_curr_state <= r_next_state;
        end
    end

    genvar u;
    generate
        for (u=0; u<NUM_UNITS; u=u+1) begin
            assign w_ch_id[u] = w_ch_base + u; // >=CO면 disable
        end 
    endgenerate

    //fsm

    always @(posedge clk or negedge rst) begin
        if (!rst)begin
            r_group_idx <= 0;

        end
        else begin
            case (r_curr_state)
                S_IDLE  : begin

                end
                S_LOAD  : begin
                    for (v=0; v<NUM_UNITS; v=v+1) begin
                        if (w_ch_id[v] < CO) begin
                            for (i=0; i<KX; i=i+1)
                                for (j=0; j<KY; j=j+1)
                                    r_kbuf[v][i][j] <= i_kernel[i][j][w_ch_id[v]];
                        end
                    end
                    for (v=0; v<NUM_UNITS; v=v+1) r_start_pulse[v] <= 1'b0;
                end
                S_START : begin
                    for (v=0; v<NUM_UNITS; v=v+1) begin
                        if (w_ch_id[v] < CO) begin
                            r_start_pulse[v] <= 1'b1;
                        end
                    end
                end
                S_RUN   : begin
                    for (v=0; v<NUM_UNITS; v=v+1) r_start_pulse[v] <= 1'b0;
                end
                S_NEXT  : begin
                    if (r_group_idx == GROUPS-1) begin
                        r_group_idx <= 0;
                    end 
                    else begin
                        r_group_idx <= r_group_idx + 1'b1;
                    end
                    for (v=0; v<NUM_UNITS; v=v+1) r_start_pulse[v] <= 1'b0;
                end
            endcase
        end
    end

    genvar g;
    generate
        for(g = 0; g<NUM_UNITS; g = g+1) begin : U_KER
            acc_kernel u_kernel(
                .clk(clk),
                .rst(rst),
                .i_kernel(r_kbuf[g]),         // kernel weights
                .i_neuron_state(i_neuron_state),
                .i_valid(r_start_pulse[g]),
                .i_neuron_param(i_neuron_param),
                .i_time(i_time),
                .i_x_pos(i_x_pos),
                .i_y_pos(i_y_pos),
                .o_spike_data(o_spike_data[g]),     // packed {spike,i,j,time}
                .o_neuron_state(o_neuron_state[g]),
                .o_valid(w_kernel_valid[g]),
                .o_done(w_kernel_done[g])
            );
        end
    endgenerate
endmodule