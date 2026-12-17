# FFT32 on ASAP7: RTL-to-GDSII at 1 GHz

<p>
  <a href="#design-and-technology"><img src="https://img.shields.io/badge/PDK-ASAP7_7_nm-0f766e" alt="PDK: ASAP7 7 nm"></a>
  <a href="#synthesis-and-lec"><img src="https://img.shields.io/badge/Synthesis-Cadence_Genus-0d9488" alt="Synthesis: Cadence Genus"></a>
  <a href="#floorplan"><img src="https://img.shields.io/badge/P%26R-Cadence_Innovus_25.10-0d9488" alt="P&amp;R: Cadence Innovus 25.10"></a>
  <a href="#synthesis-and-lec"><img src="https://img.shields.io/badge/LEC-Conformal_PASS-15803d" alt="LEC: Conformal PASS"></a>
  <a href="#results-at-a-glance"><img src="https://img.shields.io/badge/Clock-1_GHz_%40_SS-16a34a" alt="Clock: 1 GHz at SS"></a>
  <a href="#finishing"><img src="https://img.shields.io/badge/Status-GDSII_streamed-4d7c0f" alt="Status: GDSII streamed"></a>
</p>

Full RTL-to-GDSII implementation of a **32-point radix-2 single-path delay feedback (SDF) pipelined FFT** on the ASAP7 7 nm predictive PDK. The block takes 12-bit complex samples one per clock, runs them through five butterfly stages, and streams out 16-bit results in natural order. It was synthesised with a mixed RVT/SLVT library, placed and routed in Innovus, and closed at **1 GHz** at the slow corner with positive setup and hold slack after routing.

## Table of contents

- [Results at a glance](#results-at-a-glance)
- [Design and technology](#design-and-technology)
- [Architecture](#architecture)
- [Flow](#flow)
- [Stage-by-stage summary](#stage-by-stage-summary)
- [Key engineering problems and how I solved them](#key-engineering-problems-and-how-i-solved-them)
- [Known limitations](#known-limitations)
- [Tools](#tools)
- [Author](#author)

## Results at a glance

ASAP7 place-and-route runs at 4x drawn size. Physical numbers below are given at real (1x) size unless marked "drawn".

| Metric | Result |
|---|---|
| Clock | 1000 ps (1 GHz), setup at SS, hold at FF |
| Setup timing (post-route, OCV + CPPR) | WNS **+1 ps**, TNS 0, 0 of 2,584 paths violating |
| Hold timing (post-route) | WNS **+24 ps**, TNS 0, 0 violating paths |
| Design-rule violations (max tran / max cap) | 0 / 0 |
| Logic equivalence (RTL vs netlist) | **PASS**: 2,584 compare points (33 outputs + 2,551 flops), 15 of 15 modules equivalent, 0 aborts |
| Connectivity (all nets, post-fill) | 0 violations |
| Power-grid connectivity | 0 violations after trimming dangling stripe ends |
| Geometry DRC (Innovus `verify_drc`) | 2,229 via-enclosure markers open (see [Known limitations](#known-limitations)) |
| Die | 75.5 × 75.5 µm (302.1 × 302.0 µm drawn) |
| Core | 68.6 × 68.6 µm, 59.6 % standard-cell density, 100 % with fillers |
| Standard-cell area | 2,777 µm² (44,439 µm² drawn), excluding fillers, decaps and taps |
| Instances | 26,488 logic and clock cells (97.6 % SLVT), 2,551 flops; 55,481 including physical cells |
| Clock tree | 44 buffers, 2,551 sinks, 28 ps skew at SS, 136–164 ps insertion delay |
| Routed wire | 58.5 mm on M2–M6 (234.1 mm drawn) |
| Power (Genus estimate, SS, default activity) | 18.8 mW total, 2.1 mW leakage |
| Throughput / latency | 1 sample per cycle; first output 68 cycles after first input |
| Output | GDSII streamed at 4x, then shrunk losslessly to 1x |

Full reports: [synthesis](reports/synthesis) · [LEC](reports/lec/lec_results.rpt) · [post-route timing](reports/timing) · [physical checks](reports/physical)

<p align="center">
  <img src="images/layout_final.png" alt="Final routed FFT32 layout" width="620"><br>
  <sub>Final routed layout (4x drawn view): M5/M6 core ring, power stripes and M2–M6 signal routing, with inputs on the left edge and outputs on the right.</sub>
</p>

## Design and technology

| Item | Detail |
|---|---|
| Design | 32-point radix-2 SDF FFT, top module `FFT` |
| Interface | `din_r` / `din_i` 12-bit signed in, `dout_r` / `dout_i` 16-bit signed out, `in_valid` / `out_valid` handshake |
| Datapath | Five radix-2 butterfly stages with feedback delay lines of 16, 8, 4, 2 and 1 samples |
| Twiddles | Four ROMs (16, 8, 4, 2 entries), Q.8 format; stage 5 uses a fixed twiddle of 1 |
| Arithmetic | Q16.8 internal (24-bit), complex multiply in the 3-multiplier form with exact intermediate widths |
| Pipelining | Registers after stages 1, 2 and 3, added to reach 1 GHz (+3 cycles latency) |
| Output ordering | Bit-reversed results written into a 32-entry buffer, then streamed out in natural order |
| Reset | Asynchronous, active high |
| PDK | ASAP7 7 nm predictive PDK, `asap7sc7p5t` 7.5-track library, 4x scaled LEF and QRC tech file |
| Threshold voltages | RVT + SLVT, with SLVT used where the timing needs it |
| Corners | `view_SS` (setup) and `view_FF` (hold), typical RC |
| Routing layers | Signal routing on M2–M6 |

## Architecture

Each stage pairs one radix-2 butterfly with a feedback delay line. Samples first fill the delay line, then come back to meet their butterfly partner, so the whole FFT runs on one sample per clock without a frame memory. Twiddle factors come from small per-stage ROMs; stage 5 needs only W = 1, so it has no ROM. The three pipeline registers split the slowest multiply paths. The worst remaining path runs from the stage-3 delay line through the twiddle multiply into P3.

<p align="center">
  <img src="images/architecture.svg" alt="FFT32 architecture: 32-point radix-2 SDF pipeline" width="620">
</p>

## Flow

<p align="center">
  <img src="images/flow.svg" alt="RTL-to-GDSII flow" width="100%">
</p>

## Stage-by-stage summary

### Synthesis and LEC

- Genus reads all five cell groups (AO, INVBUF, OA, SEQ, SIMPLE) in both RVT and SLVT at the SS corner, plus the 4x tech and cell LEFs for physical-aware wire estimates.
- The script fails on any black box or inferred latch, keeps hierarchy for LEC, and blocks filler, decap, tap and scan-flop cells.
- Result: 23,136 cells, 2,551 flops, 48,535 µm² drawn cell area, 98.1 % of instances SLVT. Genus met the 1000 ps clock (reported slack 0 ps).
- The critical path runs from the stage-3 delay line through the complex multiplier into the stage-3 pipeline register.
- `write_do_lec` produced the Conformal dofile, which keeps the mapping information Genus has about merged and renamed flops.
- Conformal checked in two steps. RTL against the intermediate mapped design used a hierarchical compare: all 15 modules were equivalent, and the aborts on the multiplier modules were resolved to 0. The mapped design against the final netlist then passed on all 2,584 compare points.

### Floorplan

- Core of 274.46 × 274.32 µm drawn (254 rows), sized from the synthesis area at about 65 % target utilisation.
- A 13.8 µm margin on every side leaves room for the core power ring, giving a 302.1 × 302.0 µm drawn die.
- `setLibraryUnit -time 1ps` is set before the design is read, because the ASAP7 libraries are in picoseconds.
- Clock and inputs are on the left edge and outputs on the right edge, all on M4 with 20-track spacing.

### Power plan

- Core ring: M6 on top and bottom (1.152 µm drawn), M5 on left and right (0.864 µm).
- Followpin rails on M1 and M2, then stripes on M3 (vertical), M4 (horizontal), M5 (vertical) and M6 (horizontal), with stacked vias between them.
- Every stripe width is an odd multiple of the layer's half-pitch, so the stripes stay on the SADP grid.
- Well taps every 50 µm (1,524 tap cells).
- `verifyConnectivity` found dangling stripe ends at the ring boundary on M3–M6. Trimming each layer with `editTrim` brought PG connectivity and PG DRC to zero.

<p align="center">
  <img src="images/power_grid.png" alt="Power grid before placement" width="620"><br>
  <sub>Power grid before placement: core ring, M3–M6 stripes and the followpin rails across all 254 rows.</sub>
</p>

### Placement

- Timing-driven `place_design`, with routing capped at M6.
- `optDesign -preCTS` repaired transition, capacitance and fanout, followed by `refinePlace` and `checkPlace`.

<p align="center">
  <img src="images/placement_modules.png" alt="Placement coloured by module" width="620"><br>
  <sub>Placement coloured by module. The placer kept each part of the design in its own region without any region constraints.</sub>
</p>

### CTS

- The clock net was released from the synthesis constraints (ideal network, `dont_touch`) before CTS.
- CCOpt used SLVT buffers (BUFx4 to BUFx24) and inverters, with a 20 ps skew target and a 50 ps maximum transition.
- Result: 44 buffers driving 2,551 sinks, 28 ps skew and 136–164 ps insertion delay at SS.
- After CTS, setup was at −12 ps and hold at −7 ps. `optDesign -postCTS` and `optDesign -postCTS -hold` brought setup to +3 ps and hold to about 0 ps.

<p align="center">
  <img src="images/clock_tree.png" alt="Clock tree after CTS" width="620"><br>
  <sub>Clock tree after CTS: the clock net (red) enters at the <code>clk</code> pin on the left edge and branches through 44 buffers to 2,551 flops.</sub>
</p>

### Routing

- `route_opt_design -route` routed M2–M6 with no violations reported by NanoRoute.
- With on-chip variation and CPPR switched on, setup dropped to −10 ps (TNS −46 ps, 8 paths).
- `route_opt_design -opt -setup` recovered it to −1 ps, and `ecoRoute -fix_drc` finished at **+1 ps setup and +24 ps hold**, with no max-transition or max-capacitance violations.

<table>
  <tr>
    <td align="center"><img src="images/routing_zoom.png" alt="Routing in a dense region" width="300"></td>
    <td align="center"><img src="images/routing_zoom_close.png" alt="Routing close-up with pin labels" width="300"></td>
  </tr>
  <tr>
    <td align="center"><sub>Routing in a dense region</sub></td>
    <td align="center"><sub>Closer view, with cell pin labels (A, B, Y) visible</sub></td>
  </tr>
</table>

### Finishing

- Decap cells (x1 to x10) and fillers filled the empty sites: 9,082 decaps and 22,387 fillers.
- Final checks: post-route timing on both views, `summaryReport`, `verify_drc` and full `verifyConnectivity` (0 violations).
- Saved a post-route netlist and a flat physical netlist for LVS.
- `streamOut` wrote the GDSII at 4x, merging the RVT and SLVT cell GDS files.
- A short Python script then changed only the GDS `UNITS` record (4000 to 16000 DBU per µm), so every shape becomes exactly 1/4 size without rounding any coordinate.

## Key engineering problems and how I solved them

**1. Getting from 387 MHz to 1 GHz.**
The first RVT-only synthesis had a 2,528 ps data path, a ceiling of about 387 MHz. Adding SLVT and one pipeline register reached 693 MHz, and three pipeline registers reached 1,093 MHz in synthesis. Reading both libraries let Genus keep RVT on easy paths and spend SLVT only where needed. I set the clock to 1000 ps instead of the 915 ps floor, so routing had about 85 ps to absorb. Routing used almost all of it: the design closed at +1 ps.

**2. Most of the netlist had no timing data in Innovus.**
After multi-Vt synthesis the netlist was about 98 % SLVT, but the first MMMC setup loaded only the RVT libraries. That left most instances without timing arcs. The fixed version loads all ten `.lib` files (five cell groups × two Vts) in both the SS and FF library sets.

**3. Picosecond units and 4x scaling.**
The ASAP7 libraries use picoseconds, so an SDC written with 45 nm habits ("10.0" meaning 10 ns) would be wrong by 1000x. I wrote the SDC in ps and set `setLibraryUnit -time 1ps` before reading the design. The 4x LEF also has to be paired with the `scaled4x` QRC tech file, because the unscaled file gives RC wrong by 4x without any error. For signoff-size geometry, I shrank the GDS through its `UNITS` record instead of dividing coordinates, which avoids rounding.

**4. A power grid that follows SADP rules.**
ASAP7 uses self-aligned double patterning, so stripe widths must be odd multiples of the layer's minimum width plus space. Round-number widths land off-grid and produce DRC errors. I derived every width from the half-pitch (for example 0.072 × 13 = 0.936 µm on M3) and checked DRC after each layer. Stripes that ran to the ring boundary left dangling ends on M3–M6, which I removed layer by layer with `editTrim` until PG connectivity was clean.

**5. Equivalence checking a multiplier-heavy datapath.**
An earlier 45 nm run of this design had unmapped compare points. I cleaned the RTL so that synthesis had nothing to delete silently: no unused counters, no constant or duplicated input flops, and no latches. I also kept the mapping information from `write_do_lec`. The flat compare still aborted on the multiplier modules, so I ran a hierarchical compare with datapath analysis. That made all 15 modules equivalent with 0 aborts.

**6. Clock-tree setup and post-route closure.**
The synthesis SDC marks the clock net ideal and `dont_touch`, which would keep CCOpt from buffering it. Releasing it in Innovus failed with TCLCMD-1048 until I enabled the active constraint mode with `set_interactive_constraint_modes`. The PDK example's 5 ps skew target was unrealistic for 2,551 flops, so I set 20 ps and 50 ps transition with SLVT buffers. After routing, switching on OCV with CPPR exposed −10 ps on 8 paths. Post-route setup optimisation and an ECO route brought it to +1 ps without breaking hold.

## Known limitations

- **Geometry DRC is not clean.** Innovus `verify_drc` with same-via-cell checking reports 2,229 via-enclosure markers: 2,219 on V3 and 10 on V5. There are no spacing or short markers. NanoRoute's own check reports zero, and connectivity is clean. ECO routing reduced the count from 2,341 but did not clear it.
- **No signoff DRC/LVS.** The 1x GDS has not been checked with a physical-verification tool against the ASAP7 deck.
- **Clock skew target missed.** Skew is 28 ps against a 20 ps target. Timing still closes, but with only +1 ps of setup margin at SS.
- **Limited corner coverage.** Timing uses two views (SS for setup, FF for hold) with a single typical RC corner. IR drop and electromigration were not analysed.
- **Power is a synthesis estimate.** The 18.8 mW figure is from Genus with default switching activity. It is not a post-route, vector-based number.
- **LEC covers RTL to synthesised netlist only.** The post-route netlist was not re-checked against the RTL.
- **Functional scope.** The design processes one 32-sample frame per reset. Full-scale 12-bit inputs can overflow the 16-bit output, so input amplitude should stay within about ±700. Reset has no de-assertion synchroniser and is false-pathed in the SDC.

## Tools

| Tool | Use |
|---|---|
| Cadence Genus 25.10 | Logic synthesis |
| Cadence Conformal LEC 25.20 | RTL-to-netlist equivalence |
| Cadence Innovus 25.10 (CCOpt, NanoRoute) | Floorplan, power, placement, CTS, routing, verification, GDSII |
| ASAP7 PDK (`asap7sc7p5t`) | 7 nm predictive standard cells, 4x LEF, QRC tech file, layer map |
| Python 3 | Script for the lossless 4x-to-1x GDS shrink |

## Author

**Saifur Rahman**<br>
B.Sc. in Electrical & Electronic Engineering<br>
Chittagong University of Engineering and Technology (CUET)

<a href="https://www.linkedin.com/in/saifur-rahman-913b8624b/"><img src="https://img.shields.io/badge/LinkedIn-Saifur_Rahman-0A66C2?logo=linkedin" alt="LinkedIn"></a>
<a href="mailto:saifurrahman0428@gmail.com"><img src="https://img.shields.io/badge/Email-saifurrahman0428%40gmail.com-D14836?logo=gmail&logoColor=white" alt="Email"></a>
