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

- Idle: PI controller on the idle air bypass, target `Limits.IdleRpm`, with anti-windup; the integrator only runs while the engine fires.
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

## Supersport 600 (motorcycle engine)

Fictional 599 cc inline-four built from its own parts family: 66 × 43.8 mm, 88 mm rods (rod/stroke 2.0), CR 13.1, 16 valves with 27 mm intake valves, a 245/108 cam, four 40 mm throttle bodies (treated as one 80 mm throttle of the same area), 0.16 m runners, 4-2-1 exhaust, rev limit 15,500 and mechanical max 16,500 (crank). All part values are estimates. Results are in [PresetBuilds.md](PresetBuilds.md): 54 N·m at 8000 RPM and 98 hp at the 15,500 RPM limit. That is below what current 600 cc supersport engines are generally quoted at, so it is a calibration gap rather than a target. The likely causes are the friction correlation (fitted on car engines, so about 3.2 bar FMEP at 15,500 RPM) and the breathing band being too wide. The model was not tuned to close the gap.

Intake runner length: `N_peak = 4800·exp((duration − 220)/70)·(0.40/L_runner)^0.5`. Simple wave theory gives tuned RPM ∝ 1/L; half of that exponent is credited to runners and the rest is left to the cam (calibration).

## Drivetrain and vehicle (first slice of Phases 8-9)

`VehicleSimulator.Step(vehicle, engine, state, input, dt)` runs the engine, clutch, gearbox and a point-mass vehicle at the same 1/240 s fixed step.

- Overall ratio `G = gear ratio × final drive`. Road speed at engine speed: `v = ω_e / G · r`.
- Vehicle: `m_eff·dv/dt = T_c·G·η/r − ½ρC_dA·v² − C_rr·m·g − F_brake`, with `m_eff = m + I_wheels/r²`, ρ = 1.184 kg/m³. No reverse motion.
- Clutch: each step it carries the lock torque that makes engine and gearbox-input speeds equal at the end of the step,
  `T* = ((ω_e − ω_in)/dt + T_e/I_e + T_r/I_v) / (1/I_e + η/I_v)`, with `I_v = m_eff·r²/G²` and `T_r` the road load reflected to the gearbox input. If |T*| is above the capacity, the clutch slips at the capacity.
- Capacity is the smallest of three limits:
  - clutch: `ClutchMaxTorque × engagement`;
  - tyre grip: `μ·N_driven·r/(G·η)`, where `N_rear = m·g·f_rear + m·a·h/L` (longitudinal weight transfer);
  - for motorcycles, the wheelie limit `a ≤ g·(1 − f_rear)·L/h`, which stands in for the rider holding the front down.
- Wheelspin is shown as slip at the grip limit. There is no separate spinning-wheel state and no tyre slip curve.
- Automatic clutch: it bites between `ClutchEngageStartRpm` and `ClutchEngageFullRpm`, which sets the launch RPM. Once locked it stays in until the engine falls below `ClutchReleaseRpm`, so braking to a stop never stalls the engine.
- Shifting (E up, Q down): drive is interrupted for `ShiftTime` (car 0.30 s, bike 0.08 s); upshifts cut combustion. Downshifts are rev-matched (`RevMatchDownshifts`: heel-and-toe in the car, auto-blip on the bike): the throttle is blipped (full until the last 10% of the gap) and the clutch stays out until the engine is within 2% of the new gear's speed, up to `RevMatchMaxTime` (car 0.6 s, bike 0.35 s, estimates). The blip stops at the limiter, so a downshift whose gear speed is above the limiter (money shift) is finished by clutch drag through the tyre and over-revs the engine; if the tyre cannot carry that torque it slides until the engine catches up (bench shows "Wheel skid"). Full brakes on the bike (1.1 g) leave the rear tyre almost unloaded, so downshifts then skid.
- Brakes: `F_brake = brake × μ·m·g`.
- Test vehicles (fictional estimates): a 1250 kg front-drive hatchback and a 265 kg (with rider) supersport bike. Their figures are in [VehicleRuns.md](VehicleRuns.md). The Stock 2.0 hatchback does 0-100 km/h in 9.2 s. The Supersport 600 bike does it in 4.2 s, with a 12.0 s quarter mile.
- Limitations: no clutch pedal (automatic only), no tyre slip curve or wheel state, no gradients or wind, no aerodynamic lift or downforce, and no rider or driver model beyond the wheelie cap. Shift strategy is the player's (the docs script shifts 200 RPM below the limiter).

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

- Combustion torque is cycle-averaged. Individual firing pulses, torsional vibration and crank-angle-resolved torque are not modelled; `CrankAngle` is tracked for future animation and sound only.
- No manifold or intake wave dynamics beyond plenum filling. Throttle response is instant at the pedal.
- Idle manifold pressure (about 20 kPa) and overrun vacuum (about 6 kPa) are deeper than in typical real engines (about 30 and 20 kPa). Low-load combustion losses beyond residual dilution (slower burn, cycle-to-cycle variation) and real throttle leakage are not modelled.
- The steady-state dyno assumes no throttle restriction. The dynamic model at WOT sits about 1.5% below ambient at 7000 RPM, so it makes slightly less torque than the dyno table.
- For the reference engine, VE is an input curve. Assembled engines derive VE from cam, valves and intake loss with a semi-empirical model; there are no intake runner or exhaust wave tuning effects, and cam timing is a single duration and lobe separation (no separate intake/exhaust events or variable timing).
- Parts are discrete: bore and stroke come from the catalogue, not free machining values.
- Part mass is recorded but not used until the vehicle phases. Component condition and wear are not used until Phase 6.
- Throttle is represented only as manifold pressure. There is no throttle-body flow model.
- Knock is a linear knock-limit model, not an end-gas chemistry model; it has no cycle-to-cycle spread, so an engine either is past the limit or is not.
- ECU maps are generated, not hand-editable cell by cell; the tune moves the whole spark map and the full-load lambda.
- Thermal state is two lumps (no separate head/block, no coolant boiling or loss, no exhaust gas temperature); ambient is fixed at 25 °C.
- Wear is deterministic and only from abuse; no normal service wear, no random failures.
- Friction is one correlation on mean piston speed, not per component.
- Not validated against measured dyno data.

## Tests

`lune run tests/run` runs 187 tests across Units, Interpolation, Geometry, Validation, Performance, Dyno, Intake, Dynamics, Components, Breathing, Assembly, Vehicle, DynoRoom, Ecu and Thermal. Thermal (Phase 6) tests cover warm and cold starts, thermostat and airflow, cold friction, warm-up, cooling toward ambient, charge heating, holding temperature at top speed vs overheating on a stand into a blown gasket, no wear in normal running, every wear cause, worn-part effects, knock holing a piston, over-rev breaking the valvetrain or a rod, a seized engine that cannot be cranked, and the dyno's heat figure. Ecu (Phase 5) tests cover the bilinear table, MBT trends, the cost of firing away from MBT, every knock-limit driver, knock control vs knock, the generated maps, boost enrichment, fuel grade vs compression, tune issues and refusals, tune surviving part swaps, overrun fuel cut and recovery to idle, and tune sanitizing in dyno requests. DynoRoom (Phase 4) tests cover request sanitizing (extra fields dropped, every malformed shape refused with a reason), interpolated band edges, average power as area over width, warning merging and ordering, that a server run equals a direct sweep and power equals torque x angular speed, rate limiting and history cap, cannot-assemble runs and A/B comparison. Vehicle tests cover the bike engine build, runner tuning, gear ratios and road speed, shifting, combustion cut during shifts, no creep or stall at idle in gear, launch slip then lock, grip and wheelie limits, weight transfer, engine braking, braking to a stop, drag-limited top speed and frame-rate independence. Phase 3 tests cover registry integrity and immutability, every cannot-assemble case, hand-calculated compression ratio and rod-load limits, outcome grading, part replacement without mutation, the trade-offs (light flywheel revs faster with the same peak power, race cam trades low end for top end, stroker adds displacement and torque, freer exhaust lowers pumping loss and adds power), and that every preset starts and idles at its target. Phase 2 tests cover torque/inertia acceleration, inertia effects, load, starting, cranking without ignition, shutdown, stall under load, idle control under load, the rev limiter, drivetrain over-rev, engine braking, time-step convergence, frame-rate independence, determinism and finiteness through a full drive cycle.
