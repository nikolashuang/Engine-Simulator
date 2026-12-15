--!strict

-- Pure geometric properties derived from bore, stroke, rod length and compression ratio.

local EngineTypes = require("./EngineTypes")

type EngineConfiguration = EngineTypes.EngineConfiguration

local EngineGeometry = {}

function EngineGeometry.GetPistonArea(bore: number): number
    return math.pi / 4 * bore * bore
end

-- Swept volume of a single cylinder (m^3)
function EngineGeometry.GetCylinderSweptVolume(bore: number, stroke: number): number
    return EngineGeometry.GetPistonArea(bore) * stroke
end

-- Vd = (pi / 4) * bore^2 * stroke * cylinderCount
function EngineGeometry.GetDisplacement(config: EngineConfiguration): number
    return EngineGeometry.GetCylinderSweptVolume(config.Bore, config.Stroke) * config.CylinderCount
end

-- CR = (Vs + Vc) / Vc  ->  Vc = Vs / (CR - 1), per cylinder
function EngineGeometry.GetClearanceVolume(config: EngineConfiguration): number
    local sweptVolume = EngineGeometry.GetCylinderSweptVolume(config.Bore, config.Stroke)

    return sweptVolume / (config.CompressionRatio - 1)
end

function EngineGeometry.GetCompressionRatio(sweptVolume: number, clearanceVolume: number): number
    return (sweptVolume + clearanceVolume) / clearanceVolume
end

function EngineGeometry.GetCrankRadius(stroke: number): number
    return stroke / 2
end

-- Rod length divided by stroke, the usual "rod ratio" quoted by engine builders
function EngineGeometry.GetRodToStrokeRatio(config: EngineConfiguration): number
    return config.ConRodLength / config.Stroke
end

-- Up = 2 * stroke * RPM / 60
function EngineGeometry.GetMeanPistonSpeed(stroke: number, rpm: number): number
    return 2 * stroke * rpm / 60
end

function EngineGeometry.GetRpmForMeanPistonSpeed(stroke: number, meanPistonSpeed: number): number
    return meanPistonSpeed * 60 / (2 * stroke)
end

return EngineGeometry
