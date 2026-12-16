# Engine Simulator: development rules

Roblox/Luau automotive engineering simulator. Players design, tune, dyno and race engines; performance must come from modelled mechanics, never from arbitrary stat bonuses. Nikolas is lead developer and has final say on gameplay and architecture: propose and document major decisions, push back on physically wrong or debt-heavy ideas, and do not build features outside the current phase without approval.

## Current phase
Phase 1 done: steady-state NA four-stroke inline engine model + dyno sweep.
Phase 2 done: dynamic engine (`EngineSimulator.Step/Advance`, 1/240 s fixed step): inertia, throttle + manifold, load, idle PI, start/stall, rev limiter.
Phase 3 done: modular assembly. Parts catalogue + frozen registry, `EngineAssembly.Build` derives the config (CR, VE, backpressure, inertia, limits) and grades it CannotAssemble/Unreliable/PoorPerformance/Compatible.
Pulled forward at Nikolas's request: Supersport 600 bike engine (own parts family) and a first slice of Phases 8-9 (`VehicleSimulator`: clutch, gears E/Q, point-mass car and bike, km/h or mph in the bench).
Phase 4 done: dyno room. Server-authoritative `DynoService` (`Remotes.RunDyno`), pure `Simulation/Dyno` logic, client `DynoController` (G) with run history, A/B overlay, figures and merged warnings.
Phase 5 done: ECU. Generated lambda/spark maps (rpm x load), MBT + knock-limit model, knock control, fuel grades, overrun fuel cut, `EcuTune` on the assembly, ECU panel in the dyno room.
Phase 6 done: thermal and reliability. `EngineThermal` (coolant/oil lumps, thermostat, fan, radiator from the vehicle), `EngineWear` (deterministic part condition from knock, over-rev, heat; failures stop or seize the engine). Bench shows temperatures and condition.
Phase 7 done: forced induction. `EngineTurbo` (compressor, intercooler, turbine + wastegate, shaft), optional `Parts.Turbo` (TURBO_SMALL / TURBO_LARGE), `EcuTune.BoostTarget`, boosted dyno sweeps time-march the engine. Turbo 2.0 preset.
Phase 8 done: drivetrain. Optional clutch pedal (`VehicleInput.ClutchPedal`, C on the bench), clutch heat and fade, gearing options (`GearingConfig`, `Drivetrain.WithGearing/Validate/GetGearChart`), `VehicleSimulator.GetAutoShiftDirection`, `GetCornerSpeed`, `GetLongitudinalGripFactor`.
Phase 9 done: longitudinal dynamics. Tyre slip curve (stick-slip, wheelspin and skids), per-axle brakes with balance and ABS, aero lift, `VehicleInput.Road` (grade, head wind, surface), `RunRecorder`.
Phase 10 done: drag racing. Pure `Simulation/Race` (`DragRace.Run`, standardized launch control launch, timing slip with rollout, telemetry), `DragRequest`/`DragSession`, server `DragService` (`Remotes.RunDragRace`), client `DragController` (H strip, Enter race, P 3D playback).
Phase 11 done: vehicle construction. Vehicle parts (chassis, tyres, suspension, aero), `VehicleBuild.Build(vehicleAssembly, engineAssembly)` with mass and weight distribution from part masses, engine mount and mass fit checks, presets Hatchback/Coupe/Supersport, garage UI (V); race entrants carry a `VehicleAssembly`.
Phase 12 done: multiplayer and persistence. Pure `Simulation/Profile` (`Inventory`, `PlayerProfile`, `ProfileRequest`) and `Race/RaceLobby`; server `ProfileService` (DataStore, session lock, autosave) and `RaceService` (challenges, server-run player races, spectating); client `ProfileController` (M). No currency yet (`Inventory.SANDBOX`).
Phase 13 done: expanded motorsport. Friction-circle cornering (`Road.CornerRadius`), tracks (`Race/TrackConfig`, `Track`), `RaceDriver`, `CircuitRace` (circuit, endurance, bike road racing), `RollRace`, `TopSpeed`, `TeamStandings`; server `MotorsportService`; client `MotorsportController` (K); player challenges on circuits and team points.
Liter bikes (2026-12-15): V layout and crank arrangements (`EngineCrank`: firing intervals, balance, inertia torque), presets LiterI4 / LiterCP4 / LiterV4 (about 200 hp, from tuned intake/exhaust `TuningGain` and low-friction parts) and the Superbike vehicle (shown as "Hyper Sport"; ids keep Superbike/CHASSIS_SUPERBIKE); the ECU needs two crank turns of sync before the first firing.
All phases of the master document are in (2026-12-15). Next work is Nikolas's choice; see docs/ARCHITECTURE.md "Next milestone".

## Non-negotiables
- Simulation is pure Luau: modules under `src/shared/Simulation` never touch `game`, Instances, RemoteEvents, UI or frame events.
- Engine is independent of vehicle type; drivetrain/vehicle code never lives in engine modules.
- SI units internally (m, kg, s, K, Pa, J, W, N·m, rad/s; RPM only as a curve/limit axis). Convert with `Utilities/Units` at presentation boundaries only.
- Power is always computed from torque (P = T·ω); never generate separate torque and hp curves.
- Configuration (what an engine is) is separate from operating point/state (what it is doing) and results.
- Every estimated or calibrated value is labelled `(estimate)` or `(calibration)` in code and listed in docs/ENGINE_MODEL.md. No fabricated real-world specs; no tuning to hit a target hp number.
- Fixed time steps for dynamic/competitive simulation; never depend on frame rate. Server is authoritative over results, inventories, currency.
- Do not silently replace architectural decisions; record them in docs/ARCHITECTURE.md "Decisions".

## Code style (matches Nikolas's other repos, see Shotgun-Chess docs/CODING_STYLE.md)
- Rojo 7.7.1 via Aftman; `src/shared` -> `ReplicatedStorage.Shared`.
- `--!strict` with explicit types in every module (agreed deviation from his untyped repos).
- PascalCase modules, functions and data fields (`EngineGeometry.GetDisplacement`, `config.Bore`); camelCase locals; UPPER_SNAKE module constants and constant tables (`EngineDyno.Defaults.STEP_RPM`).
- `XConfig` = data modules; future `XService` server, `XController` client.
- Early-return guards with `then return end` on one line; 4-space indent; sparse comments, `--SECTION--` dividers.
- Pure simulation modules use relative string requires (`require("./EngineGeometry")`) so they run in Studio and Lune. Roblox-side services/controllers use `require(ReplicatedStorage.Shared...)`.
- Plain modules, no inheritance, no global mutable state, no external dependencies.

## Modules
- `Utilities/Units`: unit conversions. `Utilities/Interpolation`: clamped piecewise-linear curves.
- `Simulation/Engine/EngineTypes`: all engine types. `EngineGeometry`: displacement, clearance, piston speed.
- `EngineCrank`: `Place`, `GetTdcAngles`, `SolveFiringAngles` / `GetFiringIntervals` / `GetFiringAngles(config)` (by cylinder, for sound and animation), `GetBalance` / `GetShaking(config, rpm)`. Pure geometry; never adds torque.
- `EngineValidation`: structured issues (Code, Severity Error/Warning/Info, Field, Message, Suggestion).
- `EnginePerformance.Evaluate(config, operatingPoint)`: steady-state MEP model. `EngineDyno.RunSweep(config, settings?)`.
- `EngineIntake`: throttle orifice flow, implicit manifold filling. `EngineSimulator`: `NewState`, `NewInput`, `SetRunning` (at speed, ECU in sync), `Step(config, state, input, dt)`, `Advance(config, state, input, elapsed)`; only it mutates `EngineState`.
- `EngineBreathing`: VE curve (cam band, Taylor valve choking, intake loss) and exhaust backpressure from parts.
- `EngineAssembly`: `Build(assembly, registry?)` -> `AssemblyResult {Outcome, Issues, Derived, Config?}`, `ReplacePart`, `WithSettings`, `WithTune`.
- `EngineKnock`: MBT advance, knock-limited advance, spark factor. `EngineEcu`: `DEFAULT_TUNE`, `Generate(config, tune, maxRpm)` -> `EcuConfiguration`, `GetCommand(config, rpm, load)` -> lambda, spark.
- `EngineThermal`: `Step`, heat load, radiator conductance, charge heating, cold friction. `EngineWear`: `NewCondition`, `GetRates`, `Step`, failure names; called only from `EngineSimulator.Step`. `NewState(config, temperature?)` starts warm by default.
- `EngineTurbo`: reduced-order turbo functions; `EngineSimulator.Step` runs compressor -> throttle -> engine -> turbine/wastegate -> shaft. `EngineDyno` marches boosted engines to a settled point per rpm.
- `Engine/FuelConfig`: fuel grades by AKI (`REGULAR_87` ... `RACE_100`), `Get(id)`, `GRADE_ORDER`.
- `Components/ComponentTypes`, `ComponentConfig` (catalogue; ids are permanent), `ComponentRegistry` (`Default`, `Build`, `Get`, typed getters).
- `Engine/ReferenceEngineConfig`, `Engine/AssemblyConfig` (shared base calibration, presets incl. Bike): data.
- `Simulation/Dyno`: `DynoTypes`, `DynoRequest.Sanitize` (client input), `DynoReport` (`Create`, `GetBand`, `GetAveragePower`, `CollectWarnings`, `Compare`), `DynoSession` (`New`, `Run(session, raw, now)`, history 8, 1 s rate limit).
- `Simulation/Profile`: `ProfileTypes`, `Inventory` (owned part ids, `SANDBOX`, `Starter`, `Missing`), `PlayerProfile` (`New`, `Load` checks stored data, `SaveEngine/SaveVehicle/Delete*`, `SetActive`, `GetEntrant`, `RecordRace`), `ProfileRequest.Handle`. `Simulation/Race/RaceLobby`: challenges and recent races. Server: `Services/ProfileService` (`Remotes.Profile`), `Services/RaceService` (`Remotes.RaceLobby`, `RaceLobbyEvent`).
- Server: `Services/DynoService` owns a DynoSession per player and the `Remotes.RunDyno` RemoteFunction.
- `Simulation/Vehicle/VehicleSimulator`: `NewState(engineConfig)`, `NewInput`, `Shift(vehicle, state, ±1)` (downshifts rev-matched by a throttle blip), `Step(vehicle, engine, state, input, dt)` (bikes: rider throttle control, `RiderThrottleCut`), `Advance`. Only touches the engine through `EngineSimulator.Step` and `LoadTorque`. `Vehicle/VehicleConfig`: Hatchback, Supersport. `Simulation/Vehicle/Drivetrain`: gearing validation and copies, gear chart, clutch heat/fade. `Vehicle/GearingConfig`: gearsets and final drives per vehicle. `Simulation/Vehicle/RunRecorder`: run samples and interpolated timing. `Simulation/Vehicle/VehiclePartTypes`, `VehicleBuild` (`Build`, `GetEngineMass`, `GetOptions`, `ReplacePart`, `WithGearing`, `HasIssue`), `Vehicle/VehiclePartConfig` (catalogue; ids permanent), `Vehicle/VehicleAssemblyConfig` (presets incl. Superbike, `ForEnginePreset`, `IsBikeEngine`).
- `Simulation/Race`: `RaceTypes`, `DragRace` (`Run`, `RunLane`, `Prepare` = standardized start for every event, `GetLaunchPedal`, `NewEntrant`, `GetVehicle`, `GetLaunchPoints`), `TrackTypes`/`Track` (+ data `Race/TrackConfig`), `RaceDriver`, `CircuitRace` (`Run(entrants, settings, yield?)`), `RollRace`, `TopSpeed`, `TeamStandings`, `MotorsportRequest`. Server: `Services/MotorsportService` (`Remotes.RunMotorsport`), `DragRequest.Sanitize`/`FromEntrant`, `DragSession` (2 s rate limit). Server: `Services/DragService`.
- Client: `Controllers/MotorsportController` (K: circuit, endurance, roll, top speed vs a preset; results, graph, map replay; `Watch` for spectated circuit races), `Controllers/ProfileController` (M: saved engines/vehicles, race setup and record, players, challenges, watch recent races via `DragController.Watch`), `Controllers/GarageController` (V: vehicle parts and gearing, graded build; shares the bench's vehicle assembly), `Controllers/DragController` (drag strip: H, Enter race, P playback; lane A follows the bench build/tune/vehicle via `SetBench`), `Controllers/DynoController` (dyno room: G open/close, Enter run; A solid / B dashed overlay), `UI/Widgets` (shared colours and panels), `Controllers/EngineBenchController` (test bench UI with build picker; I ignition, R starter, W throttle, S brake, E/Q shift, U km/h-mph, T reset, C clutch pedal, gearset/final drive buttons; client-side preview), `UI/DynoGraph`, `UI/Tachometer` (analog rpm dial), `Audio/EngineAudio` + `Audio/EngineSoundConfig` (engine loop pitched by RPM, loudness by manifold pressure, two-player crossfade loop, `MASTER_VOLUME`; Audio API, presentation only).

## Testing
- `lune run tests/run` (exit code 1 on failure), or in Studio: `require(game:GetService("ServerStorage").TestEnvironment.tests.RunInStudio)()`. Add new suites to `tests/TestSuites.luau`. Studio caches required modules within an edit session, so after Rojo syncs changes, require from a fresh `TestEnvironment:Clone()` (or restart the session) to test the new code.
- `lune run scripts/ReferenceDyno` / `scripts/ReferenceRun` / `scripts/PresetBuilds` / `scripts/VehicleRuns` regenerate docs/ReferenceEngineDyno.md / ReferenceEngineRun.md / PresetBuilds.md / VehicleRuns.md; update `REGRESSION_*` in tests/DynoTests.luau deliberately when the model changes.
- Never claim tests passed without running them. Static type checking (luau-lsp / luau-analyze) has not been set up yet.

## Known limitations
Reference VE curve is an input; assembled VE is semi-empirical (no wave tuning); parts are discrete; cycle-averaged torque (firing intervals and shaking are computed but do not affect traction or wear); idle/overrun vacuum deeper than real engines; knock is a linear knock-limit model; thermal state is two lumps, fixed 25 °C ambient; turbo has no compressor map or surge; wear only from abuse; single friction correlation (underestimates the bike); no clutch wear, single driven-tyre slip state, no rollback; suspension is only CG height; cornering is a point mass on a friction circle (no yaw or lean), lanes never interact, no pit stops. Details: docs/ENGINE_MODEL.md.

## Workflow
- Nikolas's working copy is `C:\Users\nikol\Desktop\Engine Simulator` (VS Code). He pushes to GitHub himself.
- Studio place mirrors `src/shared` under `ReplicatedStorage.Shared`; `rojo serve` keeps it in sync.
