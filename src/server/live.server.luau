-- Live driving runs from its own script so it starts alongside main.server without changing it
local LiveRaceService = require(script.Parent.Services.LiveRaceService)

LiveRaceService.Init()
