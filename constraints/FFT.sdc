# ============================================================================
# FFT.sdc -- timing constraints for the 32-point radix-2 SDF FFT
#
#   Top module : FFT
#   Technology : ASAP7 7nm predictive PDK, asap7sc7p5t (7.5-track)
#   VT flavour : RVT + SLVT (driving cell below is RVT)
#   Clocks     : 1  (clk)
#   Reset      : reset, asynchronous, ACTIVE HIGH in the RTL
#
#   >>> ALL TIMES IN THIS FILE ARE PICOSECONDS <<<
#   The ASAP7 NLDM libraries use time_unit "1ps", and the PDK's own
#   example_innovus.tcl sets `setLibraryUnit -time 1ps`. This is the single
#   biggest difference from a 45nm SDC: a 45nm "10.0" meant 10 ns, here
#   "1000.0" means 1000 ps = 1 ns.
#
#   Genus :  read_sdc  pathname/FFT.sdc      (or via mmmc.tcl)
#   Innovus: read_sdc  pathname/FFT.sdc
# ============================================================================

# ----------------------------------------------------------------------------
# 0. Library-dependent values
#
#    All times are in ps, matching the ASAP7 Liberty time_unit.
#    Both I/O boundaries of this design are register-bounded (din_* feeds an
#    input flop, dout_* comes straight out of a flop), so OUT_LOAD and the
#    driving cell have very little effect on closure. MAX_TRAN and the clock
#    period are the two values that actually matter.
# ----------------------------------------------------------------------------
set CLK_PORT    clk
set CLK_NAME    clk
set RST_PORT    reset

# 1000 ps = 1 GHz.
#
# MEASURED, three synthesis runs:
#     RVT, no pipeline      data path 2528 ps -> min period 2582 ps ->  387 MHz
#     SLVT + 1 pipeline     data path 1404 ps -> min period 1444 ps ->  693 MHz
#     SLVT + 3 pipelines    data path  877 ps -> min period  915 ps -> 1093 MHz
#
# The floor is 915 ps. 1000 ps is chosen deliberately over 950:
#
#   Synthesis estimates wire delay (interconnect_mode ple). Placement and
#   routing replace those estimates with real geometry, and real is almost
#   always worse. Closing synthesis at +85 ps leaves room for that; closing
#   at +0 ps means failing after route and having to come back.
#
# To chase the last 9%, set 920 and re-run -- but do it AFTER physical design
# closes, not before.
set CLK_PERIOD  1000.0

# Verified present in asap7sc7p5t_INVBUF_RVT_*: output pin is Y, input pin A.
set DRIVING_CELL BUFx2_ASAP7_75t_R
set DRIVING_PIN  Y

# Roughly 4 x INVx1 input capacitance, in the library's capacitive_load_unit.
set OUT_LOAD     0.6

# Library default_max_transition is likely larger than this; a moderate value
# is safe because the tool always takes the tighter of the two. The PDK's own
# CTS example targets 30 ps on the clock, so 80 ps on data is consistent.
set MAX_TRAN     80.0

# ----------------------------------------------------------------------------
# 1. Clock
# ----------------------------------------------------------------------------
create_clock -name $CLK_NAME -period $CLK_PERIOD [get_ports $CLK_PORT]

# No clock tree exists yet at synthesis, so model one. These scale with 7nm:
# an insertion delay of 100 ps and 20 ps of setup uncertainty are reasonable
# pre-CTS numbers for a block this size.
set_clock_latency -source       50.0 [get_clocks $CLK_NAME]
set_clock_latency              100.0 [get_clocks $CLK_NAME]
set_clock_uncertainty -setup    20.0 [get_clocks $CLK_NAME]
set_clock_uncertainty -hold     10.0 [get_clocks $CLK_NAME]
set_clock_transition            15.0 [get_clocks $CLK_NAME]

# Leave the clock net alone -- CTS owns it.
set_ideal_network      [get_ports $CLK_PORT]
set_dont_touch_network [get_ports $CLK_PORT]

# ----------------------------------------------------------------------------
# 2. Reset
# ----------------------------------------------------------------------------
# NOTE ON POLARITY: the RTL resets on `posedge reset` (active HIGH). Every
# asynchronous flop in asap7sc7p5t is active-LOW (the pin is RESETN / SETN),
# so synthesis inserts one inverter and drives ~2600 reset pins from it. That
# is expected and correct at this stage; the reset tree is built during CTS
# alongside the clock tree, which is why the net is ideal here.
#
# reset has no de-assert synchronizer in the RTL, so the recovery/removal arcs
# are not meaningful. If you add a 2-flop synchronizer later, DELETE the false
# path so those arcs get checked properly.
set_ideal_network    [get_ports $RST_PORT]
set_false_path -from [get_ports $RST_PORT]

# ----------------------------------------------------------------------------
# 3. I/O timing
#    Budget 40% of the period each side for the surrounding blocks.
#    These scale automatically as you shrink CLK_PERIOD.
# ----------------------------------------------------------------------------
set IN_DELAY  [expr {0.40 * $CLK_PERIOD}]
set OUT_DELAY [expr {0.40 * $CLK_PERIOD}]

set ALL_IN [remove_from_collection [all_inputs] [get_ports "$CLK_PORT $RST_PORT"]]

set_input_delay  -clock $CLK_NAME -max $IN_DELAY  $ALL_IN
set_input_delay  -clock $CLK_NAME -min 10.0       $ALL_IN
set_output_delay -clock $CLK_NAME -max $OUT_DELAY [all_outputs]
set_output_delay -clock $CLK_NAME -min 10.0       [all_outputs]

# ----------------------------------------------------------------------------
# 4. Drive and load
# ----------------------------------------------------------------------------
set_driving_cell -lib_cell $DRIVING_CELL -pin $DRIVING_PIN $ALL_IN
set_load         $OUT_LOAD [all_outputs]
set_input_transition 10.0 [get_ports $CLK_PORT]

# ----------------------------------------------------------------------------
# 5. Design rule constraints
# ----------------------------------------------------------------------------
set_max_transition $MAX_TRAN [current_design]
set_max_fanout     16        [current_design]
# No global set_max_capacitance: the ASAP7 libraries carry per-pin
# max_capacitance values, which are more accurate than one blanket number.

# ----------------------------------------------------------------------------
# 6. Optimisation goals
# ----------------------------------------------------------------------------
set_max_area 0
set_clock_gating_check -setup 20.0 -hold 10.0

# ----------------------------------------------------------------------------
# 7. Operating conditions
#
#    Left commented: each ASAP7 .lib carries exactly one operating_conditions,
#    so reading the SS libraries (syn.tcl) or the MMMC views (mmmc.tcl)
#    already selects the corner.
# ----------------------------------------------------------------------------
# set_operating_conditions -library asap7sc7p5t_SIMPLE_RVT_TT <COND_NAME>
