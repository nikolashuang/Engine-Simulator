# Engine Simulator

Automotive engineering simulator for Roblox (Luau). Engine performance is derived from geometry, airflow, fuel and losses rather than from stat tables.

Status: Phase 1, steady-state naturally aspirated inline engine model with a dyno sweep.

## Setup
1. Install [Aftman](https://github.com/LPGhatguy/aftman), then run `aftman install` (installs Rojo 7.7.1 and Lune 0.11.2).
2. Build the place once with `rojo build -o "Engine Simulator.rbxlx"` and open it in Roblox Studio.
3. `rojo serve` and connect from Studio. Shared code lands in `ReplicatedStorage.Shared`.

## Tests
```
lune run tests/run
lune run scripts/ReferenceDyno   # regenerates docs/ReferenceEngineDyno.md
lune run scripts/PresetBuilds    # regenerates docs/PresetBuilds.md
lune run scripts/VehicleRuns     # regenerates docs/VehicleRuns.md
```

## Docs
- [CLAUDE.md](CLAUDE.md): short development rules
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): modules, data flow, decisions, roadmap
- [docs/ENGINE_MODEL.md](docs/ENGINE_MODEL.md): equations, assumptions, calibration values, limitations
- [docs/ReferenceEngineDyno.md](docs/ReferenceEngineDyno.md): generated performance table
