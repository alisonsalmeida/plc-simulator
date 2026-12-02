# Backlog

## Next

- [x] Editor: dropping an instruction always opens the address dialog and cancelling it drops nothing; insert it anyway with "?" operands, like RSLogix
- [x] Editor: the side dividers lag behind the mouse (same problem the Data Table divider had)
- [x] Editor: let the user drag the side dividers (left project tree / right I/O panel widths are fixed today) and collapse the left panel
- [x] Editor: the ladder / Data Table divider drags too slowly and does not follow the mouse
- [x] App startup opens a ready-made example project with analog modules; it must open blank, or with the last change autosaved (app data folder)
- [ ] Remote I/O over USB serial with an ESP32: separate remote modules (REM-IB8 digital in, REM-OB8 digital out, REM-NI2 analog in, REM-NO2 analog out), each in its own slot and addressed like any slot (I:/O:), at most one of each type per chassis, all served by one ESP32 adapter connection configured on the chassis; no new instructions; analog output is a plain analog value (no PWM); fixed ESP32 firmware with a configurable io_mapping.h (point -> GPIO); spec in docs/remote-io-spec.md; phases 1-3 and 5 done, bench test with a real ESP32 pending; for CLP II project 2 (needed before 05/01/2027)
- [x] SCP instruction (Scale with Parameters: input min/max, scaled min/max, linear, no clamping, INT and REAL), for CLP II project 2 (needed before 05/01/2027)
- [x] Set 1: R6 Control data file, Shift Registers (BSL, BSR) and FIFO/LIFO queues (FFL, FFU, LFL, LFU)
- [x] Fix editor exceptions: Scrollbar unattached ScrollController in LadderView
- [x] Modular I/O and chassis hardware configuration (RSLogix-style IO Configuration tab/window: customizable chassis/rack with slots for CPU, digital input, digital output, analog input/output, and communication modules with visual assembly view of the physical PLC rack)
- [x] Set 2: Sequencer instructions: SQO (Sequencer Output), SQC (Sequencer Compare), SQL (Sequencer Load)
- [x] Configurable peripheral mapping to chassis modules (allow assigning thumbwheel and 7-segment display to dedicated digital I/O slots/words to avoid competing with default I:0/O:0)
- [x] Unassociated peripheral state: show ⊘ ("⊘ Não Associado" in slot dropdown, "⊘" under dials/digits, unbind I/O)
- [x] Free hardware I/O mapping: allow mapping the 16 digital inputs bank to slot N, digital outputs bank to slot Y, analog inputs/outputs to dedicated slots, and persist mapping in project save
- [x] Set 3: File/Array batch operations: COP (Copy File), FLL (Fill File), AVE (Average File), SRT (Sort File)
- [x] Set 4: Program flow and subroutines: JSR (Jump Subroutine), SBR (Subroutine Header), RET (Return), JMP, LBL, MCR (Master Control Reset), TND (Temporary End)
- [ ] Process simulation window: Bottle Filling Line (animated 2D simulation with conveyor, fill nozzle, capper, reject piston, BSL/BSR shift registers and R6 control file)
- [ ] Compile the program to IR/bytecode instead of interpreting the tree (spec M1)

## Done
- [x] Tag and release v1.0.0 (RSLogix 500-style editor, SLC 500 instruction sets 1-4, chassis config, peripherals, and curriculum examples)
- [x] Pluggable simulation peripherals: 7-segment display (BCD and direct), thumbwheel switch in dedicated Periféricos tab with up to 4 digits
- [x] BCD conversion instructions: TOD (To BCD) and FRD (From BCD)
- [x] I/O bit forcing (Forces ON/OFF) with indicators in data table and status bar
- [x] Bundled curriculum examples: motor reversing with interlock, star-delta starter, batch counter (ADD/MOD), complete tank process
- [x] Remaining curriculum instructions: MOD (modulo/batches), XPY/EXPT (power), SWP (swap bytes), ONS (one-shot rising)
- [x] F8 Data File (32-bit float) and INT <-> REAL conversion for flow and tank volume
- [x] RSLogix-style window chrome, stage 2: project tree, data files, find/replace, status bar
- [x] Parallel branch placement (drop contacts in parallel to create or expand branches easily)
- [x] Move already-placed instructions and branches on rungs (drag and drop to reposition)
- [x] Visual drop target points on the rung wire while dragging instructions; drop anywhere on stretchy wire
- [x] Instruction dialog fix: scrollable layout, analog bit address auto-normalization (e.g. I:1.0 -> I:1.0/0), Enter navigates fields
- [x] Vibrant active I/O green and full-energized rung wire colorization (green 2px rail-to-rail)
- [x] Digital and Analog I/O tabs in IoPanel with expandable real-time waveform charts on analog channels
- [x] Analog signal noise generator with enable/disable toggle for hysteresis demonstration
- [x] Analog I/O: input sliders in the I/O panel (volts / mA) and analog output example (AO module, desktop app)
- [x] Desktop app target instead of web (`flutter build linux` verified)
- [x] Bitwise logic instructions: AND, OR, XOR, NOT (Move/Logical tab)
- [x] Header menu bar with RSLogix menus: File, Edit, View, PLC, Help
- [x] Save/load programs as JSON
- [x] Internal HMI (supervisory) screen bound to data table tags
- [x] Resizable Data Table pane height (drag to grow or shrink)
- [x] Data table view and data movement instructions (N7, MOV/MVM/CLR, Data Files window)
- [x] Timer/Counter instructions: TON, TOF, RTO, CTU, CTD, RES (T4/C5 files)
- [x] Rebuild the editor UI with the RSLogix 500 look shown in `images/` (stage 1: ladder area and instruction toolbar)
- [x] Rung editing: build a circuit from scratch with drag and drop (insert/delete instructions and branches, edit addresses and symbols)
- [x] Instruction symbols as swappable assets (SVG files, one mapping in code)
- [x] Contacts and coils slice: XIC, XIO, OTE, OTL, OTU, branches, I/O panel, RUN/STEP/STOP, bundled examples
