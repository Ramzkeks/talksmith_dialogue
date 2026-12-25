AddCSLuaFile("shared.lua")
AddCSLuaFile("cl_init.lua")
include("shared.lua")

local TS = Talksmith

util.AddNetworkString("ts_actor_layers")

function ENT:Initialize()
    if self:GetModel() == "" then
        self:SetModel("models/Humans/Group01/male_02.mdl")
    end
    self:SetupBlock()
    self:SetUseType(SIMPLE_USE)
    self:SetIK(false)

    if self:GetActorName() == "" then
        self:SetActorName("Собеседник")
    end
    if self:GetNameOffset() <= 0 then
        self:SetNameOffset(82)
    end
    self:SetBusy(false)

    if TS.Actors.SetupWire then
        TS.Actors.SetupWire(self)
    end

    self:StartIdleAnim()
end

function ENT:TriggerInput(name, value)
    if TS.Actors.HandleWireInput then
        TS.Actors.HandleWireInput(self, name, value)
    end
end

function ENT:SetupBlock()
    self:SetSolid(SOLID_BBOX)
    self:PhysicsInitBox(self:OBBMins(), self:OBBMaxs())
    self:SetMoveType(MOVETYPE_NONE)
    self:SetCollisionGroup(COLLISION_GROUP_WEAPON)
    local phys = self:GetPhysicsObject()
    if IsValid(phys) then
        phys:EnableMotion(false)
        phys:Sleep()
    end
end

function ENT:FreezeActor()
    self:SetMoveType(MOVETYPE_NONE)
    self:SetAngles(Angle(0, self:GetAngles().y, 0))
    local phys = self:GetPhysicsObject()
    if IsValid(phys) then
        phys:EnableMotion(false)
        phys:Sleep()
    end
end

function ENT:ApplyIdleSettings(settings)
    settings = settings or {}
    self.IdleSequenceName = isstring(settings.idle_sequence) and settings.idle_sequence or ""
    self.IdleSequences = istable(settings.idle_sequences) and settings.idle_sequences or {}
    self:ApplyIdleLayers(settings.idle_layers)
    -- Appearance restoration calls SetModel even for the same model, which can
    -- reset its sequence. Restore the gesture at its elapsed time, not its start.
    if self.GestureUntil and CurTime() < self.GestureUntil and self.GestureModel == self:GetModel() then
        self:ResetSequence(self.GestureSeqIndex)
        self:SetCycle(math.Clamp((CurTime() - self.GestureStartedAt) / (self.GestureUntil - self.GestureStartedAt), 0, 1))
        self:SetPlaybackRate(1)
        self:NextThink(CurTime())
        return
    end
    self:StartIdleAnim()
end

function ENT:AddLoopedLayer(sequence, weight)
    local layer = self:AddLayeredSequence(sequence, 0)
    if not layer or layer < 0 then return end
    self:SetLayerLooping(layer, true)
    self:SetLayerPlaybackRate(layer, 1)
    self:SetLayerWeight(layer, self.LayersHidden and 0 or weight)
    return { id = layer, sequence = sequence, weight = weight }
end

function ENT:DropLayer(layer)
    if not layer or not self:IsValidLayer(layer.id) or self:GetLayerSequence(layer.id) ~= layer.sequence then return end
    self:SetLayerWeight(layer.id, 0)
    self:RemoveLayer(layer.id, 0, 0)
end

function ENT:ClearLayers()
    for _, layer in ipairs(self.IdleLayers or {}) do self:DropLayer(layer) end
    self:DropLayer(self.IdlePoseLayer)
    self:DropLayer(self.GestureLayer)
    self.IdleLayers = nil
    self.IdleLayersKey = nil
    self.IdlePoseLayer = nil
    self.GestureLayer = nil
    self:SetLayerCount(0)
end

function ENT:UpdateLayerCount()
    self:SetLayerCount(#(self.IdleLayers or {}) + (self.IdlePoseLayer and 1 or 0))
end

function ENT:ResendLayers()
    local now = CurTime()
    if now < (self.NextLayerResend or 0) then return end
    self.NextLayerResend = now + 1
    local function resend(layer)
        if not layer or not self:IsValidLayer(layer.id) then return layer end
        local cycle = self:GetLayerCycle(layer.id)
        local fresh = self:AddLoopedLayer(layer.sequence, layer.weight)
        if not fresh then return layer end
        self:SetLayerCycle(fresh.id, cycle)
        self:DropLayer(layer)
        return fresh
    end
    for index, layer in ipairs(self.IdleLayers or {}) do
        self.IdleLayers[index] = resend(layer)
    end
    self.IdlePoseLayer = resend(self.IdlePoseLayer)
end

net.Receive("ts_actor_layers", function(_, player)
    local actor = net.ReadEntity()
    if not TS.Actors.IsActor(actor) or actor:GetLayerCount() == 0 then return end
    if TS.Network.Allow(player, "actor_layers_" .. actor:EntIndex(), 1) then
        actor:ResendLayers()
    end
end)

function ENT:ApplyIdleLayers(list)
    list = istable(list) and list or {}
    local wanted, key = {}, { self:GetModel() or "" }
    for index = 1, math.min(#list, TS.Actors.MaxIdleLayers) do
        local entry = list[index]
        if istable(entry) and isstring(entry.sequence) and entry.sequence ~= "" then
            local sequence = self:LookupSequence(entry.sequence)
            if sequence and sequence >= 0 then
                local weight = math.Clamp(tonumber(entry.weight) or 1, 0.05, 1)
                wanted[#wanted + 1] = { sequence = sequence, weight = weight }
                key[#key + 1] = sequence .. ":" .. weight
            end
        end
    end
    key = table.concat(key, "|")
    if self.IdleLayersKey == key then return end

    for _, layer in ipairs(self.IdleLayers or {}) do self:DropLayer(layer) end
    self.IdleLayers = {}
    self.IdleLayersKey = key
    for _, entry in ipairs(wanted) do
        self.IdleLayers[#self.IdleLayers + 1] = self:AddLoopedLayer(entry.sequence, entry.weight)
    end
    self:UpdateLayerCount()
end

function ENT:SetLayersHidden(hidden)
    if (self.LayersHidden or false) == hidden then return end
    self.LayersHidden = hidden
    local function update(layer)
        if layer and self:IsValidLayer(layer.id) and self:GetLayerSequence(layer.id) == layer.sequence then
            self:SetLayerWeight(layer.id, hidden and 0 or layer.weight)
        end
    end
    for _, layer in ipairs(self.IdleLayers or {}) do update(layer) end
    update(self.IdlePoseLayer)
end

function ENT:PlayGestureLayer(sequence)
    self:DropLayer(self.GestureLayer)
    self.GestureLayer = nil
    if self.GestureUntil then
        self:StartIdleAnim()
    end
    local layer = self:AddGestureSequence(sequence, true)
    if layer and layer >= 0 then
        self.GestureLayer = { id = layer, sequence = sequence }
    end
end

function ENT:StartIdleAnim()
    self:SetLayersHidden(false)
    self.GestureUntil = nil
    self.GestureModel = nil
    self.GestureSeqIndex = nil
    self.GestureStartedAt = nil
    self.IdleSeqIndex = nil
    self.IdleSwitchAt = nil
    local name = self.IdleSequenceName
    local list = self.IdleSequences
    if istable(list) and #list > 0 then
        name = list[math.random(#list)]
    end

    local seq
    if isstring(name) and name ~= "" then
        seq = self:LookupSequence(name)
    end
    local layerSeq
    if seq and seq >= 0 and TS.Actors.IsLayerSequence(self, seq) then
        layerSeq, seq = seq, nil
    end
    if not self.IdlePoseLayer or self.IdlePoseLayer.sequence ~= layerSeq then
        self:DropLayer(self.IdlePoseLayer)
        self.IdlePoseLayer = layerSeq and self:AddLoopedLayer(layerSeq, 1) or nil
        self:UpdateLayerCount()
    end
    if not seq or seq < 0 then
        seq = self:SelectWeightedSequence(ACT_IDLE)
    end
    if not seq or seq < 0 then
        for _, candidate in ipairs({ "idle_all_01", "idle_subtle", "idle_unarmed", "idle01", "idle", "menu_walk" }) do
            local s = self:LookupSequence(candidate)
            if s and s >= 0 then
                seq = s
                break
            end
        end
    end

    if seq and seq >= 0 then
        self:ResetSequence(seq)
        self:SetCycle(0)
        self:SetPlaybackRate(1)
        self.IdleSeqIndex = seq
        local now = CurTime()
        if istable(list) and #list > 1 then
            self.IdleSwitchAt = now + math.max(self:SequenceDuration(layerSeq or seq), layerSeq and 2 or 0.2)
        else
            self.IdleSwitchAt = nil
        end
        self:NextThink(now)
    else
        self:NextThink(CurTime() + 60)
    end
end

function ENT:PlayGesture(name)
    if not isstring(name) or name == "" then
        return
    end
    local seq = self:LookupSequence(name)
    if not seq or seq < 0 then
        return
    end
    if TS.Actors.IsLayerSequence(self, seq) then
        self:PlayGestureLayer(seq)
        return
    end
    self:DropLayer(self.GestureLayer)
    self.GestureLayer = nil
    self:SetLayersHidden(true)
    self:ResetSequence(seq)
    self:SetCycle(0)
    self:SetPlaybackRate(1)
    local dur = math.max(self:SequenceDuration(seq), 0.2)
    self.GestureStartedAt = CurTime()
    self.GestureUntil = self.GestureStartedAt + dur
    self.GestureSeqIndex = seq
    self.GestureModel = self:GetModel()
    self.IdleSwitchAt = nil
    self:NextThink(CurTime())
end

function ENT:Use(player)
    if not (IsValid(player) and player:IsPlayer()) then
        return
    end
    if not TS.Network.Allow(player, "open", TS.Config.open_cooldown) then
        return
    end
    TS.Runtime.Start(player, self, self:GetDialogueID())
end

function ENT:Think()
    local now = CurTime()
    if self.GestureUntil then
        if now < self.GestureUntil then
            self:NextThink(now)
            return true
        end
        self.GestureUntil = nil
        self:StartIdleAnim()
        return true
    end
    if self.IdleSeqIndex == nil then
        self:NextThink(now + 60)
        return true
    end

    if self.IdleSwitchAt and now >= self.IdleSwitchAt then
        self:StartIdleAnim()
    else
        self:NextThink(now)
    end
    return true
end

function ENT:OnRemove()
    hook.Run("Talksmith.ActorRemoved", self)
    if TS.Actors.RemoveWire then
        TS.Actors.RemoveWire(self)
    end
    for player, session in pairs(TS.Runtime.Sessions or {}) do
        if session.actor == self then
            TS.Runtime.Stop(player, "actor_removed")
        end
    end
end
