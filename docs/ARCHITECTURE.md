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
    Drivetrain.luau                  gearing validation and copies, gear chart, clutch heat and fade
    RunRecorder.luau                 samples a run; time/speed at distance, time at speed
    VehiclePartTypes.luau            chassis, tyre, suspension, aero part types; vehicle assembly and build result
    VehicleBuild.luau                vehicle parts + engine -> VehicleConfiguration, graded fit checks
  Simulation/Race/                   pure Luau drag racing
    RaceTypes.luau                   entrant, timing slip, telemetry, lane and race results
    DragRace.luau                    standardized launch, fixed-step lanes, timing, winner
    DragRequest.luau                 sanitizes client race requests (builds via DynoRequest)
    DragSession.luau                 per-player rate limit + race
    RaceLobby.luau                   player challenges (drag or a circuit; expiry, limits), recent races kept for spectating
    TrackTypes.luau / Track.luau     track centreline (straights + arcs): build, lap distance, radius, map position
    RaceDriver.luau                  deterministic driver: corner-limited, braking-aware target speed; throttle, brake, gears
    CircuitRace.luau                 laps of a circuit (circuit, endurance, bike road racing), positions, yields between chunks
    RollRace.luau                    rolling start at a set speed, race to a distance
    TopSpeed.luau                    standing start to settled top speed, with what limits it
    TeamStandings.luau               session teams and points by finishing position
    MotorsportRequest.luau           checks motorsport event requests, rate limit
  Simulation/Profile/                pure Luau; saved player data, checked like client input
    ProfileTypes.luau                profile, saved engine/vehicle, race setup, record, public garage
    Inventory.luau                   owned part ids; SANDBOX starter, Missing, Grant, Sanitize
    PlayerProfile.luau               New, Load (checks stored data, versioned), Save/Delete, SetActive, GetEntrant, RecordRace
    ProfileRequest.luau              dispatches one client profile request, rate limit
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
    GearingConfig.luau               gearset and final drive (sprocket) choices per vehicle kind
    VehiclePartConfig.luau           fictional vehicle parts catalogue (permanent ids)
    VehicleAssemblyConfig.luau       preset vehicle builds: Hatchback, Coupe, Supersport
  Race/
    TrackConfig.luau                 fictional tracks: bike circuits (Valley GP, Coastline GP, Harbour Park), Club circuit, Road course, Speed oval, top speed straight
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
src/server/Services/DragService.luau  Remotes.RunDragRace; one DragSession per player
src/client/Controllers/DragController.luau  drag strip UI (H), slip, graph, 3D playback (P)
src/server/Services/ProfileService.luau  DataStore load/save with session lock and autosave; Remotes.Profile
src/server/Services/RaceService.luau  Remotes.RaceLobby / RaceLobbyEvent: challenges, server-run player races, spectating
src/server/Services/MotorsportService.luau  Remotes.RunMotorsport: circuit, endurance, roll and top speed events
src/client/Controllers/MotorsportController.luau  motorsport events (K): setup, results, speed graph, track map replay
src/client/Controllers/ProfileController.luau  my builds and multiplayer (M): save/load/race slots, players, challenges, watch
src/client/Controllers/GarageController.luau  garage (V): pick chassis, tyres, suspension, aero, gearing; shows the graded build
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

Layouts: `Layout` is `"Inline"` or `"V"` with `BankAngle`; every cylinder has a `CylinderPlacement` (axis angle, pin angle, offset) built from the block and the crank, and `Crank = { Arrangement, FiringOrder }`. `EngineCrank` derives firing intervals, free shaking and reciprocating inertia torque from that geometry. The averaged torque model does not use them, so a crank changes performance only through its own inertia, mass and rpm rating.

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
| 2026-12-15 | Phase 7 turbo: reduced-order single-shaft model (compressor work = sigma·U², PR from tip speed and efficiency, quadratic efficiency island on corrected flow, turbine as a nozzle with the wastegate in parallel, rotor stepped by energy). No compressor map tables, no surge | Gives spool, lag, wastegate control, charge heating, intercooling and exhaust backpressure from a handful of part numbers players can reason about; a measured map would need data we do not have |
| 2026-12-15 | Turbo is an optional part slot (`Parts.Turbo`, nil = NA); `ComponentRegistry.OPTIONAL_CATEGORIES` lists optional slots. The kit includes intercooler and manifold and bolts to a head interface | Existing builds, presets and requests stay valid; one part keeps the choice simple until superchargers or separate intercoolers need their own slots |
| 2026-12-15 | Boost control: `EcuTune.BoostTarget` (Pa gauge, default 0.5 bar, max 2 bar) scaled by pedal; a PI controller drives the wastegate; the wastegate spring sets the minimum boost. Knock limit loses 15° per unit of boost (`KnockModel.PerBoost`, separate from the 30°/unit part-load gain) and the base spark map assumes 25 K of charge heating per unit of boost | With one slope for both, 1.2 bar pushed MBT-limited spark to 9° ATDC, which no real calibration does |
| 2026-12-15 | Boosted dyno sweeps time-march the dynamic engine at each rpm (3 s first point, 1.5 s after, turbo carried between points, coolant held at operating temperature, no wear) and read the settled point; NA sweeps stay algebraic. Both now apply the warm-engine charge heating (`EngineThermal.GetIntakeTemperature` at operating temperature), so dyno and road numbers agree | Boost has no algebraic steady state without solving the turbo balance; marching reuses the exact dynamic model. The NA regression values changed deliberately (-2.4% torque) |
| 2026-12-15 | Engine loops play on two AudioPlayers that crossfade (equal power, 0.4 s of clip time) over a per-profile loop region instead of `Looping`; per-profile Volume evens out the recordings' loudness (measured RMS car 0.06, bike 0.26) and `MASTER_VOLUME` in EngineAudio scales all engine sound; an optional measured `PitchCurve` per profile cancels pitch drift inside a recording (the bike clip rises about 8% over its length) | The downloaded clips are not cut to loop cleanly (the bike clip has a blip at 7.1 s and a jump at the seam), which was heard as a periodic hiccup; the bike was about 4x louder than the car |

| 2026-12-15 | Phase 8 clutch: optional `VehicleInput.ClutchPedal` (0 released to 1 pressed, nil = the existing automatic clutch). The pedal sets engagement directly, so a careless release can stall the engine; releasing the pedal hands back to the automatic clutch without a jolt (a locked clutch above the release rpm stays held) | Players who want to launch by hand can, and nothing changes for players or tests that never touch the pedal |
| 2026-12-15 | Clutch slip heats one lump per clutch (`C·dT/dt = T·Δω − h·(T − T_amb)`, stepped implicitly); friction fades linearly to 60% between two temperatures (car dry clutch 250-400 °C, bike wet clutch 180-300 °C, estimates). Wheelspin and wheelie-limited slip heat the tyre, not the clutch. No clutch wear yet | Repeated high-rpm launches (Phase 10) get a real cost that recovers with time; wear can be added on the same lump |
| 2026-12-15 | Gearing is chosen from per-vehicle options (`Vehicle/GearingConfig`: gearsets and final drives, bike final drives as sprockets x 1.95 primary) and applied with `Drivetrain.WithGearing`, which copies the vehicle; `Drivetrain.Validate` checks gear count (1-7), ratio range (0.4-6), ordering (each gear at least 3% taller) and final drive (1.5-8), and warns on steps over 1.8 | Discrete parts match the engine catalogue and keep saved builds valid; validation already accepts free ratios for when a tunable gearbox part exists |
| 2026-12-15 | Drivetrain efficiency stays one constant per vehicle (not per gear) | Per-gear mesh differences are 1-2% and would add data without changing any decision a player makes; revisit if a direct-drive gearbox part appears |
| 2026-12-15 | Shift behaviour: shift time and rev-match are per vehicle (manual car 0.30 s with heel-and-toe, bike quickshifter 0.08 s with auto-blip). `VehicleSimulator.GetAutoShiftDirection(vehicle, state, upshiftRpm)` is the one automated upshift rule, for drag launches and scripts | Racing needs a deterministic shift strategy the server can run; players still shift by hand on the bench |

| 2026-12-15 | Phase 9 tyre: a stick-slip coupling with a slip-ratio friction curve rather than a driven-wheel speed state integrated from tyre force. While gripping, slip is not resolved; when sliding the wheel turns with the engine | A stiff tyre curve on a light wheel needs much smaller steps than 1/240 s or an implicit wheel solver; the stick-slip form is stable at the fixed step and still gives wheelspin, lost grip while spinning, and hook-up |
| 2026-12-15 | Brakes are per vehicle (`Brakes` = MaxForce, FrontFraction, Abs), split per axle with dynamic loads; a locked axle slides at the sliding friction. Road conditions (grade, head wind, surface friction) are a `VehicleInput.Road` table set by whatever owns the track | Brake balance and ABS become choices with measurable stopping distances; the track decides the road, not the vehicle |
| 2026-12-15 | Aero lift per axle (`LiftAreaFront/Rear`, negative = downforce) changes axle loads only; drag stays `DragArea` | Downforce wings (Phase 11) then change grip and drag through two plain numbers |

| 2026-12-15 | Phase 10 drag race: each lane is simulated independently on the server at the fixed step from a fully specified entrant (build + tune, vehicle, gearing ids, launch and shift rpm). Standardized launch for everyone: launch control (spark cut above launch rpm) for 2.5 s with the pedal in, clutch out over 0.2 s, full throttle, auto-upshift at the shift rpm. Reaction time is zero | Only the builds and the player's launch/shift choices differ, so results compare engineering, not reflexes; a driver model can come with multiplayer racing |
| 2026-12-15 | Timing: ET starts at the stage beam (11.5 in rollout, the usual strip setup) and slips report 60 ft, 330 ft, 1/8 (ET + trap), 1000 ft and 1/4 (ET + trap); the winner is first to the finish line after green. Telemetry for playback is sampled at 20 Hz; timing uses every step | Matches how real slips read, while the race decision uses the full simulated time |
| 2026-12-15 | The client builds the strip and vehicle shapes locally and only replays server telemetry (`DragController.Playback`); nothing in the 3D view feeds back into results | Keeps the server authoritative and the visualisation free to change |
| 2026-12-15 | Any engine may go in either test vehicle for now (superseded in Phase 11) | Chassis compatibility is Phase 11 (vehicle construction) |
| 2026-12-15 | Phase 11: vehicles are built like engines. A `VehicleAssembly` holds part ids (Chassis, Tyres, Suspension, Aero) plus gearset and final drive ids; `VehicleBuild.Build(vehicle, engine)` derives a `VehicleConfiguration` and grades it with the same outcomes as engines (CannotAssemble / Unreliable / PoorPerformance / Compatible) | One pattern for every buildable thing; saved vehicles (Phase 12) are just ids |
| 2026-12-15 | Engine fit is by head interface (the chassis lists the engine mounts it takes) and a maximum engine mass; engine mass is summed from the engine's own part masses (block, crank, head, flywheel, pistons and rods per cylinder, turbo) plus a chassis ancillary mass (estimate) | Mass and weight distribution come from the parts actually fitted, not a stat; a bike engine cannot go in a car chassis and vice versa |
| 2026-12-15 | Static rear weight fraction is the mass-weighted average of chassis, engine, driver, tyres, suspension and aero positions; suspension moves the CG height; tyres set friction, slip peak, sliding factor and rolling resistance; aero adds per-axle lift and drag area | Weight transfer, traction and top speed change through the existing Phase 9 equations, with no new bonuses |
| 2026-12-15 | Race entrants carry a full `VehicleAssembly` instead of a vehicle key; the server rebuilds it. After the launch the clutch pedal stays at 0 (fully out) and the simulator holds the clutch closed while the tyre is sliding | A tyre spin after a shift otherwise let the automatic clutch slip, which hid the wheelspin cost |
| 2026-12-15 | The bench, garage and drag strip lane A share one vehicle assembly; changing the engine preset to the other kind swaps the vehicle to a matching preset | Keeps one source of truth for "my vehicle" on the client until Phase 12 saves it on the server |

| 2026-12-15 | Phase 12 persistence: one DataStore record per player `{Profile, Lock}`; builds are stored as part ids, settings and tune only. Everything loaded goes through `PlayerProfile.Load`, which checks it like a client request and drops what is malformed; data from a newer version is never overwritten. A session lock (server JobId + time, 30 min timeout, taken over after 3 retries) stops two servers overwriting each other; autosave every 60 s, save on leave and on shutdown. Without DataStore (Studio without API access) profiles live in memory and the client says so | Saved data is as untrusted as client input; ids keep saves small and let part definitions change with the catalogue |
| 2026-12-15 | Inventory = owned part ids (a part is a design usable in any number of builds; no per-piece wear carried between sessions). There is no currency yet: `Inventory.SANDBOX = true` gives every player the full catalogue; with it off a new player owns only the Stock, Bike, Hatchback and Supersport parts. Saving and racing check ownership on the server | The economy (prices, earning, unlocks) is a gameplay decision for Nikolas; the ownership checks are in place so it can be added without touching builds |
| 2026-12-15 | Player-versus-player races: a challenge names a player; on accept the server races both players' saved race setups (active engine + vehicle + launch/shift rpm), never anything sent by the clients, records both results and broadcasts a listing. The last 10 races are kept on the server; anyone can fetch one and watch it with the drag strip's playback | Server-authoritative competition with spectating that reuses telemetry; no client can submit a different car for a ranked race |
| 2026-12-15 | Multiplayer garage = viewing another player's saved builds (read-only) through `Remotes.Profile` GetGarage; no shared 3D garage space yet | Gives players each other's setups to compare without new world-building; a physical garage can come later |

| 2026-12-15 | Phase 13 cornering: the vehicle stays a point mass along a track centreline. `VehicleInput.Road.CornerRadius` makes `VehicleSimulator` compute the lateral demand m v²/R against total tyre grip (axle loads, so downforce counts); the friction circle sqrt(1 - u²) scales the grip left for drive and brakes, and past the limit the tyres scrub speed (30% of the excess lateral force, estimate). No yaw, slip angles, load transfer across the car or motorcycle lean | Corner speed, braking zones and aero all matter through one honest equation, without a full 2D vehicle model the rest of the game does not need yet |
| 2026-12-15 | Circuit events use one deterministic `RaceDriver` for everyone: target speed planned from corner limits (97% margin) and braking at 80% of grip, with a 0.25 s lookahead; throttle/brake from the speed error; upshift at the shift rpm, downshift below 60% of it. Lanes are simulated independently (no blocking or slipstream) and ranked by finishing time | Results compare vehicles, not driving skill; interaction between cars needs a 2D model first |
| 2026-12-15 | Tracks are straights and constant-radius arcs, laid out so loops close exactly (four 90 degree corners plus chicanes with zero net heading). Ids are permanent | Simple to validate and draw; the physics only needs length and radius |
| 2026-12-15 | Endurance = a long circuit race with fuel, peak coolant temperature and worst part condition reported; no fuel tank, pit stops or refuelling yet. Long events yield every 10 s of simulated time on the server | Shows the cost of power over distance now; pit strategy needs tank capacities per chassis |
| 2026-12-15 | Roll races hold the roll speed for 3 s, drop to the lowest gear under the shift rpm (minus 500), then full throttle to the distance. Top speed runs stop when speed gains less than 0.05 m/s in 5 s and report whether drag, gearing (limiter) or the 8 km straight limited them | Standard roll-race practice; the limit tells players whether to add power, gear taller or cut drag |
| 2026-12-15 | Teams are per server session (Red, Blue, Green, Gold); player races award 10/6/4/3/2/1 points by finishing position (game design). Player challenges can be a drag race or a race on any circuit; circuit replays open in the motorsport panel | Team competition without new persistence; saving teams can follow with the economy |
| 2026-12-15 | Automatic clutch pulls away on a time ramp (bite at `ClutchEngageStartRpm`, fully in over 0.6 s, eases back near a stall, capped at 95% of tyre grip until it locks) instead of engaging by RPM alone. New state field `ClutchLaunch`. The clutch pedal and the drag/circuit launch path are unchanged | Engaging by RPM alone held the engine at the bite RPM (about 6,900 on the bike) while the vehicle sped up to nearly 60 km/h in 1st, which looked like launch control |
| 2026-12-15 | Bench gearbox modes, cycled with B: Automatic (`VehicleSimulator.GetAutomaticShiftDirection`, shift points rise with throttle, never selects neutral), Sequential (E/Q with the automatic clutch, the old behaviour and the default) and Manual (E/Q only with the pedal at least 80% down, and no automatic clutch, so it can stall). The clutch pedal moved from C to Shift. Races keep their own scripted launch and shifting | Nikolas asked for the choice; the rules live in the shared simulator so they can be tested and reused by a future player UI |

| 2026-12-19 | Engine mileage: every engine wears a little per crank turn in normal running (`EngineWear.GetServiceRates`, more with load, rpm and cold oil), on top of the Phase 6 abuse wear. `EngineState` counts `Revolutions` and `RunTime`. Saved engines carry an `EngineRecord` (odometer, turns, running time, condition, failure, rebuilds); only the server changes it. Player races and live driving with a saved engine (`EngineSlot` in the live start request) start from the record's condition and add the run's miles and wear (`EngineMileage.GetUse/Since/AddUse`; live sessions every 10 s and at the end). Re-saving a slot keeps the engine's record, new part ids in wearing slots are new parts, a different block is a new engine. `RebuildEngine` (TopEnd or Full) is free while `Inventory.SANDBOX` is on. A broken saved engine cannot race until rebuilt. Wear pace is real race-engine life (`SERVICE_PACE = 1`, Nikolas's choice) | Nikolas asked for a real mileage counter, power that fades with miles and engine rebuilds. Wear per crank turn makes bikes and high-rpm driving wear faster without special cases, and keeping the record on the server stops clients resetting their miles |

## Next milestone

Every phase of the master document is in. Candidates, in the order they unblock the most, all for Nikolas to choose: the economy (prices, earning, unlocks, which turns `Inventory.SANDBOX` off), a lateral/yaw vehicle model with lean for motorcycles (replacing the friction-circle point mass), pit stops and fuel tanks for endurance, wheel-to-wheel racing (lanes that interact), and a 3D circuit for playback.
| 2026-12-15 | V layout and crank arrangements: `Layout` "Inline" or "V", `BankAngle`, `Cylinders` (per-cylinder axis, pin angle, offset), `Crank = { Arrangement = "Flatplane" or "Crossplane", FiringOrder }`. Blocks carry the bank angle, banks and cylinder offsets; cranks carry pin angles and firing order. `EngineCrank` derives firing intervals (cam phasing chosen as the most even for the order), free forces/couples after counterweights and inertia torque; `AssemblyDerived` gains `FiringIntervals` and `Balance` | The master document asks for firing order, phase offsets and crank types without power bonuses. Everything follows from geometry; the I4 and CP4 share all parts but the crank and dyno the same |
| 2026-12-15 | The ECU must see `Control.SyncRevolutions` (2) crank turns before the first firing; sync is lost only when the crank stops. `EngineSimulator.SetRunning` puts an engine at speed already in sync. Drag-race starter time 0.6 s -> 1.0 s | Nikolas asked for about half a second more cranking before a start; crank/cam sync is the real reason injection engines do not fire on the first turn |
| 2026-12-15 | Liter bikes: engine presets LiterI4, LiterCP4, LiterV4 and a Superbike vehicle preset (`CHASSIS_SUPERBIKE`, mounts I4_77 and V4_81). The 600 and the liter engines fit only their own frame. Bench presets are a grid; the bench shows firing intervals and shaking | Nikolas asked for a crossplane I4, an I4 and a V4 liter bike |
| 2026-12-15 | Liter bikes brought to about 200 hp at Nikolas's request through part data only: optional `TuningGain` on intakes and exhausts (wave tuning, raises peak VE inside the cam band), low-friction pistons and cams, compact heads, bigger valves, ram-air duct. The drag driver holds its gear while the tyre is sliding | The car-calibrated parts left the bikes at 135 to 150 hp. Each change is a mechanism real superbikes use, with an estimate a builder can see on the part; the 600 is unchanged |
| 2026-12-16 | Motorcycles get a rider throttle control (`VehicleState.RiderThrottleCut`) that rolls the throttle back on a wheelie, wheelspin or a clutch slipping at its grip cap. Idle control integrates only near idle, keeps its learned opening while revved, and has a dashpot coming down | Nikolas: bikes revved very high while the speed was still climbing, and the revs hiccuped before idling. Both were model faults (nothing took the throttle back while the clutch slipped; the idle integrator stored opening at high RPM), so no wheel friction was added |
| 2026-12-19 | Own deterministic planar motorcycle dynamics (`Simulation/Dynamics`), not Roblox constraints; the 1D `VehicleSimulator` stays for AI lanes, drag, rolling runs and top speed, and its gear logic is shared through `VehicleSimulator.StepShift` | Server-authoritative live racing needs the same fixed-step result on server and client; Roblox physics is not deterministic. One engine and gearbox model for both |
| 2026-12-19 | Live riding runs on `BikeDynamics`: A/D ask for a lean, progress by projecting onto the centreline, tarmac/kerb/grass/gravel/barrier by offset, crash then reset on the centreline after 2 s, new records store `LiveRecords_v2`. The client nudges its prediction by the gap to the server measured a round trip back, instead of a full rewind and replay | Approved in the racing physics proposal; a full rewind needs the whole engine state from the server every snapshot, the nudge needs only the pose |
| 2026-12-19 | Lean assist (default on) includes a save: past the lean the tyres can hold, the bike is eased back and runs wide instead of falling in | A game allowance like the slick grip: keyboard riders who arrive too fast lose time, not the bike; lean assist off keeps the full physics |
| 2026-12-19 | Rider aids for live riding, on by default and chosen per session: steering assist (the bike follows the track; A/D move the line) and braking assist (brakes for corners planned at 72% of the 1D grip). One records board for all aid settings | Nikolas found the bike hard to manoeuvre with direct lean control; full control stays one option away |
| 2026-12-19 | The game is motorcycles only (Nikolas). Car dynamics were built and tested, then shelved as a patch outside the repo | Nikolas wants one vehicle type to manage |
| 2026-12-19 | Race slicks get `LateralFriction = 2.3` (game allowance) so 70 degrees of lean is reachable; street tyres keep physical grip and stop short of it | Nikolas's choice: skilled riders should be able to touch 70 degrees |
| 2026-12-19 | The rider is part of the bike model: the player asks for a lean (`BikeInput.LeanTarget`), the rider countersteers and holds the steer. Lean assist (default on) keeps the lean inside the grip there is | Players on a keyboard cannot balance a bike by steering; crashes still happen when grip runs out (brakes, throttle, aids off) |
| 2026-12-19 | Car content removed from src (Nikolas chose to drop car engines too). The 2.0 engine family, its turbos and the 1D hatchback moved to `tests/CarFixtures` with their own registry; `VehicleSimulator` keeps its car code paths, covered by those fixtures | The 2.0 family is the calibration baseline and the only turbo engine, so its tests stay meaningful without shipping it to players |
| 2026-12-19 | Bike circuits Valley GP, Coastline GP and Harbour Park are free-form laps (`TrackConfig.Layout`: runs and signed arcs, two straights solved so the loop closes). Corners 45 m radius or more, 13-15 m tarmac, 1.5 m kerbs, 22-28 m gravel run-off, a short straight between direction changes. Listed first; the old tight layouts stay for their records | Nikolas found the old corners too tight to ride; free-form layouts look like real circuits and stay exact |
