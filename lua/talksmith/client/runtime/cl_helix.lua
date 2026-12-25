local TS = Talksmith

local function cameraActive()
    return TS.Runtime.IsActive() or (TS.Runtime.Camera.Blend or 0) >= 0.003
end

function TS.Runtime.WrapHelixView()
    local playerMeta = FindMetaTable("Player")
    local current = playerMeta.CanOverrideView
    if not istable(ix) or not isfunction(current) or current == TS.Runtime.HelixViewWrapper then
        return
    end

    TS.Runtime.HelixViewWrapper = function(self, ...)
        if self == LocalPlayer() and cameraActive() then
            return false
        end
        return current(self, ...)
    end
    playerMeta.CanOverrideView = TS.Runtime.HelixViewWrapper
end

hook.Add("InitializedPlugins", "Talksmith.HelixView", TS.Runtime.WrapHelixView)
hook.Add("InitPostEntity", "Talksmith.HelixView", TS.Runtime.WrapHelixView)

hook.Add("ShouldHideBars", "Talksmith.HelixHUD", function()
    if TS.Runtime.IsActive() then
        return true
    end
end)

for _, name in ipairs({ "CanDrawAmmoHUD", "ShouldDrawCrosshair" }) do
    hook.Add(name, "Talksmith.HelixHUD", function()
        if TS.Runtime.IsActive() then
            return false
        end
    end)
end
