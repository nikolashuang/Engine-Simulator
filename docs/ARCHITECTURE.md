# Architecture

## Layout

```
src/shared/                          -> ReplicatedStorage.Shared (Rojo)
  Utilities/
    Units.luau                       unit conversions, presentation only
    Interpolation.luau               clamped piecewise-linear curves (VE, lambda; later ECU maps)
  Simulation/Engine/                 pure Luau, no Roblox APIs
    EngineTypes.luau                 all engine types
    EngineGeometry.luau              geometry from bore, stroke, rod, CR
    EngineValidation.luau            structured configuration checks
    EnginePerformance.luau           steady-state operating point model
    EngineDyno.luau                  steady-state RPM sweep, peaks, warnings
    EngineIntake.luau                throttle flow and manifold filling
    EngineSimulator.luau             fixed-step dynamic engine: Step / Advance
    EngineBreathing.luau             VE and exhaust backpressure curves from cam, head, intake, exhaust
    EngineAssembly.luau              parts -> EngineConfiguration, graded assembly checks
  Simulation/Vehicle/                pure Luau; drives an engine only through EngineInput.LoadTorque
    VehicleTypes.luau                vehicle, drivetrain, input and state types
    VehicleSimulator.luau            clutch, gearbox, point-mass vehicle: Step / Advance / Shift
  Simulation/Dyno/                   pure Luau; the dyno room's logic, run on the server
    DynoTypes.luau                   DynoRequest, DynoRun, bands, comparison, report warnings
    DynoRequest.luau                 checks and cleans a request from a client (shapes and ranges only)
    DynoReport.luau                  run report: power/torque bands, average power in band, merged warnings, A/B comparison
    DynoSession.luau                 one player's dyno: rate limit, build, sweep, last 8 runs
  Components/                        pure data + read-only index
    ComponentTypes.luau              part definition types, player-owned instance type
    ComponentConfig.luau             fictional parts catalogue (permanent ids)
    ComponentRegistry.luau           frozen index: Get, GetCategory, typed getters
  Engine/
    FuelConfig.luau                  fuel data
    ReferenceEngineConfig.luau       fictional 2.0 L I4 reference engine (typed-in)
    AssemblyConfig.luau              shared calibration for assembled engines, preset builds (incl. Supersport 600)
  Vehicle/
    VehicleConfig.luau               fictional test vehicles: Hatchback (car), Supersport (motorcycle)
src/server/                          -> ServerScriptService
  main.server.luau                   entry point, starts services
  Services/DynoService               Remotes.RunDyno (RemoteFunction): one DynoSession per player
src/client/
  main.client.luau                   entry point, wires controllers
  Controllers/EngineBenchController  in-game engine test bench (client preview)
  Controllers/DynoController         dyno room (G): server runs, history, A/B overlay, figures, warnings
  UI/Widgets                         shared colours, panels, labels, buttons, scaled root
  UI/DynoGraph                       Frame-based torque/power plot
  UI/Tachometer                      analog rpm dial (Frames, 270 degree sweep, red zone from the limiter)
  Audio/EngineAudio                  engine sound: AudioPlayer -> AudioEqualizer -> AudioDeviceOutput
  Audio/EngineSoundConfig            sound profiles (Car, Motorcycle): asset, recorded RPM (calibration)
tests/                               test suites; Lune (`lune run tests/run`) and Studio (ServerStorage.TestEnvironment)
scripts/ReferenceDyno.luau           generates docs/ReferenceEngineDyno.md
scripts/ReferenceRun.luau            generates docs/ReferenceEngineRun.md (dynamic trace)
scripts/PresetBuilds.luau            generates docs/PresetBuilds.md (every preset on the dyno)
scripts/VehicleRuns.luau             generates docs/VehicleRuns.md (0-60, 0-100, quarter mile, top speed)
```

Only modules the current phase needs are created. The engine test bench is a client-side, non-authoritative preview for development; its quick sweep stays as a developer tool. Dyno results players see come from the server-authoritative DynoService.

Dyno room flow: `DynoController` sends `{Name, Parts, Settings}` with `Remotes.RunDyno:InvokeServer` -> `DynoService` -> `DynoSession.Run`: `DynoRequest.Sanitize` (drops anything else) -> `EngineAssembly.Build` -> `EngineDyno.RunSweep` -> `DynoReport.Create` -> `{Ok, Run?, Error?}`.

## Data flow

```
EngineAssembly {Name, Parts (ids), Settings} ──> EngineAssembly.Build(assembly, registry?)
        ├─ ComponentRegistry: resolve ids, check fit (interfaces, bore range, stroke, rods, valve lift, deck)
        ├─ derive: bore, stroke, clearance volume -> CR, inertia, friction, limits
        ├─ EngineBreathing.Derive -> VE curve + exhaust backpressure curve
        └─ EngineValidation on the result ──> AssemblyResult {Outcome, Issues, Derived, Config?}
                                                                         │
EngineConfiguration ──> EngineValidation.Validate ──> ValidationResult
        │
        ├──> EngineGeometry (displacement, clearance, piston speed)
        │
OperatingPoint ──> EnginePerformance.Evaluate(config, point) ──> PerformanceResult
                          ▲
EngineDyno.RunSweep ──────┤ (one OperatingPoint per RPM step) ──> DynoResult
                          │
EngineInput ──> EngineSimulator.Step(config, state, input, dt)
                  ├─ EngineIntake: throttle + idle valve -> manifold pressure
                  ├─ EnginePerformance.Evaluate at (state RPM, manifold pressure)
                  └─ I·dω/dt = T_comb + T_starter − T_loss − T_load  -> EngineState
```

- `EngineInput`: what outside systems request each step: throttle, ignition, starter, load torque. The engine never knows whether the load comes from a dyno, a car or a motorcycle.
- `EngineState`: what the engine is doing. Created by `EngineSimulator.NewState` and only mutated by `EngineSimulator.Step`; other systems read it.

- `EngineConfiguration`: what the engine is. Immutable after creation. SI units.
- `OperatingPoint`: what is being asked (RPM, manifold pressure, ambient pressure, intake temperature, lambda).
- `PerformanceResult`: everything the model computed at that point (airflow, fuel flow, MEPs, torque, power, efficiency).
- `EngineAssembly`: what a player builds: one component id per slot plus settings (idle, rev limit). `Build` never mutates it; `ReplacePart` and `WithSettings` return new tables.
- `AssemblyResult`: `Outcome` (`CannotAssemble` > `Unreliable` > `PoorPerformance` > `Compatible`, worst issue wins), issues with `Code`, `Outcome`, `Field`, `Message`, `Suggestion`, the derived numbers, and the `EngineConfiguration` unless it cannot be assembled.
- Component definitions vs instances: a definition (`ComponentConfig`) is what a catalogue part is and is frozen; a `ComponentInstance` (`InstanceId`, `DefinitionId`, `OwnerId`, `Condition`) is what a player owns. Instances are only a type for now; inventories and wear arrive with the server services and Phase 6.
- `ValidationResult`: `IsValid` plus a list of issues with `Code`, `Severity` (`Error` / `Warning` / `Info`), `Field`, `Message`, optional `Suggestion`. Error means cannot be built or simulated; Warning means it runs but is outside comfortable limits. UI, server validation and tests all use the same function.

## Why this scales to cars and motorcycles

The engine's only output is crankshaft torque at an operating point. In Phase 2 the only coupling to the outside world will be an external load torque passed into `EngineSimulator.Step(state, input, dt)`. A car drivetrain (clutch, gearbox, final drive, differential) and a motorcycle drivetrain (primary drive, gearbox, sprockets, chain) both reduce to reflecting wheel load back to the crank and receiving crank torque, so neither puts any code in the engine modules. A 600 cc high-revving bike engine and a 2.0 L car engine differ only in configuration data.

Other layouts remain possible: `Layout` is a string union, cylinder count is a parameter, and the averaged model does not depend on firing order. Firing order and crank phasing are intentionally absent until per-cylinder events exist.

## Adding a part

1. Add an entry to `src/shared/Components/ComponentConfig.luau` with a new, permanent id (`CATEGORY_DETAIL`). Never rename or reuse an id.
2. Fill every field of its category type in SI units. Every number is an estimate unless it comes from a cited source.
3. Run `lune run tests/run`; ComponentTests check ids, categories and that numbers are finite and positive.
4. Try it in a build with `EngineAssembly.Build` (or the bench build picker) and read the issues.

## Creating another engine

1. Copy `Inline4_2000` in `src/shared/Engine/ReferenceEngineConfig.luau` (or make a new `XConfig` module) and change the fields. Lengths are meters: use `Units.MillimetersToMeters` if you think in mm.
2. Give it its own VE curve covering at least idle to the rev limit. Its shape is the main calibration input.
3. Run `EngineValidation.Validate(config)` and fix every Error. Read the Warnings.
4. Run `EngineDyno.RunSweep(config)` and look at the rows, not only the peaks.

## Decisions

| Date | Decision | Why |
| --- | --- | --- |
| 2026-12-15 | Repo `Engine-Simulator`, Rojo 7.7.1 + Aftman, same mapping as other repos | Consistency with Nikolas's projects |
| 2026-12-15 | `--!strict` and explicit types, otherwise Nikolas's naming and formatting | Design doc requires strict typing; types catch unit and nil errors in physics code |
| 2026-12-15 | PascalCase functions (`Step`, not `step`) | Matches existing repos |
| 2026-12-15 | Relative string requires inside pure simulation modules | Same files run in Studio and in Lune for headless tests |
| 2026-12-15 | Lune + small in-repo runner for tests, no framework | No external dependencies |
| 2026-12-15 | Indicated-work MEP model with explicit friction and pumping losses | Torque never divides by ω; P is always T·ω; losses are not double counted |
| 2026-12-15 | Compression ratio is an input; clearance volume is derived; crank radius = stroke / 2 | Prevents contradictory inputs. In Phase 3 component volumes will set clearance and CR becomes derived |
| 2026-12-15 | Airflow, fuel, combustion and friction live in `EnginePerformance` for now | Each is a few lines; split into modules when Phase 2+ grows them |
| 2026-12-15 | Engine definition fields are PascalCase data (like `HeroConfig`); UPPER_SNAKE only for module constants | Matches existing config conventions |
| 2026-12-15 | Rojo project maps `src/server` and `src/client` directly to their services, entry scripts `main.server.luau` / `main.client.luau` | Matches Overtake, Godspire, Journey-Afar |
| 2026-12-15 | Dynamic engine is functional (`Step(config, state, input, dt)` mutating a state table), not a metatable class | Same step function serves the server race sim, the dyno and client previews; state is plain data that can be copied and compared |
| 2026-12-15 | Fixed step 1/240 s; `Advance` accumulates frame time | Convergence test: 1/240 s within 0.01% of 1/2000 s for a free rev |
| 2026-12-15 | Manifold pressure integrated implicitly (bisection) | Explicit update lagged by ~4 steps and was 4% off at 1/240 s |
| 2026-12-15 | Residual gas fraction reduces part-load charge | Physically grounded; without it idle needed an unrealistic 15 kPa manifold |
| 2026-12-15 | Engine test bench runs the simulation on the client | Development preview only. The design allows client previews; competitive results will be server-authoritative |
| 2026-12-15 | Tests also run in Studio via a dev-only `ServerStorage.TestEnvironment` Rojo mount | Same suites in both runtimes; proves the relative requires work in Roblox |
| 2026-12-15 | Bench keys bound with ContextActionService at high priority and sunk | Keeps W/S from walking the character without depending on PlayerModule |
| 2026-12-15 | Idle PI control and rev limiter hysteresis live in `Control` on the engine config for now | Phase 5 moves them (and the rev limit) into separate ECU settings |
| 2026-12-15 | Assembly produces an ordinary `EngineConfiguration`; performance, dyno and simulator are unchanged | One model for typed-in and assembled engines; the hand-written reference engine stays as a regression anchor |
| 2026-12-15 | Compression ratio is derived for assembled engines (chamber + gasket + deck + crown volumes) | Replaces "CR is an input" for assemblies, as planned; the reference config keeps CR as an input |
| 2026-12-15 | VE curve derived from cam timing, valve area (Taylor Mach index), lift and intake loss | Parts change the torque curve shape through mechanisms, not stat bonuses. Model is semi-empirical; constants are labelled calibration |
| 2026-12-15 | Optional `ExhaustBackpressure` curve on `EngineConfiguration`, used for residuals and pumping | Lets exhaust parts matter through pumping work and residual gas; nil keeps the reference engine identical |
| 2026-12-15 | Non-part calibration (fuel, combustion baseline, friction baseline, starter, idle control) shared with the reference engine via `AssemblyConfig.BaseModels` | Assembled and reference engines stay comparable; no duplicated numbers |
| 2026-12-15 | Stock parts reproduce the reference geometry (1998 cc, CR 10.5) but not its torque curve | VE is derived, not copied; the stock build is not tuned to match the reference figures |
| 2026-12-15 | Mechanical max RPM = weakest of crank, flywheel, valve float and rod tensile load; recommended = 92% of that | Each limit comes from a part; issues name the part that sets it |
| 2026-12-15 | Registry is built by a function from any list (`ComponentRegistry.Build`) and frozen | Tests can add edge-case parts without touching the catalogue; nothing at runtime can change a part |
| 2026-12-15 | Settings (idle, rev limit) are part of the assembly until Phase 5 | They change outcomes (rev limit vs part ratings, cam band); they move to ECU settings later |
| 2026-12-15 | Supersport 600 is its own parts family (`I4_66` interface) built with the same assembly code | Proves the engine model is vehicle-independent; bike and car parts cannot be mixed |
| 2026-12-15 | Intake runner length added to breathing: tuned RPM x (0.40 m / L)^0.5 | Without it a short-stroke bike engine breathed best at car RPM; car presets use 0.40 m so their results are unchanged |
| 2026-12-15 | Drivetrain and a minimal longitudinal vehicle pulled forward from Phases 8-9 at Nikolas's request (gears, road speed) | Lets engines be driven in a car and a bike now. Phases 4-7 are not skipped; this is a small first slice of 8-9 |
| 2026-12-15 | Vehicle code lives in `Simulation/Vehicle` and talks to the engine only via `EngineInput.LoadTorque` | Keeps the engine vehicle-independent (non-negotiable) |
| 2026-12-15 | Clutch solved as an implicit lock torque, clamped to the smallest of clutch capacity, tyre grip and (bikes) wheelie limit | Stable at 1/240 s; slip, launch, money-shift over-revs and engine braking all emerge. Wheelspin is slip at the grip limit, not a separate wheel state |
| 2026-12-15 | Automatic clutch (engage window + release RPM) until a clutch control exists | Player asked for gears on E/Q; a clutch key can come later without changing the model |
| 2026-12-15 | Combustion is cut during the shift time | Stands in for a driver lifting or a quickshifter |
| 2026-12-15 | Speed units are a presentation choice (km/h or mph); simulation stays in m/s | SI non-negotiable |
| 2026-12-15 | Bench keys: R starter, S brake, T reset (were S, Space, R) | Nikolas's request |
| 2026-12-15 | Engine sound is one looping recording per vehicle kind, PlaybackSpeed = RPM / RecordedRpm, loudness from manifold pressure and RPM, treble cut off-throttle; built on the Audio API (AudioPlayer/Wire), not Sound | Roblox's current audio API. Sound is client-only presentation and never feeds the simulation. Recorded RPM is tuned by ear; layered multi-RPM samples can replace single loops later |
| 2026-12-15 | Sound assets: free Creator Store audio (car: Roblox Resources "Car-Engine-Loop"; bike: an uploader-made inline-4 loop) | Avoided uploads that are recordings of named real cars or ripped from other games |
| 2026-12-15 | Downshifts stay physical (Nikolas chose this over snapping rpm to road speed): the clutch locks within ~0.1 s on normal downshifts and the wheels can drive the engine past the limiter (money shift, no damage yet); when the drive tyre cannot carry the torque it slides until the engine catches up, shown as "Wheel skid (engine braking)", and the gauge reads to 1.3x mechanical max with an OVER-REV status | Snapping would take speed out of the vehicle in one step, far beyond tyre grip (bike into 1st at 195 km/h: -15 km/h in 1/240 s) |
| 2026-12-15 | Phase 4 dyno room: the client sends only parts and settings through one RemoteFunction (`Remotes.RunDyno`); the server sanitizes, builds, sweeps and returns a plain DynoRun. Logic lives in pure `Simulation/Dyno` modules so Lune tests cover it; `DynoService` only owns sessions and the remote | Server authority over results without making the logic untestable |
| 2026-12-15 | Dyno runs live in memory, 8 per player, 1 s minimum between runs; saving runs waits for Phase 12 persistence. The bench stays as a developer tool next to the dyno room (G toggles) | Open questions from the Phase 4 plan answered with the lowest-commitment option; easy to change |
| 2026-12-15 | Power band and torque band = contiguous RPM range around the peak at or above 90% of it (edges interpolated); "average power in band" = area under the power curve over that band / width | Common dyno-sheet figures that reward a wide band, not just a peak |
| 2026-12-15 | Downshifts are rev-matched (`Drivetrain.RevMatchDownshifts`): the simulator blips the throttle and holds the clutch out until the engine reaches the new gear's speed, so the rpm snaps to road speed on normal downshifts | Nikolas wanted rpm to follow road speed on downshifts; the blip is what real drivers (heel-and-toe) and bike quickshifters do, so it needs no force beyond tyre grip. Can be turned off per vehicle when a manual clutch/throttle model arrives |
| 2026-12-15 | Phase 5 ECU: `EcuConfiguration` (lambda and spark maps on rpm x load, load = manifold / ambient pressure so boost fits the same axis; knock control and overrun cut flags) lives on `EngineConfiguration` and is generated by `EngineEcu.Generate` from an `EcuTune` (fuel grade, spark offset, full-load lambda, knock control, overrun cut) | Maps are data the engine reads; the tune is the player's small set of choices. Generated maps follow the physics (MBT or knock limit minus 2°) instead of hand-typed tables, so every engine gets a sensible base calibration |
| 2026-12-15 | `EcuTune` is an optional field on the assembly (nil = stock tune); idle and rev limit stay in `AssemblySettings` | Moving them would break every saved preset and request for no gain; the ECU reads them from `Limits`. Revisit if Phase 12 saves need it |
| 2026-12-15 | Knock is a linear knock-limited-advance model around a reference point (octane, CR, rpm, load/boost, lambda, intake temperature, bore); spark away from MBT costs torque quadratically; knock control retards to the limit, otherwise knock intensity is reported (damage arrives in Phase 6) | Simple enough to reason about and tune, and it gives real trade-offs: fuel grade vs compression, advance vs safety, rich vs lean. All coefficients are estimates in ENGINE_MODEL.md |
| 2026-12-15 | Launch control waits for drag racing (Phase 10); boost control for forced induction (Phase 7) | Both need hardware or a launch that does not exist yet |
| 2026-12-15 | The dyno room's ECU tune belongs to the player and also drives the bench engine; changing it rebuilds (and resets) the bench engine | One tune, seen the same way in both places; the client still only sends choices, never results |
| 2026-12-15 | Phase 6 thermal: two lumps (block + coolant, oil) per engine, capacities and conductances per litre of displacement; thermostat, fan with hysteresis, radiator conductance ~ air speed^0.8. The radiator belongs to the vehicle (`VehicleConfiguration.RadiatorConductance`, passed through `EngineInput.RadiatorConductance` with `CoolingAirSpeed`); with no vehicle the engine uses a default per-litre radiator | A radiator is sized for the vehicle's power and airflow, not the engine's displacement (the bike makes twice the power per litre); keeping it an input keeps the engine vehicle-independent |
| 2026-12-15 | Engines start warm (90 °C) by default; `EngineSimulator.NewState(config, temperature)` gives a cold start. Coolant heats the intake (10% of coolant over ambient), cold oil adds up to 60% friction | Cold starts would change every existing test and bench run; the option is there for gameplay later. Charge heating makes hot engines lose power and knock margin, as real ones do |
| 2026-12-15 | Reliability is deterministic condition per wearing part (pistons, rods, crank bearings, head gasket, valvetrain) lost at rates set by how far past a limit the engine runs (knock, over-rev, high rpm, piston speed, coolant and oil temperature). No random failures; normal running does not wear parts within a session | Players can learn exactly what breaks engines; randomness can be layered on condition later. Service wear waits for persistence (Phase 12) |
| 2026-12-15 | Failures: holed piston, blown gasket or dropped valve stop combustion; a thrown rod or spun bearing seizes the crank (2000 N·m holding torque), which through the clutch can lock the driven wheel. The bench's T rebuilds the engine | Consequences come from the model, not a "game over" flag |
| 2026-12-15 | The steady-state dyno stays a warm, fresh engine at the stated intake temperature (no wear, no thermal state); it reports the heat the cooling system must remove at peak power | Dyno figures stay comparable between runs; heat load is the number that matters when choosing a radiator |
| 2026-12-15 | Engine loops play on two AudioPlayers that crossfade (equal power, 0.4 s of clip time) over a per-profile loop region instead of `Looping`; per-profile Volume evens out the recordings' loudness (measured RMS car 0.06, bike 0.26) and `MASTER_VOLUME` in EngineAudio scales all engine sound; an optional measured `PitchCurve` per profile cancels pitch drift inside a recording (the bike clip rises about 8% over its length) | The downloaded clips are not cut to loop cleanly (the bike clip has a blip at 7.1 s and a jump at the seam), which was heard as a periodic hiccup; the bike was about 4x louder than the car |

## Next milestone: Phase 7, forced induction

Turbocharger and supercharger parts: compressor map (pressure ratio vs corrected flow, efficiency islands), turbine driven by exhaust energy with spool inertia, wastegate, intercooler effectiveness and charge temperature, boost control in the ECU (target boost map, wastegate duty). The load axis of the ECU maps already reaches 3.0 and the knock model already removes advance under boost, so the ECU needs no new structure. Hotter charge and more fuel will show up in the Phase 6 thermal model and the dyno's heat-to-coolant figure.
