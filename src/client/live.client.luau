-- Live driving starts from its own script so it runs alongside main.client without changing it
local LiveRaceController = require(script.Parent.Controllers.LiveRaceController)

LiveRaceController.Init()
