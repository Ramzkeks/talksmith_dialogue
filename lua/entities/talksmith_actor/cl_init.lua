include("shared.lua")

local TS = Talksmith

function ENT:Initialize()
    self:SetIK(false)
end

local BLINK_TIME = 0.2

function ENT:CheckLayers()
    local expected = self:GetLayerCount()
    if expected == 0 or self:IsDormant() then
        self.LayerCheckAt = nil
        return
    end
    local now = CurTime()
    if not self.LayerCheckAt then
        self.LayerCheckAt = now + 0.5
        self.LayerCheckPause = 1
    end
    if now < self.LayerCheckAt then return end

    local found = 0
    for layer = 0, 14 do
        if self:IsValidLayer(layer) then found = found + 1 end
    end
    if found >= expected then
        self.LayerCheckPause = 1
    else
        net.Start("ts_actor_layers")
        net.WriteEntity(self)
        net.SendToServer()
        self.LayerCheckPause = math.min(self.LayerCheckPause * 2, 60)
    end
    self.LayerCheckAt = now + self.LayerCheckPause
end

function ENT:Think()
    self:CheckLayers()
    local model = self:GetModel()
    if not model then return end
    if self.FaceModel ~= model then
        local posed = not self.FaceModel and self.HasFlexManipulatior and self:HasFlexManipulatior()
        self.FaceModel = model
        self.BlinkFlex = nil
        if posed then return end
        TS.Actors.RelaxFace(self)
        self.BlinkFlex = self:GetFlexIDByName("blink")
        self.BlinkAt = CurTime() + math.Rand(1, 5)
    end
    if not self.BlinkFlex then return end

    local elapsed = CurTime() - self.BlinkAt
    if elapsed < 0 then return end
    if elapsed < BLINK_TIME then
        self:SetFlexWeight(self.BlinkFlex, math.sin(elapsed / BLINK_TIME * math.pi))
    else
        self:SetFlexWeight(self.BlinkFlex, 0)
        self.BlinkAt = CurTime() + math.Rand(2, 6)
    end
end

function ENT:Draw()
    self:DrawModel()
end
