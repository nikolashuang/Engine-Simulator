# Engine model

Phase 1 is a steady-state, cycle-averaged model of a four-stroke, naturally aspirated, spark-ignition engine. It answers: "held at this RPM with this manifold pressure, intake temperature and mixture, what torque does the crank deliver?" Phase 2 (below) adds time, inertia, the throttle and manifold, idle control, starting, stalling and the rev limiter on top of it. There is still no temperature state.

## Approach

Indicated work is computed from the fuel the trapped air can burn. Friction and pumping losses are subtracted explicitly. Everything is expressed as mean effective pressure (MEP), the work per cycle divided by displacement, because:

- torque comes straight from BMEP, so zero RPM never divides by zero;
- power is always computed as torque × ω, so torque and horsepower cannot disagree;
- engines of different sizes can be compared directly (BMEP is size-independent).

Brake thermal efficiency is an output, not an input, so losses are never counted twice.

## Equations

Symbols: B bore, S stroke, n cylinder count, N RPM, ω angular velocity, CR compression ratio. All SI.

Geometry (`EngineGeometry`):

```
Vd  = π/4 · B² · S · n                       displacement (m³)
Vc  = (π/4 · B² · S) / (CR − 1)              clearance volume per cylinder
Up  = 2 · S · N / 60                         mean piston speed (m/s)
ω   = 2π · N / 60
```

Air and fuel (`EnginePerformance`):

```
ρ        = p_manifold / (R · T_intake)       R = 287.05 J/(kg·K), dry air
VE       = curve(N)                          linear interpolation, held flat outside its range
x_r      = (1/CR) · (p_amb / p_manifold)^(1/γ)   ideal residual gas fraction
f_charge = (1 − x_r) / (1 − x_r,WOT)         part-load charge factor, 1 at WOT
m_air    = VE · f_charge · ρ · Vd            air trapped per cycle (whole engine, kg)
ṁ_air    = m_air · N / 120                   = Vd · N/120 · VE · ρ  (kg/s)
AFR      = λ · AFR_stoich
ṁ_fuel   = ṁ_air / AFR                       zero when the rev limiter cuts fuel
```

Combustion:

```
η_otto   = 1 − CR^(1 − γ)                    ideal Otto cycle efficiency
η_i      = η_otto · k_cycle · f_λ(λ)         indicated efficiency
W_i      = (m_air / AFR_stoich) · LHV · η_i  indicated work per cycle (J)
IMEP     = W_i / Vd
```

`W_i` uses the stoichiometric share of fuel, which is the most the trapped oxygen can burn. Running richer than that adds fuel flow but no energy, so rich mixtures raise consumption without raising power. `f_λ` is an empirical curve that peaks slightly rich (λ ≈ 0.88) and falls off lean, standing in for the effects of mixture on burn rate, charge cooling and dissociation.

Losses and output:

```
FMEP     = a + b · Up + c · Up²              friction (Pa)
PMEP     = p_ambient − p_manifold            pumping, ≈ 0 at wide open throttle
BMEP     = IMEP − FMEP − PMEP
T        = BMEP · Vd / (4π)                  four-stroke: one power stroke per cylinder per 2 rev
P        = T · ω
hp       = P / 745.699872
BTE      = P / (ṁ_fuel · LHV)                0 when no fuel flows
```

Above `Limits.RevLimitRpm` the ECU cuts fuel: IMEP = 0, so torque is negative (friction and pumping only). That is the engine-braking torque Phase 2 will need.

The residual term matters only at part throttle. The VE curve is measured at wide open throttle, so it already contains the WOT residual; `f_charge` adds only the extra burned gas left behind when the manifold is below exhaust pressure. It is what keeps idle manifold pressure near 20 kPa instead of an unrealistically deep vacuum.

## Dynamic simulation (Phase 2)

`EngineSimulator.Step(config, state, input, dt)` advances one fixed step. `Advance(config, state, input, elapsed)` runs whole fixed steps for frame-driven callers and carries the remainder, so results do not depend on frame rate.

Rotational dynamics (semi-implicit Euler):

```
I        = I_crank + I_flywheel + I_accessories + n · m_recip · r² / 2
T_comb   = IMEP · Vd / 4π                    0 when ignition off, limiter cut or N < MinFiringRpm
T_loss   = (FMEP + PMEP) · Vd / 4π           always opposes rotation
T_start  = T_stall · max(0, 1 − N / N_noload)
ω'       = ω + (T_comb + T_start − T_load − T_loss) / I · dt
```

At standstill the losses act as static friction: the crank only moves if the driving torque exceeds them. The crank never reverses. `T_load` is supplied by whatever is attached (a dyno, a drivetrain); a negative load means the engine is being driven, which can push it past the ECU limit, because a fuel cut cannot stop a drivetrain.

Throttle and manifold (`EngineIntake`), a mean-value model:

```
A_plate  = π/4 · D² · (1 − cos φ / cos φ0)   φ from φ0 (closed) to 90° (wide open)
A_eff    = Cd · (A_plate + bypass · A_bypass,max + A_leak)
ṁ_in     = A_eff · p_amb / √(R T) · Ψ(p_man / p_amb)       compressible orifice, chokes at 0.528
ṁ_out    = VE · f_charge · Vd · N/120 · p_man / (R T)
dp/dt    = (R T / V_manifold) · (ṁ_in − ṁ_out)
```

The manifold equation is integrated with backward Euler, solved by bisection, because its time constant (about 30 ms at 7000 RPM up to about 300 ms at idle) approaches the step size.

Control (stays here until the ECU phase):

- Idle: PI controller on the idle air bypass, target `Limits.IdleRpm`. The integrator runs only while the engine fires within 400 RPM of idle (`IDLE_INTEGRATION_BAND_RPM`, estimate), so it keeps the opening it learned at idle while the engine is revved, and the integral term alone is held inside the valve's travel (anti-windup). Coming down, the valve keeps a share of that learned opening that grows from 0 at 400 RPM above idle to all of it at idle (dashpot), so the revs land on idle. Before 2026-12-16 the back-calculated anti-windup stored opening at high RPM; on the way down it opened the valve as fuel returned, the revs jumped back over the overrun cut and the engine hunted between about 1,700 and 2,000 RPM for seconds before idling (the bike's "hiccup").
- Rev limiter: fuel cut above `Limits.RevLimitRpm`, restored `RevLimitHysteresisRpm` below it.

Time step: `FIXED_DT = 1/240 s`. The free-rev time from 1000 to 6000 RPM at WOT is 0.4139 s at 1/240 s and 0.4139 s at 1/2000 s (`tests/DynamicsTests`, "fixed step converges"). The implicit manifold update is what makes this converge; an explicit update was 4% off at 1/240 s.

A sample trace (start, idle, WOT to the limiter, lift-off, load, shutdown) is generated in [ReferenceEngineRun.md](ReferenceEngineRun.md).

## Modular assembly (Phase 3)

`EngineAssembly.Build` turns one part per slot into an ordinary `EngineConfiguration`; everything downstream (performance, dyno, dynamic simulation) is unchanged. All parts are fictional; every part number in `ComponentConfig` is an estimate.

### Geometry and compression

- Bore = piston bore, which must lie in the block's `[BoreMin, BoreMax]` and be at least the head's `MinBore` (valve clearance). Stroke = crank stroke, at most the block's `MaxStroke`.
- Deck clearance (piston crown below the deck at TDC): `d = H_deck − (r + L + h_c)`, r = stroke / 2, L = rod length, h_c = piston compression height.
- Piston-to-head clearance = d + compressed gasket thickness. ≤ 0 cannot be assembled; below 0.7 mm (estimate) is unreliable.
- Clearance volume per cylinder: `V_c = V_chamber + A·t_gasket + A·d + V_crown`, A = π/4·B², V_crown positive for a dish and negative for a dome. `CR = (V_s + V_c) / V_c`.
- Stock parts: 45.6 cc chamber + 4.07 cc gasket + 2.90 cc deck = 52.6 cc, CR 10.50, the same as the reference engine.

### Fit checks (cannot assemble)

Head interface vs block, bore range, valve-to-bore clearance, stroke vs block, rod big end = crank journal, rod small end = piston pin, cam valve lift ≤ piston valve relief depth, piston-to-head clearance > 0, rod longer than the crank radius. Then `EngineValidation` runs on the derived config; its errors also mean cannot assemble.

### Inertia, friction, combustion

- Rotating inertia: crank + n·(2/3·m_rod)·r² (big ends as point masses on the pin) + flywheel + block accessories.
- Reciprocating mass per cylinder: m_piston + m_rod/3.
- FMEP: the reference coefficients, with the constant term × cam `FrictionFactor` (spring load) and the speed terms × piston `FrictionFactor` (calibration).
- k_cycle = 0.75 × head `ChamberEfficiency` (the 8-valve head's slower burn is 0.96, estimate).

### Limits

- Rod tensile load at TDC on the exhaust stroke: `F = m_rec·r·ω²·(1 + r/L)`. Solved for the speed where F reaches the rod's rating. Stock: 7994 RPM.
- Mechanical max = the lowest of crank `MaxRpm`, flywheel `MaxRpm`, cam `MaxValveRpm` (valve float) and the rod-load speed. Issues name the part that sets it.
- Recommended max = 92% of mechanical max (estimate). Max mean piston speed = the piston rating.

### Breathing: volumetric efficiency from parts

`VE(N) = VE_cam(N) · f_valve(Z) · r_intake(N)`, sampled every 500 RPM from 500 to 9000.

- Cam: `VE_cam = 0.55 + (VE_peak − 0.55)·exp(−½·(ln(N/N_peak)/σ)²)`.
  - `N_peak = 4800·exp((duration − 220)/70)`: longer duration moves the best breathing speed up.
  - `σ = 1.2 − 0.008·max(overlap, 0)`, at least 0.6, overlap = duration − 2·LSA: more overlap narrows the band, so a race cam loses low-end VE.
  - `VE_peak = 0.93·min(1, (lift/d_valve)/0.25)^0.3`: below L/D ≈ 0.25 the curtain area limits flow.
  - Every constant here is a calibration value. The log-normal band shape is a gameplay-grade fit, not a gas-dynamics model.
- Valve choking: Taylor's inlet Mach index `Z = (B/d_eff)²·U_p/(C_i·a)`, d_eff = d·√n (n intake valves), a = 346 m/s, C_i = head `FlowCoefficient`. `f_valve = 1/(1 + (max(0, Z − 0.5)/0.3)²)`. The form follows Taylor's observation (cited in Heywood) that VE drops quickly once Z passes about 0.5 to 0.6; the 0.5 onset and 0.3 width are calibration.
- Intake duct and filter loss: `Δp = ζ·ṁ²/(2ρA²)` on the duct area. With density and flow both scaling with the pressure ratio r after the loss (isothermal), `r = 1/(1 + c/p_amb)`, c = ζ·ṁ₀²/(2ρ₀A²) at ambient. Stock intake costs about 1.5% at 6500 RPM.
- The throttle body itself is not in this curve; the dynamic simulator already models flow through it.

### Exhaust backpressure

- `Δp_exh = ζ·ṁ_exh²/(2·ρ_exh·A²)`, ṁ_exh = air + fuel at λ 0.88, ρ_exh at 101325 Pa and 1000 K (estimate). Stored as `ExhaustBackpressure` (X = RPM, Y = Pa above ambient at WOT). Stock exhaust: about 15 kPa at 6000 RPM.
- At part load it scales with `(p_man/p_amb)²` because flow scales with manifold pressure.
- It enters the model twice: pumping `PMEP = p_exh − p_man`, and residual gas through `x_r = (1/CR)·(p_exh/p_man)^(1/γ)`. The WOT residual reference stays at ambient exhaust pressure, so a restrictive exhaust lowers the trapped charge even at WOT.
- With no curve (the reference engine) exhaust pressure equals ambient and all Phase 1 results are unchanged (regression test).

### Outcomes

| Outcome | Meaning | Examples |
| --- | --- | --- |
| CannotAssemble | Parts do not physically go together; no config | Race cam with cast pistons (valve hits piston), stroker crank with standard pistons (piston hits head), stroker crank in the aluminium block |
| Unreliable | Runs, but something is past its rating | Rev limit above the weakest part, piston speed above the piston rating, tight piston-to-head clearance, compression likely to knock |
| PoorPerformance | Runs, but wastes potential | Cam power band above the rev limit, valves choking at the rev limit (Z > 0.65), low compression |
| Compatible | No issues | All presets |

Preset results are generated in [PresetBuilds.md](PresetBuilds.md). The stock build has the reference geometry (1998 cc, CR 10.5) but its own derived VE, so it makes 170.6 N·m and 132.1 hp against the reference's 173.6 N·m and 138.0 hp. It was not tuned to match.

## Layouts, cranks and firing (liter bikes)

`Layout` is `"Inline"` or `"V"` with `BankAngle` (deg between banks, 0 inline). Each cylinder has a `CylinderPlacement`: its axis angle (banks lean ±BankAngle/2 from vertical, from the block), its crank pin angle (from the crank) and its offset along the crank (from the block). `Crank = { Arrangement, FiringOrder }`, where `Arrangement` is `"Flatplane"` or `"Crossplane"`. `EngineCrank` works out the following from that geometry alone. None of it changes cycle-averaged torque, so no crank adds power.

```
TDC of cylinder i      a_i = AxisAngle_i − PinAngle_i          (and a_i + 360°)
Firing                 each cylinder fires at a_i or a_i + 360°; for a firing order, the cam phasing
                       that keeps the order inside one 720° cycle with the smallest largest gap
Reciprocating force    F = m·r·ω²·(cos t + λ·cos 2t)  along the cylinder axis, t = angle past TDC, λ = r/L
Free force, order k    vector sum, split into parts turning with (e^{ikφ}) and against (e^{−ikφ}) the crank;
                       counterweights cancel only the primary part turning with the crank
Free couples           the same, weighted by each cylinder's offset from the middle of the row
Inertia torque         T = m·r²·ω²·(λ/4·sin t − ½·sin 2t − 3λ/4·sin 3t)   per cylinder, summed
```

Checked by hand in tests: a flat-plane four fires every 180° and has a secondary force of 4·m·r·ω²·λ with no couples; a crossplane four fires 270-180-90-180, has no free forces but a primary rocking couple, and cancels the reciprocating inertia torque that a flat-plane four adds up (2·m·r²·ω²). A 90° V-twin fires 270-450 with no free primary force. A 90° V4 with a 70° split-pin crank comes out at the published 90-200-90-340 pattern of such engines. A 90° V4 on a 180° two-pin crank fires 90-180-270-180, the same intervals as the crossplane four.

The liter-bike parts are fictional estimates. One 998 cc crankcase (77 × 53.6 mm, 102 mm rods, CR 13.0) takes either a flat-plane crank (0.009 kg·m², 15,000 rpm) or a crossplane crank (0.0125 kg·m², 14,500 rpm; heavier counterweights cancel the rotating half of its rocking couple). With every other part shared, the two dyno identically (106.4 N·m; 198 hp at the I4's 14,000 limit, 197 hp at the CP4's 13,800) and the crossplane revs more slowly. The 998 cc 90° V4 (81 × 48.4 mm, CR 13.15) makes 107.9 N·m and 208 hp at its 14,500 limit, from its larger bore and valves.

Nikolas asked for about 200 hp (2026-12-15). The first build made 135 to 150 hp, so the parts gained what real superbikes have and the car-derived parts did not; nothing was added to the model itself except the optional tuning gain:
- Wave tuning (`Intake.TuningGain`, `Exhaust.TuningGain`, estimates): resonant ram-air airbox with variable stacks +10%, tuned 4-2-1 primaries +8% (V4 +7%) of peak VE, only inside the cam band. Peak VE becomes about 1.07, against 0.93 untuned. Car and 600 parts have no gain.
- Friction: pistons `FrictionFactor` 0.65 (short skirts, low-tension rings, coatings) and cams 0.85 / 0.9 (coated finger followers, no belt-driven accessories). FMEP at 14,000 rpm is about 2.2 bar instead of 3.6.
- Heads: `ChamberEfficiency` 1.03 (compact chamber, less time to lose heat at high rpm), 32 mm (I4) and 34 mm (V4) intake valves, a 90 mm ram-air duct with loss coefficient 1.5.
The 600 keeps its original parts (95 hp), so it is now the one with the known calibration gap.

What the crank does not do yet: firing pulses are faster than the 1/240 s step (2.5 ms apart at 12,000 rpm on a four), so firing intervals, free shaking and inertia torque are reported (the bench shows them) and given to the sound, but they do not change tyre grip, vibration wear or mechanical stress.

## Starting: ECU crank sync

The ECU fires nothing until the crank has turned `Control.SyncRevolutions` times since it last stood still (2, estimate: the worst case to see the crank wheel's missing tooth and the cam phase sensor, one 720° cycle). `EngineState.CrankSyncAngle` counts the angle; it resets only when the crank stops, because `IgnitionOn` also serves as spark cut (launch control). At 250 to 450 rpm cranking this adds about half a second: the stock car now first fires at about 0.54 s and the bikes at about 0.35 to 0.38 s (before: 0.10 s and 0.02 s). `EngineSimulator.SetRunning(config, state, rpm)` puts an engine at speed already in sync, for tests and dyno rigs. Drag races hold the starter for 1.0 s (was 0.6 s), and the drag driver no longer upshifts while the driven tyre is sliding: at 200 hp the superbike spins its tyre in 1st, and shifting on wheelspin rpm put it in 5th at 80 km/h (11.7 s quarter mile, slower than the 600). Holding the gear gives about 10.15 s.

## Supersport 600 (motorcycle engine)

Fictional 599 cc inline-four built from its own parts family: 66 × 43.8 mm, 88 mm rods (rod/stroke 2.0), CR 13.1, 16 valves with 27 mm intake valves, a 245/108 cam, four 40 mm throttle bodies (treated as one 80 mm throttle of the same area), 0.16 m runners, 4-2-1 exhaust, rev limit 15,500 and mechanical max 16,500 (crank). All part values are estimates. Results are in [PresetBuilds.md](PresetBuilds.md): 54 N·m at 8000 RPM and 98 hp at the 15,500 RPM limit. That is below what current 600 cc supersport engines are generally quoted at, so it is a calibration gap rather than a target. The likely causes are the friction correlation (fitted on car engines, so about 3.2 bar FMEP at 15,500 RPM) and the breathing band being too wide. The model was not tuned to close the gap.

Intake runner length: `N_peak = 4800·exp((duration − 220)/70)·(0.40/L_runner)^0.5`. Simple wave theory gives tuned RPM ∝ 1/L; half of that exponent is credited to runners and the rest is left to the cam (calibration).

## Drivetrain and vehicle (first slice of Phases 8-9)

`VehicleSimulator.Step(vehicle, engine, state, input, dt)` runs the engine, clutch, gearbox and a point-mass vehicle at the same 1/240 s fixed step.

- Overall ratio `G = gear ratio × final drive`. Road speed at engine speed: `v = ω_e / G · r`.
- Vehicle: `m_eff·dv/dt = T_c·G·η/r − ½ρC_dA·(v + v_wind)² − C_rr·m·g·cosθ − m·g·sinθ − F_brake`, with `m_eff = m + I_wheels/r²`, ρ = 1.184 kg/m³. No reverse motion.
- Clutch: each step it carries the lock torque that makes engine and gearbox-input speeds equal at the end of the step,
  `T* = ((ω_e − ω_in)/dt + T_e/I_e + T_r/I_v) / (1/I_e + η/I_v)`, with `I_v = m_eff·r²/G²` and `T_r` the road load reflected to the gearbox input. If |T*| is above the capacity, the clutch slips at the capacity.
- Capacity is the smallest of three limits:
  - clutch: `ClutchMaxTorque × engagement`;
  - tyre grip: `μ·f(κ)·N_driven·r/(G·η)`, where `N_rear = m·g·cosθ·f_rear + m·(a + g·sinθ)·h/L − ½ρv²·C_LA_rear` (weight transfer, grade, aero lift; Phase 9);
  - for motorcycles, the wheelie limit `a ≤ g·(1 − f_rear)·L/h`, which stands in for the rider holding the front down.
- Tyre slip (Phase 9): slip ratio `κ = (v_wheel − v)/max(|v_wheel|, |v|, 0.5 m/s)`, bounded to ±1. Friction is the full μ up to `TireSlipPeak` (car 0.10, bike 0.12) and falls linearly to `TireSlidingFactor`·μ (0.75) at κ = 1 (estimates). The tyre is a stick-slip coupling: while the drive torque is under peak grip it rolls (slip below the peak is not resolved). Once it breaks away it turns with the engine (clutch in), so the wheel speed is `ω_e/G·r`, and its grip follows f(κ) until the drive torque falls back under it. That is wheelspin on a launch, or a skid on an over-revving downshift.
- Road (Phase 9): `VehicleInput.Road` = {Grade (rise/run), HeadWind (m/s), SurfaceFriction (multiplier, about 0.7 wet)}. The vehicle never rolls backwards; on a downhill it rolls forward unless braked.
- Automatic clutch: it starts to bite at `ClutchEngageStartRpm`, then comes fully in over `AUTO_CLUTCH_ENGAGE_TIME` (0.6 s, estimate) like a driver feeding the pedal out (or by `ClutchEngageFullRpm` if the engine gets there first). While it comes out it carries at most `AUTO_CLUTCH_GRIP_MARGIN` (0.95, estimate) of the tyre's grip, so it never dumps the flywheel into the tyre, and it eases back out if the engine falls below `AUTO_CLUTCH_STALL_GUARD` x `ClutchReleaseRpm` (1.2, estimate). The engine is pulled down to road speed and locks within about 1.5 s (about 2 s in the hatchback, which is grip-limited in 1st), then climbs with road speed. Once locked it stays in until the engine falls below `ClutchReleaseRpm`, so braking to a stop never stalls the engine.
- Shifting (E up, Q down): drive is interrupted for `ShiftTime` (car 0.30 s, bike 0.08 s); upshifts cut combustion. Downshifts are rev-matched (`RevMatchDownshifts`: heel-and-toe in the car, auto-blip on the bike): the throttle is blipped (full until the last 10% of the gap) and the clutch stays out until the engine is within 2% of the new gear's speed, up to `RevMatchMaxTime` (car 0.6 s, bike 0.35 s, estimates). The blip stops at the limiter, so a downshift whose gear speed is above the limiter (money shift) is finished by clutch drag through the tyre and over-revs the engine; if the tyre cannot carry that torque it slides until the engine catches up (bench shows "Wheel skid"). Full brakes on the bike (1.1 g) leave the rear tyre almost unloaded, so downshifts then skid.
- Brakes (Phase 9): demand `brake × MaxForce` (car 16 kN, bike 3.4 kN, about 1.3 g, estimates) split by `FrontFraction` (car 0.70, bike 0.75). Each axle gives at most `μ·N_axle`, with the axle loads from the previous step's deceleration. Above that it locks and slides at `TireSlidingFactor·μ·N_axle`, unless ABS holds it at peak. From 100 km/h the hatchback stops in 39.7 m with ABS (ideal v²/2μg = 39.3 m), 52.5 m with locked wheels and 56 m wet. A locked driven wheel does not stall the engine through the clutch (not modelled).
- Run recorder (`RunRecorder`): samples time, distance, speed, rpm, gear, manifold pressure and slip at an interval. Timing values (time at distance, speed at distance, time at speed) are interpolated linearly between samples.
- Test vehicles (fictional estimates): a 1250 kg front-drive hatchback and a 265 kg (with rider) supersport bike. Their figures are in [VehicleRuns.md](VehicleRuns.md). The Stock 2.0 hatchback does 0-100 km/h in 9.6 s. The Supersport 600 bike does it in 4.3 s, with a 12.1 s quarter mile. Adding the slip curve slowed the car launches by 0.1-0.4 s, because launch wheelspin now slides at lower friction.
- Rider throttle control (motorcycles, 2026-12-16): while the drive is past what the bike can use (the wheelie cap, wheelspin past the tyre's peak slip, or the automatic clutch held at its grip cap) and the engine is still revving up or the clutch is all the way out and still slipping, the rider and the bike's traction and wheelie control take back throttle at `RIDER_CUT_RATE` (8 /s) up to `RIDER_MAX_CUT` (0.95), and give it back at `RIDER_RECOVER_RATE` (4 /s), all estimates; `VehicleState.RiderThrottleCut` holds it. Without it the clutch slipped at the grip cap while nothing took the throttle back, so a 200 hp bike sat near 10,000 RPM while crawling to 65 km/h in 1st. Now the liter bikes peak at about 7,400 RPM pulling away and hook up at about 20 km/h, 0.7 s after the clutch starts to bite; their quarter miles dropped by about 0.2 s and the 600's rose by 0.13 s. Cars have no such control.
- Limitations: single driven-tyre slip state (no separate front/rear wheel speeds, no tyre temperature or load sensitivity), no stoppie limit on the bike, no rollback, and no rider or driver model beyond the wheelie cap and the bike's throttle control. Shift strategy is the player's (the docs script shifts 200 RPM below the limiter).

## Clutch pedal, clutch heat and gearing (Phase 8)

- Pedal: with `VehicleInput.ClutchPedal` set, engagement is `1 − pedal`; the automatic engagement is used only when it is nil. Dumping the pedal at idle in 2nd stalls the stock engine. In 1st the 300 N·m clutch drags it down to about 190 rpm, and the idle controller then crawls the car away; the minimum firing speed (150 rpm, estimate) is set for cranking, so this crawl is a known optimism.
- Clutch heat: slip power `P = |T_c·(ω_e − ω_in)|` while the clutch is the limit; `C·dT/dt = P − h·(T − 25 °C)`. Car: C = 1400 J/K, h = 10 W/K, fade 250→400 °C. Bike (wet): C = 800 J/K, h = 30 W/K, fade 180→300 °C. Capacity is multiplied by the fade factor, which falls linearly to 0.6. All values are estimates.
- A stock automatic launch in the hatchback puts about 4.4 kJ into the clutch (about 3 K). A clutch driven into the fade range takes minutes to recover (time constant C/h: car 140 s, bike 27 s).
- Gearing: overall ratio `G = gear × final drive`; at a given rpm, road speed `v = ω/G·r`; after an upshift at rpm₁, the engine is at `rpm₁·r₂/r₁`. The bench shows each gear's speed at the limiter.
- Options (estimates): car stock 6-speed, close-ratio 6-speed and long 5-speed, with final drives 3.55 to 4.77. Bike stock and race close-ratio 6-speed, with sprockets 17/43 to 15/46 behind a 1.95 primary. With the stock engine, a 4.77 final drive beats the 4.10 to 100 km/h and loses top-gear speed.

## Drag racing (Phase 10)

`DragRace.Run(entrants)` simulates each lane with `VehicleSimulator` at 1/240 s.

- Before green: start, 3 s idle, pedal in, 1st gear, then 2.5 s on launch control. Launch control is a spark cut above the launch rpm, with full throttle, so a turbo builds what boost it can with no load.
- At green: the pedal comes out linearly over 0.2 s, full throttle, upshift when the rpm reaches the shift rpm (`GetAutoShiftDirection`).
- Launch rpm is clamped to [idle + 300, limit − 100] and shift rpm to [launch, limit].
- Timing: the vehicle leaves the stage beam after 11.5 in (0.292 m) of rollout, and ET is measured from there. The win is decided by time from green to the finish line. Every crossing is interpolated between 1/240 s steps.
- A lane is DNF if the build cannot be assembled, the gearing is invalid, the engine fails, it stalls, or it runs out of time (40 s).
- Default entrants launch at 60% of the rev limit and shift 200 rpm below it. Quarter-mile ETs:

  | Build | ET | Trap | 60 ft | Wheelspin |
  | --- | --- | --- | --- | --- |
  | Stock hatchback | 16.55 s | 137 km/h | 2.66 s | 3.6 s |
  | Turbo hatchback | 15.53 s | 154 km/h | 2.97 s | 4.0 s |
  | Supersport bike | 11.60 s | 198 km/h | 2.07 s | 3.4 s |

  The front-drive car spins its tyres through most of 1st at the default launch rpm, so launch rpm is a real tuning choice.

## Vehicle construction (Phase 11)

`VehicleBuild.Build(vehicleAssembly, engineAssembly)` turns a chassis, tyres, suspension, aero kit, gearset and final drive into a `VehicleConfiguration`. All part numbers are fictional estimates in `Vehicle/VehiclePartConfig`.

- Engine mass = block + crank + head + flywheel + cylinders × (piston + rod) + turbo, from the engine catalogue, plus the chassis ancillary mass (estimate: 45 kg car, 12 kg bike). Stock car engine 126 kg, bike engine 47 kg.
- Total mass = chassis + engine (with ancillaries) + driver + tyres + suspension + aero.
- Static rear fraction = Σ(mᵢ · rᵢ) / Σmᵢ over chassis, engine, driver, tyres, suspension and aero positions (estimates). Suspension changes CG height (lowered −0.03 m, drag +0.02 m), which scales weight transfer `ΔF = m·a·h/L`.
- Tyres set μ, slip peak, sliding factor and rolling resistance. Aero adds front/rear lift area (negative = downforce) and drag area.
- Fit checks: unknown or wrong-category part, part for the other vehicle kind, engine head interface not in the chassis mounts, engine heavier than the chassis limit, unknown or invalid gearing (CannotAssemble). Rear downforce on a front-drive car is PoorPerformance; a raised drag setup on a front-drive car is an informational note.

| Build (Stock engine unless noted) | Mass | Rear share |
| --- | --- | --- |
| Hatchback | 1201 kg | 0.403 |
| Coupe (rear drive) | 1189 kg | 0.496 |
| Supersport + Bike engine | 257 kg | 0.508 |

## Motorsport (Phase 13)

Circuits are a centreline of straights and arcs. Each step the vehicle gets the radius under it.

- Lateral demand F_y = m v² / R. Grip usage u = F_y / (μ · surface · (N_front + N_rear)); axle loads include aero lift, so downforce adds grip at speed.
- Friction circle: drive and brake grip are scaled by sqrt(1 − u²). Past u = 1 the tyres scrub speed with 0.3 × (F_y − grip) (estimate).
- Corner limit v_c = sqrt(μ m g / (m/R + μ · ½ρ · (LiftAreaFront + LiftAreaRear))) (lift areas negative = downforce).
- Driver (calibration/estimates): 97% of v_c in corners, braking planned at 80% of μg, 0.25 s lookahead, throttle 0.5 and brake 0.35 per m/s of speed error, downshift below 60% of the shift rpm.
- Roll race: hold the roll speed 3 s, green gear = lowest with rpm < shift − 500. Top speed: settled when < 0.05 m/s gained in 5 s.

Measured (default entrants, dry):

| Build | Club circuit best lap (2 laps) | Roll 60 mph, 1/2 mile | Top speed (limit) |
| --- | --- | --- | --- |
| Stock hatchback | 84.2 s | 20.55 s | 206 km/h (drag, 5th) |
| Turbo coupe | 77.5 s | 18.70 s | 239 km/h (drag, 6th) |
| Supersport bike | 68.7 s | 15.50 s | 251 km/h (drag, 5th) |

## ECU, spark and knock (Phase 5)

Load is manifold pressure / ambient pressure (1 = wide open throttle at sea level, above 1 = boost). Maps are 2D tables on a 500 rpm x load grid, read with bilinear interpolation and clamped at the edges.

- MBT advance: `θ_MBT = 14 + 2.0·N/1000 + 14·(1 − load)`, capped at 42° BTDC (all estimates). The burn takes roughly fixed time, so it needs more crank angle at speed and in a thin charge.
- Spark loss: indicated work × `1 − 0.0004·(θ − θ_MBT)²`, not below 0.5 (estimate: 10° off MBT costs about 4%).
- Knock-limited advance, linear around 3000 rpm, load 1, CR 10, 91 AKI, λ 1, 25 °C intake, 86 mm bore where it is 24° (all estimates): +1.5° per AKI point, −3.5° per CR point, +2.5° per 1000 rpm, +30° per unit of load below 1 (boost removes it at the same rate), +20° per unit of λ below 1, −1.0° per 10 K intake temperature, +0.4° per mm of bore below 86 mm.
- Base spark map = min(MBT, knock limit − 2°) + tune spark offset. Knock control retards anything past the knock limit back to it (reported as knock retard); with it off the engine fires past the limit and reports knock intensity (degrees past the limit).
- Lambda map: 1.00 up to load 0.7 (cruise, catalyst), blending linearly to the tune's full-load lambda at load 1, then 0.06 richer per unit of boost, not below 0.72 (estimates).
- Overrun fuel cut: no fuel with the pedal at or below 1% above idle + 800 rpm; fuel returns 300 rpm lower or on any throttle.
- Fuel grades (AKI): 87, 89, 91 (stock), 93, 100. Same AFR, heating value and density for all; only knock resistance differs (simplification).

What it does to the presets (generated dyno, stock tune otherwise): the CR 11.5 Track build is knock-limited below about 5000 rpm on 91 and loses about 1.6 hp peak on 87; race fuel adds nothing to the CR 10.5 Stock build because it already runs MBT. Cruise economy improved about 9% because part load now runs λ 1.0 instead of 0.88.

## Temperatures and reliability (Phase 6)

Two lumps per engine, scaled by displacement V (litres). Every coefficient is an estimate.

- Block + coolant: `C_e·dT_c/dt = f_c·P_fuel + (1 − f_o)·P_fric + G_oc·(T_oil − T_c) − (G_rad + G_block)·(T_c − T_amb)`, with C_e = 42 kJ/K per litre, f_c = 0.28, G_block = 10 W/K per litre.
- Oil: `C_o·dT_oil/dt = f_o·P_fric − G_oc·(T_oil − T_c)`, with C_o = 6 kJ/K per litre, f_o = 0.5 and G_oc = 500 W/K per litre.
- P_fuel is the fuel that can burn (fuel flow × LHV × min(λ, 1)); P_fric is friction torque × ω.
- Radiator: `G_rad = G_ref·(v_air/30 m/s)^0.8·(leak + (1 − leak)·opening)`. The thermostat opens from 85 to 95 °C (5% leak when closed). The fan switches on at 100 °C and off at 96 °C, worth 7 m/s of airflow; natural airflow is 1 m/s. G_ref: hatchback 2200 W/K, bike 1300 W/K, no vehicle 900 W/K per litre.
- Intake charge heating: T_intake = T_amb + 0.10·(T_c − T_amb). Cold oil friction: × (1 + 0.6·cold), where cold runs from 1 at ambient to 0 at 90 °C oil.
- Results: the Stock hatchback at full throttle top speed settles at 89 °C coolant and 105 to 130 °C oil. The same engine on a stand at full throttle and 5000 rpm with only the fan overheats within a minute and blows its head gasket in a few minutes. Bouncing on the limiter in neutral for 2 minutes reaches 110 °C coolant.
- The Phase 6 intake heating (about 6 K warm) cost about 2.5% in the VehicleRuns acceleration times.

Wear (condition 1 = new, 0 = failed), loss per second:

| Part | Cause | Rate |
| --- | --- | --- |
| Pistons | Knock | 0.002 × intensity^1.5 |
| Rods, valvetrain | Over mechanical max | 3 × (rpm / max − 1)² |
| Rods, crank | Over recommended max | 0.2 × (rpm / recommended − 1)² |
| Pistons, rods | Piston speed over rating | 0.5 × (speed / rating − 1)² |
| Head gasket | Coolant over 115 °C | 0.002 per K |
| Crank bearings | Oil over 150 °C | 0.001 per K |

Examples: 8° of knock holes a Track piston in about 29 s, and 4° in about 110 s. At 40% over mechanical max the valvetrain or a rod lets go in a few seconds. Worn parts cost indicated work (rings up to 20%, gasket and valves up to 10% each). Worn bearings add up to 100% friction.

### Mileage and service wear (2026-12-19)

Normal running wears every part a little per crank turn (Archard-style: wear grows with sliding distance and load). With n = rpm/60 turns per second, speed s = rpm / (0.8 × recommended max), load L = indicated MEP / 1.2 MPa and k = (1 − 0.8) / ServiceLife × SERVICE_PACE × (1 + 2 × cold oil):

| Part | Mechanism | Loss per second (all estimate) |
| --- | --- | --- |
| Pistons | Ring and bore wear | k·n·1.0·(0.1 + 0.9 L)·s |
| Cylinder head | Valve seats, gasket | k·n·0.6·(0.2 + 0.8 L)·s |
| Camshaft | Lobes and followers | k·n·0.7·s² |
| Crankshaft | Main bearings | k·n·0.8·(0.5 L + 0.5 s²) |
| Connecting rods | Fatigue | k·n·0.3·s⁴ |

- `ServiceLife` = 10 million crank turns at the reference duty (estimate, from club race engine rebuild intervals). `SERVICE_PACE` = 1: real race-engine pace, Nikolas's choice; one constant speeds it up for gameplay.
- A rebuild is due when the worst part reaches 0.8 (`REBUILD_DUE`); by then a Stock engine has lost about 12% of peak power on the dyno. Left alone, service wear ends in a failure.
- Hard track driving (Club Circuit, `RaceDriver`): rebuild due after about 2,500 miles for the Stock 2.0, 1,150 for the Track 2.0, 1,550 for the Supersport 600 and 1,950 for the Hyper Sport I4. Bikes rev higher per mile, so they wear faster per mile. A 60 mph cruise wears the rings well over 5 times less per mile than flat out.
- Mileage lives on the saved engine (`EngineRecord`: odometer, crank turns, running time, condition, failure, rebuilds). Runs only ever lower condition. Top-end rebuild = pistons/rings, head, valvetrain; full rebuild = everything; a thrown rod or spun bearing needs a full rebuild. Fitting a different part in a wearing slot makes that part new; a different block is a new engine.

## Turbocharger (Phase 7)

One shaft, speed ω, inertia J (all part values are estimates, see `ComponentConfig` TURBO_*):

- Compressor: work per kg = σ·U² with U = ω·r and σ = 0.7. Pressure ratio is `PR = (1 + η_c·σ·U²/(c_p·T1))^(γ/(γ−1))` and outlet temperature is `T2 = T1·(1 + (PR^((γ−1)/γ) − 1)/η_c)`. η_c falls quadratically from its peak at PeakFlow to a 0.55 floor at ChokeFlow (corrected flow). There is no surge line.
- Intercooler: `T_charge = T2 − ε·(T2 − T_amb)`, pressure loss k·ṁ².
- Exhaust temperature at the turbine: `T3 = T_charge + 0.38·P_fuel/(ṁ_exh·1150)`, capped at 950 °C.
- Turbine: p3 solves the nozzle equation for the exhaust flow through TurbineArea plus the open share of WastegateArea. Turbine power is `η_t·ṁ_turbine·c_p,e·T3·(1 − (p4/p3)^((γ_e−1)/γ_e))`, with γ_e = 1.33 and c_p,e = 1150. p4 is the exhaust system backpressure after the turbine.
- Shaft: `d(½Jω²)/dt = P_turbine − P_compressor − b·ω²`, capped at MaxShaftSpeed.
- The engine sees boost pressure upstream of the throttle and p3 as its exhaust pressure, which sets pumping work and residuals.
- Wastegate: PI on boost (gain 2e-5 /Pa, integral 1.5e-4 /(Pa·s), calibration). Target = ambient + max(BoostTarget × pedal, spring).

Results (Turbo 2.0 preset: CR 9.4 low-compression pistons, small turbo, 0.5 bar): 237 N·m at 3500 rpm and 186 hp at 6500, against 168 N·m for the same engine NA. A tip-in at 4000 rpm overshoots to +0.59 bar and settles in about 1 s. At 1.2 bar the small turbo reaches target by 3500 rpm and fades at the top (hot charge, 2.7 bar before the turbine, near max shaft speed). The large turbo only makes full boost from about 5000 rpm but makes more peak power (274 vs 240 hp at 6500).

## Motorcycle dynamics (2026-12-19)

`Simulation/Dynamics/BikeDynamics` moves a motorcycle on a flat plane at the same fixed step (1/240 s). The engine, clutch and gearbox are `VehicleSimulator`'s; the rear wheel's spin drives them.

- Body: forward and sideways speed, yaw rate; forces from the two tyres, drag and lift.
- Wheels: each spins (implicit in the tyre stiffness); drive through the clutch lock-torque solve, brakes as friction torque, rolling resistance.
- Tyre (`Tyre`): normalized combined slip s; force rises as s(2 - s) to the peak, then falls linearly to the sliding factor. Separate longitudinal and lateral friction, load sensitivity 0.08 (estimate), camber thrust as an equivalent slip (camber stiffness 0.9, estimate), crown radius 0.08 m. Slip angle peaks: front 6 deg, rear 3.5 deg (estimates; a stiffer rear keeps the bike yaw-stable at speed).
- Lean: moments about the contact patch on the tyre crown, `I d2phi/dt2 = m g S - m ay H` with S = (h - c) sin(phi) + hang-off, H = c + (h - c) cos(phi). Hang-off 0.07 m at full lean (estimate). 45 deg needs about 0.98 g, 70 deg about 2.2 g, so 70 deg needs the slick allowance.
- Suspension: fork and shock springs from a 1.9 / 2.0 Hz ride frequency, damping ratio 0.4, travel 0.12 / 0.13 m, anti-pitch 0.3 (estimates). Load transfer is the spring and damper moment plus the anti-pitch share, so the fork dives and the rear squats with a real lag. Wheelies and stoppies rotate about the contact patch once a wheel unloads.
- Rider: lean command rate-limited to 90 deg/s; steer = the steady steer for the asked lean + yaw-rate feedback + slide feedback + a slow trim + a countersteer term (0.06 rad per rad of lean still to come). Lean assist caps the lean at 90% of the grip-limited side force (front and rear each carry their yaw-balance share) and picks the bike up when a tyre passes its peak. With lean assist the rider also never steers the front past 1.1x its peak slip angle, lets the steering trim go while the front slides, rolls the throttle back once the lean needs more than 95% of the side grip left, and has a save (game allowance): past the lean the grip can hold (+3 deg) the bike is eased back instead of tipping in, so an over-fast corner runs wide rather than lowsiding. Below 3 m/s a foot goes down.
- Electronics: cornering ABS per wheel (slip target from the side slip in use; deceleration cap so the rear keeps 90% of what it needs for the turn; rear-lift mitigation), lean-sensitive traction control and wheelie control (cut through `RiderThrottleCut`), slipper clutch (25% of clutch capacity on overrun, estimate: more than the engine's own drag, so off the throttle in gear the revs stay locked to the road and the engine slows the bike, while big downshift spikes still slip) and engine brake control (down to 5% of capacity once the rear is dragged past 4% overrun slip or past its peak grip, so the revs sag gently instead of dropping to idle and grabbing again). Lean assist also squeezes the brake lever more slowly when leaned over.
- Crashes: front tuck (front past 1.6 combined slip for 0.25 s), rear slide-out (0.5 s), falling on the pegs, spinning out (40 deg side slip) = Lowside; throttle chopped during a power slide while leaned over 20 deg = Highside; Looped (wheelie past 75 deg); Endo (stoppie past 50 deg). A crashed state stops stepping.

Checked (tests/BikeDynamicsTests): 600 quarter mile within 5% of the 1D run (12.3 vs 12.1 s), dead straight; 100-0 km/h in about 40 m; steady leans settle within 2.5 deg and their side acceleration matches the lean; countersteer at turn-in; street tyres capped near 50 deg, slicks hold 70 deg at over 2 g; grabbing the front brake mid-corner without ABS lowsides; trail braking with ABS does not; chopping a power slide with aids off highsides, with aids on it does not; runs are deterministic. The liter bikes run the quarter mile about 5% slower than the 1D model because traction control holds the launch.

### Live riding (2026-12-19)

`LiveSession` rides `BikeDynamics` on the track plane. Controls: `Steer` -1..1 asks for that share of the bike's maximum lean (negative = left); the client ramps it while A/D is held (2.5/s, back at 5/s). `Track.Project` finds the nearest centreline point (with the last position as a hint), so progress, laps, 60 ft and finish lines still count by distance along the centreline.

- Surfaces by offset from the centreline: tarmac to Width/2, kerb 1 m (grip 0.9), then grass (grip 0.5, drag 0.04) or gravel on the outside of corners (grip 0.45, drag 0.2) out to RunOff (15 m), then the barrier (estimates). Drag is added to the tyres' rolling resistance (`RoadConditions.SurfaceDrag`). Widths: club 12 m, road course 14 m, oval and top-speed straight 16 m, drag strip 9 m (both lanes, wall 1 m out; the bike starts 2.24 m left, in lane 0).
- Rider aids (picked in the L panel, both on by default, `LiveSettings.SteeringAssist`/`BrakingAssist`): steering assist turns the track's curve 0.45 s ahead into a side acceleration (v^2 / R at the chosen line), adds a damped pull back onto the line (1.4 m/s^2 per m off it, 2.2 per m/s drifting across, at most 4 m/s^2) and leans for that; A/D then move the line across the track at 5 m/s, up to 1 m inside the edge. Braking assist plans corner speeds like `RaceDriver` with 72% of the 1D grip (about what lean assist holds) and brakes (0.4 per m/s over) and cuts the throttle when the bike is faster than that; the player's brake still adds. It plans braking at 5 m/s^2 so it is done mostly upright, reads the plan 0.45 s ahead (as the steering assist leans that early), and holds both curves of a left-right flick (opposite curves with at most 60 m of straight between them) to 85% of the slower curve's speed: braking while leaned unloads the rear just when the flick needs it, and a fast flick runs wide. With both on, full throttle and no hands gets a clean lap on every circuit with the 600 and the CP4, and through fast esses (R140-R500 flicks) within 3 m of the line.
- A lap is invalid after 0.5 s with the bike's centre past the kerb, or after a crash.
- Crash (any BikeDynamics crash, or reaching the barrier, which stops the bike dead): the bike slides at 6 m/s^2 on its side, the engine idles with the clutch in, and after 2 s it is put upright on the centreline where it fell, first gear, clutch coming out as at the start. The clock runs on.
- Snapshots are packed as a flat list (`PACK_LAYOUT`) at 15 Hz. The client compares the server's pose at clock S with its own prediction at S minus the round trip (the server applies controls that much later) and moves a quarter of the gap onto the bike (`Nudge`), or all of it past 8 m or when only one side has crashed (`SetCrashed`).
- Live records moved to `LiveRecords_v2`: times on the 1D model are not comparable.

Checked (tests/LiveTests): aids on, full throttle and no steering laps every circuit cleanly; A/D move the assisted line and the bike settles on it; a centreline lap with corner speeds planned at 75% of the 1D grip stays on the road with no crash, 10% slower than the 1D AI lap (the 1D AI corners on more grip than lean allows); A/D lean and turn the right way; flat out without turning goes off at the first corner into the barrier, then rides away 2 s later; track projection round-trips on every circuit; surfaces by offset; packed snapshots round-trip. A live step costs about 17 us in Lune (4 ms of server time per rider per second).

## Reference engine values

Fictional, not modelled on any real engine. Values marked estimate or calibration are assumptions.

| Parameter | Value | Status |
| --- | --- | --- |
| Cylinders, bore × stroke | 4, 86 × 86 mm | Design brief |
| Displacement | 1998.2 cc | Calculated |
| Con rod length | 145 mm (rod/stroke 1.69) | Estimate |
| Compression ratio | 10.5 | Estimate, typical NA pump gasoline |
| γ (effective) | 1.30 | Estimate |
| k_cycle | 0.75 | Calibration (heat loss, finite burn, real gas) |
| f_λ curve | 0.90 at λ 0.70, 1.00 at 0.88, 0.96 at 1.00, 0.75 at 1.30 | Estimate |
| Gasoline AFR_stoich | 14.7 | Typical literature value, ethanol-free |
| Gasoline LHV | 43.4 MJ/kg | Estimate within the typical 42.5 to 44 MJ/kg range |
| Gasoline density | 745 kg/m³ | Estimate within the typical 720 to 775 kg/m³ range; only used to show fuel economy by volume (L/100 km, mpg) |
| VE curve | 0.78 at 1000, peak 0.95 at 5000 to 5500, 0.84 at 7200 RPM | Calibration, representative shape |
| FMEP a, b, c | 0.6 × Barnes-Moss form (0.97 + 0.15·N/1000 + 0.05·(N/1000)² bar), re-expressed on piston speed for an 86 mm stroke | Calibration; the form is from the Barnes-Moss correlation as commonly quoted (e.g. Heywood, *Internal Combustion Engine Fundamentals*), the 0.6 scale is an estimate for a modern engine |
| Idle / recommended max / rev limit / mechanical max | 800 / 7000 / 7200 / 7800 RPM | Estimates |
| Max mean piston speed | 22 m/s | Estimate |
| Dyno conditions | 101325 Pa, 25 °C, λ and spark from the ECU maps (stock tune: 91 AKI, WOT λ 0.88) | Standard reference + assumed WOT enrichment |
| Inertia: crank / flywheel+clutch / accessories | 0.02 / 0.10 / 0.01 kg·m² | Estimates |
| Reciprocating mass | 0.55 kg per cylinder | Estimate |
| Total inertia at the crank | 0.132 kg·m² | Calculated |
| Throttle bore, closed angle, Cd | 60 mm, 7°, 0.7 | Estimates |
| Closed-throttle leak area | 5 mm² | Calibration (sets overrun vacuum) |
| Idle bypass max area | 50 mm² | Estimate |
| Manifold volume | 3.0 L | Estimate |
| Starter | 40 N·m stall, 400 RPM no-load (at the crank) | Estimates |
| Idle PI gains, base bypass | Kp 0.0005 /RPM, Ki 0.001 /(RPM·s), 0.25 | Calibration |
| Limiter hysteresis, min firing RPM | 100 RPM, 150 RPM | Calibration / estimate |
| ECU sync before first firing | 2 crank revolutions | Estimate |

## Results

See the generated [ReferenceEngineDyno.md](ReferenceEngineDyno.md). Summary at time of writing: 173.6 N·m at 4000 RPM, 102.9 kW (138.0 hp) at 6500 RPM, peak BMEP 10.9 bar. That BMEP is at the low end of what current production NA engines reach, which is consistent with the conservative calibration. The model was not tuned to hit a power number.

Things that look off and deserve calibration attention:

- FMEP reaches 2.8 bar at 7200 RPM. Measured motoring friction for modern engines at that speed is usually lower; the quadratic coefficient is probably too large, which also pulls peak power down to 6500 RPM.
- Torque at 1000 RPM (153 N·m) is close to peak. Real engines usually lose more low-speed VE because of valve overlap and intake tuning; the low end of the VE curve is likely optimistic.

## Calibration knobs, in order of influence

1. VE curve: shape of the torque curve.
2. `k_cycle`: overall level of IMEP.
3. FMEP coefficients: how fast torque falls at high RPM, and where peak power lands.
4. `f_λ` and the commanded λ: mixture trade-off between power and fuel consumption.

## Limitations

- Combustion torque is cycle-averaged. Individual firing pulses, torsional vibration and crank-angle-resolved torque are not modelled; `CrankAngle` is tracked for future animation and sound only. Firing intervals, free shaking and inertia torque are worked out from the crank but do not yet affect traction, wear or stress.
- Only inline and V layouts; no flat (boxer) engines, no balance shafts as parts, no partial counterweighting.
- No manifold or intake wave dynamics beyond plenum filling. Throttle response is instant at the pedal.
- Idle manifold pressure (about 20 kPa) and overrun vacuum (about 6 kPa) are deeper than in typical real engines (about 30 and 20 kPa). Low-load combustion losses beyond residual dilution (slower burn, cycle-to-cycle variation) and real throttle leakage are not modelled.
- The steady-state dyno assumes no throttle restriction. The dynamic model at WOT sits about 1.5% below ambient at 7000 RPM, so it makes slightly less torque than the dyno table.
- For the reference engine, VE is an input curve. Assembled engines derive VE from cam, valves and intake loss with a semi-empirical model; there are no intake runner or exhaust wave tuning effects, and cam timing is a single duration and lobe separation (no separate intake/exhaust events or variable timing).
- Parts are discrete: bore and stroke come from the catalogue, not free machining values.
- Part mass sets vehicle mass and weight distribution (Phase 11), but not engine inertia beyond the rotating parts; suspension is only a CG height change (no springs, dampers or pitch dynamics). Component condition and wear are not used until Phase 6.
- Throttle is represented only as manifold pressure. There is no throttle-body flow model.
- Knock is a linear knock-limit model, not an end-gas chemistry model; it has no cycle-to-cycle spread, so an engine either is past the limit or is not.
- ECU maps are generated, not hand-editable cell by cell; the tune moves the whole spark map and the full-load lambda.
- Thermal state is two lumps (no separate head/block, no coolant boiling or loss, no exhaust gas temperature); ambient is fixed at 25 °C.
- Turbo: no compressor map, surge, turbine map or heat soak of the turbo; exhaust temperature from a fixed energy share; boost does not yet raise piston/rod stress (wear only from knock, rpm and heat).
- Wear is deterministic: abuse plus service wear per crank turn (no random failures, no oil quality or service intervals, no run-in period). Only saved engines keep their mileage; the bench and presets start new every time.
- Friction is one correlation on mean piston speed, not per component.
- The 1D runs (drag, circuits, endurance) still corner as a point mass on a friction circle; only `BikeDynamics` (live riding) has yaw, slip angles, lean and suspension, so the 1D AI corners faster than a live rider can. Lanes do not interact; endurance has no fuel tank or pit stops.
- Bike dynamics are planar: no track banking or bumps, the fork and shock act only in pitch, no frame flex, weave or wobble, no gyroscopic moments (the rider model stands in for them), and the rider is an ideal controller with lean assist.
- Not validated against measured dyno data.

## Tests

`lune run tests/run` runs 306 tests across Units, Interpolation, Geometry, Validation, Performance, Dyno, Intake, Dynamics, Components, Breathing, Assembly, Vehicle, DynoRoom, Ecu, Thermal, Turbo, Drivetrain, Longitudinal, Race, VehicleBuild, Profile, Motorsport and Crank. Crank tests cover the liter bikes making about 200 hp, wave tuning only inside the cam band, firing intervals (flat-plane, crossplane, V-twin, split-pin V4), refused firing orders, free forces and couples by hand, inertia torque, the three liter presets, identical power from either I4 crank with the crossplane revving slower, crank fit refusals, layout validation, the two-revolution ECU sync on starting and that a spark cut keeps sync, liter engines fitting only the superbike frame, bikes hooking up within a second at full throttle without the revs flaring, and engines dropping back to idle without the overrun cut striking twice. Motorsport (Phase 13) tests cover track closure and positions by hand, the corner speed formula with and without downforce, the friction circle and over-limit scrub, the driver's plan against the corner limits and braking, lap times adding up, the flying lap, the club-circuit order, determinism, tyre grip vs lap time, a wet track, refused tracks and laps, endurance fuel scaling and unworn engines, DNF ordering by distance, roll-race gear choice and winner, top speed being drag-limited and lowered by a wing, team points, and request checks and rate limits. Profile (Phase 12) tests cover the sandbox and starter inventories, a new profile, a storage round trip, dropping malformed stored data, refusing newer data, ownership and slot checks on saving, active slots following deletes, entrants built only from saved data (as copies), the race record, request dispatch and rate limiting, challenges (self, duplicates, expiry, rate limit, cap, decline, leaving) and the recent-race list. VehicleBuild (Phase 11) tests cover preset masses and weight distribution, engine mass from parts, every fit refusal, cross-kind engines, part swaps without mutation, suspension and aero effects on axle load, rear-wing flagging on a front-drive car, and rear drive with drag tyres putting turbo power down better. Race (Phase 10) tests cover an ordered timing slip and rollout, determinism and lane independence, the winner and margin, ties, cannot-assemble and invalid-gearing DNFs, timeouts, launch/shift clamping, launch rpm vs wheelspin, short-shifting, telemetry spacing, request round-trip and refusals, and rate limiting. Longitudinal (Phase 9) tests cover slip ratio, the slip curve, launch wheelspin that hooks up again, wet launches, axle loads (transfer, lift, grade), coast-down drag and head wind by hand, grades, ABS vs locked vs wet stopping distances, brake balance, the bike's braking, and the run recorder. Drivetrain (Phase 8) tests cover that every offered gearing validates, validation errors and warnings, gearing copies, the gear chart, final drive trade-off, the auto-upshift rule, pedal pressed, a stalling pedal dump, easing the pedal out and handing back to the automatic clutch, clutch fade, the clutch heat lump's steady state and cool-down, launch heating, and a faded clutch carrying less torque. Turbo (Phase 7) tests cover compressor and turbine relations, the efficiency island, charge heating and intercooling, wastegate effect on turbine inlet pressure, idle with a turbo, spool then wastegate hold, boost target and spring floor, small vs large turbo trade-off, boosted dyno sweeps, fit rules and request sanitizing. Thermal (Phase 6) tests cover warm and cold starts, thermostat and airflow, cold friction, warm-up, cooling toward ambient, charge heating, holding temperature at top speed vs overheating on a stand into a blown gasket, no wear in normal running, every wear cause, worn-part effects, knock holing a piston, over-rev breaking the valvetrain or a rod, a seized engine that cannot be cranked, and the dyno's heat figure. Ecu (Phase 5) tests cover the bilinear table, MBT trends, the cost of firing away from MBT, every knock-limit driver, knock control vs knock, the generated maps, boost enrichment, fuel grade vs compression, tune issues and refusals, tune surviving part swaps, overrun fuel cut and recovery to idle, and tune sanitizing in dyno requests. DynoRoom (Phase 4) tests cover request sanitizing (extra fields dropped, every malformed shape refused with a reason), interpolated band edges, average power as area over width, warning merging and ordering, that a server run equals a direct sweep and power equals torque x angular speed, rate limiting and history cap, cannot-assemble runs and A/B comparison. Vehicle tests cover the bike engine build, runner tuning, gear ratios and road speed, shifting, combustion cut during shifts, no creep or stall at idle in gear, launch slip then lock, pulling away locks soon and the RPM then climbs with road speed (bike and hatchback, part and full throttle), no part-throttle wheelspin from the automatic clutch, the automatic gearbox shifting up through the gears without hitting the limiter and back down to 1st when braking, short-shifting at light throttle, the Manual gearbox needing the pedal to shift and stalling with the pedal up, grip and wheelie limits, weight transfer, engine braking, braking to a stop, drag-limited top speed and frame-rate independence. Phase 3 tests cover registry integrity and immutability, every cannot-assemble case, hand-calculated compression ratio and rod-load limits, outcome grading, part replacement without mutation, the trade-offs (light flywheel revs faster with the same peak power, race cam trades low end for top end, stroker adds displacement and torque, freer exhaust lowers pumping loss and adds power), and that every preset starts and idles at its target. Phase 2 tests cover torque/inertia acceleration, inertia effects, load, starting, cranking without ignition, shutdown, stall under load, idle control under load, the rev limiter, drivetrain over-rev, engine braking, time-step convergence, frame-rate independence, determinism and finiteness through a full drive cycle.
