local TS = Talksmith
local ID = "helix"
local MEMORY_KEY = "talksmith"
local MAX_AMOUNT = 1000000

TS.Helix = TS.Helix or {}

TS.Integrations.Register(ID, {
    name = "Helix",
    category = "character",
    priority = 100,
    automatic = true,
    capabilities = { "character", "identity", "faction", "job", "currency", "inventory" },
    detect = function()
        local playerMeta = FindMetaTable("Player")
        return istable(ix)
            and istable(ix.char)
            and istable(ix.char.loaded)
            and istable(ix.faction)
            and istable(ix.faction.indices)
            and istable(ix.class)
            and istable(ix.item)
            and istable(ix.item.list)
            and isfunction(playerMeta.GetCharacter), "Helix gamemode"
    end,
})

local function available()
    return TS.Integrations.IsAvailable(ID)
end

local function characterOf(player)
    if not IsValid(player) or not istable(ix) or not isfunction(player.GetCharacter) then
        return nil
    end
    local character = player:GetCharacter()
    return istable(character) and character or nil
end

local function inventoryOf(player)
    local character = characterOf(player)
    local inventory = character and character:GetInventory()
    return istable(inventory) and inventory or nil
end

local function findDefinition(definitions, query)
    if not isstring(query) or query == "" then
        return nil
    end
    local wanted = string.utf8lower and string.utf8lower(query) or string.lower(query)
    local byName
    for index, definition in SortedPairs(definitions or {}) do
        if istable(definition) then
            local uniqueID = tostring(definition.uniqueID or "")
            if uniqueID == query or string.lower(uniqueID) == wanted then
                return definition, index
            end
            local name = tostring(definition.name or "")
            name = string.utf8lower and string.utf8lower(name) or string.lower(name)
            if not byName and name == wanted then
                byName = { definition, index }
            end
        end
    end
    if byName then
        return byName[1], byName[2]
    end
end

local function findFaction(query)
    return findDefinition(ix.faction.indices, query)
end

local function findClass(query)
    return findDefinition(ix.class.list, query)
end

local function findItem(query)
    if not isstring(query) then
        return nil
    end
    return ix.item.list[query] or ix.item.list[string.lower(query)]
end

local function record(character)
    if not character then
        return nil
    end
    local player = character:GetPlayer()
    local faction = ix.faction.indices[character:GetFaction()]
    local class = ix.class.list[character:GetClass()]
    local model = character:GetModel()
    return {
        index = character:GetID(),
        character_id = character:GetID(),
        name = TS.Utils.ClampString(tostring(character:GetName() or ""), 128),
        description = TS.Utils.ClampString(tostring(character:GetDescription() or ""), 512),
        job = class and tostring(class.name) or faction and tostring(faction.name) or "",
        faction = faction and tostring(faction.name) or "",
        faction_id = faction and tostring(faction.uniqueID) or "",
        class = class and tostring(class.name) or "",
        class_id = class and tostring(class.uniqueID) or "",
        money = tonumber(character:GetMoney()) or 0,
        team = IsValid(player) and player:Team() or 0,
        model = isstring(model) and model or "",
    }
end

local function records(player)
    local result = {}
    for _, id in ipairs(IsValid(player) and player.ixCharList or {}) do
        local character = ix.char.loaded[id]
        if character then
            result[#result + 1] = record(character)
        end
    end
    return result
end

local function balance(player)
    local character = characterOf(player)
    return character and (tonumber(character:GetMoney()) or 0) or 0
end

local function validAmount(amount)
    return isnumber(amount) and amount >= 1 and amount <= MAX_AMOUNT and amount == math.floor(amount)
end

local function giveMoney(player, amount)
    local character = characterOf(player)
    return character ~= nil and validAmount(amount) and character:GiveMoney(amount) ~= false
end

local function takeMoney(player, amount)
    local character = characterOf(player)
    return character ~= nil
        and validAmount(amount)
        and balance(player) >= amount
        and character:TakeMoney(amount) ~= false
end

local function itemCount(player, query)
    local inventory, item = inventoryOf(player), findItem(query)
    return inventory and item and tonumber(inventory:GetItemCount(item.uniqueID)) or 0
end

local function occupancy(inventory)
    local width, height = inventory:GetSize()
    local grid = { inventory = inventory, width = width, height = height }
    for x = 1, width do
        local column = inventory.slots and inventory.slots[x] or {}
        grid[x] = {}
        for y = 1, height do
            grid[x][y] = column[y] or false
        end
    end
    return grid
end

local function reserve(grid, width, height)
    for y = 1, grid.height - height + 1 do
        for x = 1, grid.width - width + 1 do
            local free = true
            for dx = 0, width - 1 do
                for dy = 0, height - 1 do
                    if grid[x + dx][y + dy] then
                        free = false
                        break
                    end
                end
                if not free then break end
            end
            if free then
                for dx = 0, width - 1 do
                    for dy = 0, height - 1 do
                        grid[x + dx][y + dy] = true
                    end
                end
                return true
            end
        end
    end
    return false
end

local function inventoryGrids(inventory)
    local grids = { occupancy(inventory) }
    for _, bagID in ipairs(inventory:GetBags()) do
        local bag = ix.item.inventories[bagID]
        if bag then
            grids[#grids + 1] = occupancy(bag)
        end
    end
    return grids
end

local function canReceive(player, query, amount, grids)
    local inventory, item = inventoryOf(player), findItem(query)
    amount = math.floor(tonumber(amount) or 0)
    if not inventory or not item or amount < 1 then
        return false
    end
    grids = grids or inventoryGrids(inventory)

    local width = math.max(math.floor(tonumber(item.width) or 1), 1)
    local height = math.max(math.floor(tonumber(item.height) or 1), 1)
    local allowed = {}
    for _ = 1, amount do
        local target
        for index, grid in ipairs(grids) do
            if (index == 1 or not item.isBag) and reserve(grid, width, height) then
                target = grid.inventory
                break
            end
        end
        if not target then
            return false
        end
        if allowed[target] == nil then
            allowed[target] = hook.Run("CanTransferItem", item, ix.item.inventories[0], target) ~= false
        end
        if not allowed[target] then
            return false
        end
    end
    return true
end

local function giveItem(player, query, amount)
    local inventory, item = inventoryOf(player), findItem(query)
    amount = math.floor(tonumber(amount) or 0)
    if not canReceive(player, query, amount) then
        return false
    end

    local owned = {}
    for id in pairs(inventory:GetItems()) do
        owned[id] = true
    end
    for _ = 1, amount do
        if not inventory:Add(item.uniqueID, 1) then
            for id, instance in pairs(inventory:GetItems()) do
                if not owned[id] and instance.uniqueID == item.uniqueID then
                    instance:Remove()
                end
            end
            return false
        end
    end
    return true
end

local function removalCost(item)
    if item.isBag then
        local bag = ix.item.inventories[item:GetData("id")]
        if bag and next(bag:GetItems()) ~= nil then
            return 2
        end
    end
    return item:GetData("equip") and 1 or 0
end

local function removableItems(inventory, item)
    local instances = inventory:GetItemsByUniqueID(item.uniqueID)
    table.sort(instances, function(left, right)
        local leftCost, rightCost = removalCost(left), removalCost(right)
        if leftCost ~= rightCost then
            return leftCost < rightCost
        end
        return left.id < right.id
    end)
    return instances
end

local function takeItem(player, query, amount)
    local inventory, item = inventoryOf(player), findItem(query)
    amount = math.floor(tonumber(amount) or 0)
    if not inventory or not item or amount < 1 then
        return false
    end

    local instances = removableItems(inventory, item)
    if #instances < amount then
        return false
    end
    for index = 1, amount do
        if instances[index]:Remove() == false then
            return false
        end
    end
    return true
end

local function memoryValues(character)
    local values = character and character:GetData(MEMORY_KEY)
    return istable(values) and values or {}
end

local function keepClass(character, classID)
    local values = memoryValues(character)
    if values.class == classID then
        return
    end
    values = table.Copy(values)
    values.class = classID
    character:SetData(MEMORY_KEY, values)
end

local function canSetFaction(player, params)
    local character = characterOf(player)
    local faction, index = findFaction(params.faction)
    if not character or not faction then
        return false
    end
    return character:GetFaction() == index or params.whitelist == true or player:HasWhitelist(index)
end

local function setFaction(player, params)
    if not canSetFaction(player, params) then
        return false
    end
    local character = characterOf(player)
    local faction, index = findFaction(params.faction)
    if params.whitelist == true and not player:HasWhitelist(index) then
        player:SetWhitelisted(index, true)
    end
    if character:GetFaction() == index then
        return true
    end

    local oldIndex = character:GetClass()
    character.vars.faction = faction.uniqueID
    character:SetFaction(index)
    if isfunction(faction.OnTransferred) then
        faction:OnTransferred(character)
    end

    if character:GetClass() == oldIndex then
        local newClass
        for _, class in ipairs(ix.class.list) do
            if class.faction == index and class.isDefault then
                newClass = class
                break
            end
        end
        character:SetClass(newClass and newClass.index or nil)
        if newClass then
            hook.Run("PlayerJoinedClass", player, newClass.index, oldIndex)
        else
            local oldClass = ix.class.list[oldIndex]
            if oldClass and isfunction(oldClass.OnLeave) then
                oldClass:OnLeave(player)
            end
        end
    end
    keepClass(character, nil)
    character:Save()
    return true
end

local function canSetClass(player, query)
    local character = characterOf(player)
    local class, index = findClass(query)
    if not character or not class then
        return false
    end
    return character:GetClass() == index or ix.class.CanSwitchTo(player, index) == true
end

local function setClass(player, query)
    if not canSetClass(player, query) then
        return false
    end
    local character = characterOf(player)
    local class, index = findClass(query)
    if character:GetClass() ~= index and character:JoinClass(index) ~= true then
        return false
    end
    keepClass(character, not class.isDefault and class.uniqueID or nil)
    character:Save()
    return true
end

local function restoreClass(player)
    local character = characterOf(player)
    local classID = memoryValues(character).class
    if not classID then
        return
    end
    local class, index = findClass(classID)
    if not class then
        return
    end
    if class.faction ~= character:GetFaction() then
        keepClass(character, nil)
    elseif character:GetClass() ~= index then
        character:JoinClass(index)
    end
end

local function eachFlag(flags)
    return string.gmatch(string.gsub(tostring(flags or ""), "[%s,]", ""), ".")
end

local function knownFlags(flags)
    local count = 0
    for flag in eachFlag(flags) do
        if not ix.flag.list[flag] then
            return false
        end
        count = count + 1
    end
    return count > 0
end

local function hasFlags(player, flags)
    local character = characterOf(player)
    if not character then
        return false
    end
    local count = 0
    for flag in eachFlag(flags) do
        if not character:HasFlags(flag) then
            return false
        end
        count = count + 1
    end
    return count > 0
end

local function changeFlags(player, flags, give)
    local character = characterOf(player)
    if not character or not knownFlags(flags) then
        return false
    end
    local changed = {}
    for flag in eachFlag(flags) do
        local owned = string.find(character:GetFlags(), flag, 1, true) ~= nil
        if owned ~= give then
            changed[#changed + 1] = flag
        end
    end
    if #changed > 0 then
        if give then
            character:GiveFlags(table.concat(changed))
        else
            character:TakeFlags(table.concat(changed))
        end
        character:Save()
    end
    return true
end

local function memoryKey(key)
    key = TS.Utils.SafeID(key or "")
    return key and "m:" .. key or nil
end

function TS.Helix.GetMemory(player, key)
    key = memoryKey(key)
    if not key then
        return nil
    end
    return memoryValues(characterOf(player))[key]
end

function TS.Helix.SetMemory(player, key, value)
    local character = characterOf(player)
    key = memoryKey(key)
    if not character or not key then
        return false
    end
    if value ~= nil and not isbool(value) and not isnumber(value) and not isstring(value) then
        return false
    end
    if isstring(value) and #value > 512 then
        return false
    end

    local values = table.Copy(memoryValues(character))
    local limit = math.Clamp(math.floor(tonumber(TS.Config.max_flags_per_player) or 256), 16, 4096)
    if value ~= nil and values[key] == nil and table.Count(values) >= limit then
        return false
    end
    values[key] = value
    character:SetData(MEMORY_KEY, values)
    character:Save()
    return true
end

local moneyParam = { type = "number", required = true, integer = true, min = 1, max = MAX_AMOUNT }
local countParam = { type = "number", required = true, integer = true, min = 1, max = 64 }
local itemParam = { type = "string", required = true, max = 128, picker = "helix_item" }
local factionParam = { type = "string", required = true, max = 128, picker = "helix_faction" }
local classParam = { type = "string", required = true, max = 128, picker = "helix_class" }
local attributeParam = { type = "string", required = true, max = 128, picker = "helix_attribute" }
local flagsParam = { type = "string", required = true, max = 64 }
local keyParam = { type = "string", required = true, max = 64 }

local function condition(localID, name, params, run)
    TS.Integrations.RegisterCondition(ID, localID, {
        name = "Helix: " .. name,
        params = params,
        run = function(context, values)
            local character = characterOf(context.player)
            return character ~= nil and run(context.player, values, character) == true
        end,
    })
end

condition("ready", "character selected", {}, function()
    return true
end)

condition("name_is", "character name is", {
    name = { type = "string", required = true, max = 128 },
}, function(_, params, character)
    return character:GetName() == params.name
end)

condition("id_is", "character ID is", {
    id = { type = "number", required = true, integer = true, min = 1, max = 4294967295 },
}, function(_, params, character)
    return character:GetID() == params.id
end)

condition("faction_is", "faction is", { faction = factionParam }, function(_, params, character)
    local faction, index = findFaction(params.faction)
    return faction ~= nil and character:GetFaction() == index
end)

condition("faction_is_not", "faction is not", { faction = factionParam }, function(_, params, character)
    local faction, index = findFaction(params.faction)
    return faction ~= nil and character:GetFaction() ~= index
end)

condition("class_is", "class is", { class = classParam }, function(_, params, character)
    local class, index = findClass(params.class)
    return class ~= nil and character:GetClass() == index
end)

condition("can_join_class", "can join class", { class = classParam }, function(player, params, character)
    local class, index = findClass(params.class)
    return class ~= nil and character:GetClass() ~= index and canSetClass(player, params.class)
end)

condition("has_whitelist", "has faction whitelist", { faction = factionParam }, function(player, params)
    local faction, index = findFaction(params.faction)
    return faction ~= nil and player:HasWhitelist(index) == true
end)

condition("has_flags", "has flags", { flags = flagsParam }, function(player, params)
    return hasFlags(player, params.flags)
end)

condition("does_not_have_flags", "does not have flags", { flags = flagsParam }, function(player, params)
    return not hasFlags(player, params.flags)
end)

condition("has_money", "has money", { amount = moneyParam }, function(player, params)
    return balance(player) >= params.amount
end)

condition("has_item", "has item", { item = itemParam, amount = countParam }, function(player, params)
    return itemCount(player, params.item) >= params.amount
end)

condition("does_not_have_item", "does not have item", { item = itemParam }, function(player, params)
    return findItem(params.item) ~= nil and itemCount(player, params.item) == 0
end)

condition("has_space", "has inventory space", { item = itemParam, amount = countParam }, function(player, params)
    return canReceive(player, params.item, params.amount)
end)

condition("attribute_at_least", "attribute at least", {
    attribute = attributeParam,
    amount = { type = "number", required = true, min = 0, max = MAX_AMOUNT },
}, function(_, params, character)
    return ix.attributes.list[params.attribute] ~= nil
        and (tonumber(character:GetAttribute(params.attribute, 0)) or 0) >= params.amount
end)

condition("memory_is_set", "character memory is set", { key = keyParam }, function(player, params)
    return not not TS.Helix.GetMemory(player, params.key)
end)

condition("memory_is_not_set", "character memory is not set", { key = keyParam }, function(player, params)
    return not TS.Helix.GetMemory(player, params.key)
end)

condition("memory_equals", "character memory equals", {
    key = keyParam,
    value = { required = true },
}, function(player, params)
    return TS.Helix.GetMemory(player, params.key) == params.value
end)

local function planOf(context)
    local plan = context.helixPlan
    if not plan then
        plan = { balance = balance(context.player), removed = {}, added = {} }
        context.helixPlan = plan
    end
    return plan
end

local function planGrids(plan, inventory)
    plan.grids = plan.grids or inventoryGrids(inventory)
    return plan.grids
end

local function planGiveItem(context, params)
    local inventory, item = inventoryOf(context.player), findItem(params.item)
    if not inventory or not item then
        return false
    end
    local plan = planOf(context)
    if not canReceive(context.player, params.item, params.amount, planGrids(plan, inventory)) then
        return false
    end
    plan.added[item.uniqueID] = (plan.added[item.uniqueID] or 0) + params.amount
    return true
end

local function planTakeItem(context, params)
    local inventory, item = inventoryOf(context.player), findItem(params.item)
    if not inventory or not item then
        return false
    end
    local plan = planOf(context)
    local grids, left = planGrids(plan, inventory), params.amount
    for _, instance in ipairs(removableItems(inventory, item)) do
        if left > 0 and not plan.removed[instance.id] then
            plan.removed[instance.id] = true
            left = left - 1
            for _, grid in ipairs(grids) do
                for x = 1, grid.width do
                    for y = 1, grid.height do
                        local occupant = grid[x][y]
                        if istable(occupant) and occupant.id == instance.id then
                            grid[x][y] = false
                        end
                    end
                end
            end
        end
    end
    local added = plan.added[item.uniqueID] or 0
    if left > added then
        return false
    end
    plan.added[item.uniqueID] = added - left
    return true
end

local function planSetFaction(context, params)
    if not canSetFaction(context.player, params) then
        return false
    end
    local _, index = findFaction(params.faction)
    planOf(context).faction = index
    return true
end

local function planSetClass(context, params)
    local class, index = findClass(params.class)
    local character = characterOf(context.player)
    if not class or not character then
        return false
    end
    local faction = planOf(context).faction
    if not faction or faction == character:GetFaction() then
        return canSetClass(context.player, params.class)
    end
    local limit = tonumber(class.limit) or 0
    return class.faction == faction and (limit <= 0 or #ix.class.GetPlayers(index) < limit)
end

local function action(localID, name, definition)
    definition.name = "Helix: " .. name
    local run, preflight = definition.run, definition.preflight
    definition.run = function(context, params)
        return characterOf(context.player) ~= nil and run(context.player, params, context) == true
    end
    if preflight then
        definition.preflight = function(context, params)
            return available() and characterOf(context.player) ~= nil and preflight(context, params) == true
        end
    end
    TS.Integrations.RegisterAction(ID, localID, definition)
end

action("give_money", "give money", {
    permission = "talksmith.actions.economy",
    params = { amount = moneyParam },
    preflight = function(context, params)
        local plan = planOf(context)
        plan.balance = plan.balance + params.amount
        return true
    end,
    run = function(player, params)
        return giveMoney(player, params.amount)
    end,
})

action("take_money", "take money", {
    permission = "talksmith.actions.economy",
    dangerous = true,
    params = { amount = moneyParam },
    preflight = function(context, params)
        local plan = planOf(context)
        plan.balance = plan.balance - params.amount
        return plan.balance >= 0
    end,
    run = function(player, params)
        return takeMoney(player, params.amount)
    end,
})

action("give_item", "give item", {
    permission = "talksmith.actions.inventory",
    cost_param = "amount",
    params = { item = itemParam, amount = countParam },
    preflight = planGiveItem,
    run = function(player, params)
        return giveItem(player, params.item, params.amount)
    end,
})

action("take_item", "take item", {
    permission = "talksmith.actions.inventory",
    dangerous = true,
    cost_param = "amount",
    params = { item = itemParam, amount = countParam },
    preflight = planTakeItem,
    run = function(player, params)
        return takeItem(player, params.item, params.amount)
    end,
})

action("set_faction", "set faction", {
    permission = "talksmith.actions.jobs",
    dangerous = true,
    params = { faction = factionParam, whitelist = { type = "boolean" } },
    preflight = planSetFaction,
    run = setFaction,
})

action("set_class", "set class", {
    permission = "talksmith.actions.jobs",
    dangerous = true,
    params = { class = classParam },
    preflight = planSetClass,
    run = function(player, params)
        return setClass(player, params.class)
    end,
})

action("give_flags", "give flags", {
    permission = "talksmith.actions.jobs",
    dangerous = true,
    params = { flags = flagsParam },
    preflight = function(_, params)
        return knownFlags(params.flags)
    end,
    run = function(player, params)
        return changeFlags(player, params.flags, true)
    end,
})

action("take_flags", "take flags", {
    permission = "talksmith.actions.jobs",
    dangerous = true,
    params = { flags = flagsParam },
    preflight = function(_, params)
        return knownFlags(params.flags)
    end,
    run = function(player, params)
        return changeFlags(player, params.flags, false)
    end,
})

action("add_attribute", "add attribute", {
    permission = "talksmith.actions.progression",
    params = {
        attribute = attributeParam,
        amount = { type = "number", required = true, min = 0, max = 1000 },
    },
    preflight = function(_, params)
        return ix.attributes.list[params.attribute] ~= nil
    end,
    run = function(player, params)
        characterOf(player):UpdateAttrib(params.attribute, params.amount)
        return true
    end,
})

action("notify", "notify", {
    safe = true,
    params = { message = { type = "string", required = true, max = 256 } },
    run = function(player, params, context)
        player:Notify(TS.Integrations.ResolveVariables(params.message, context))
        return true
    end,
})

action("set_memory", "set character memory", {
    safe = true,
    params = { key = keyParam, value = { required = true } },
    run = function(player, params)
        return TS.Helix.SetMemory(player, params.key, params.value)
    end,
})

action("clear_memory", "clear character memory", {
    safe = true,
    params = { key = keyParam },
    run = function(player, params)
        return TS.Helix.SetMemory(player, params.key, nil)
    end,
})

TS.Providers.Register("character", ID, {
    integration = ID,
    priority = 100,
    is_ready = function(_, player)
        return characterOf(player) ~= nil
    end,
    get_current = function(_, player)
        return record(characterOf(player))
    end,
    get_all = function(_, player)
        return records(player)
    end,
})

TS.Providers.Register("inventory", ID, {
    integration = ID,
    priority = 100,
    get_item_count = function(_, player, item)
        return itemCount(player, item)
    end,
    can_receive = function(_, player, item, amount)
        return canReceive(player, item, amount)
    end,
    give_item = function(_, player, item, amount)
        return giveItem(player, item, amount)
    end,
    take_item = function(_, player, item, amount)
        return takeItem(player, item, amount)
    end,
})

TS.Providers.Register("currency", ID, {
    integration = ID,
    priority = 100,
    get_balance = function(_, player)
        return balance(player)
    end,
    add = function(_, player, _, amount)
        return giveMoney(player, amount)
    end,
    take = function(_, player, _, amount)
        return takeMoney(player, amount)
    end,
})

local function variable(localID, resolve)
    TS.Integrations.RegisterVariable(ID .. "." .. localID, {
        integration = ID,
        resolve = function(context, argument)
            local character = characterOf(context.player)
            return character and resolve(character, argument, context.player) or ""
        end,
    })
end

for localID, field in pairs({
    name = "name",
    description = "description",
    id = "character_id",
    faction = "faction",
    faction_id = "faction_id",
    class = "class",
    class_id = "class_id",
    money = "money",
}) do
    variable(localID, function(character)
        return record(character)[field]
    end)
end

variable("money_text", function(character)
    local amount = character:GetMoney()
    local currency = ix.currency
    if currency.symbol ~= "" and currency.singular == "dollar" and currency.plural == "dollars" then
        return currency.symbol .. tostring(amount)
    end
    return currency.Get(amount)
end)

variable("flags", function(character)
    return character:GetFlags()
end)

variable("item_count", function(_, argument, player)
    return itemCount(player, argument)
end)

variable("attribute", function(character, argument)
    if not ix.attributes.list[argument] then
        return ""
    end
    return math.Round(tonumber(character:GetAttribute(argument, 0)) or 0, 2)
end)

variable("memory", function(_, argument, player)
    local value = TS.Helix.GetMemory(player, argument)
    return value ~= nil and tostring(value) or ""
end)

function TS.Helix.FillClassCatalog(catalog)
    if not available() then
        return
    end
    local function fill(kind, definitions, describe)
        catalog[kind] = {}
        for index, definition in pairs(definitions or {}) do
            local id, group = describe(definition, index)
            catalog[kind][#catalog[kind] + 1] = {
                id = tostring(id),
                name = tostring(definition.name or id),
                group = tostring(group or "Helix"),
            }
        end
    end
    fill("helix_item", ix.item.list, function(item, id)
        return id, item.category
    end)
    fill("helix_faction", ix.faction.indices, function(faction)
        return faction.uniqueID
    end)
    fill("helix_class", ix.class.list, function(class)
        local faction = ix.faction.indices[class.faction]
        return class.uniqueID, faction and faction.name
    end)
    fill("helix_attribute", ix.attributes.list, function(_, id)
        return id
    end)
end

function TS.Runtime.GetCharacterScope(player)
    local character = available() and characterOf(player)
    return character and ID .. ":" .. tostring(character:GetID()) or nil
end

hook.Add("Talksmith.CanStartDialogue", "Talksmith.HelixCharacter", function(player)
    if not available() then
        return
    end
    if not characterOf(player) or player:IsRestricted() or IsValid(player.ixRagdoll) then
        return false
    end
end)

local function stopFor(reason)
    return function(player)
        if available() and IsValid(player) then
            TS.Runtime.Stop(player, reason)
        end
    end
end

local classPending = setmetatable({}, { __mode = "k" })

hook.Add("PlayerLoadedCharacter", "Talksmith.HelixClass", function(player)
    classPending[player] = available() or nil
end)

hook.Add("PlayerLoadout", "Talksmith.HelixClass", function(player)
    if classPending[player] and available() then
        classPending[player] = nil
        restoreClass(player)
    end
end)

hook.Add("PlayerJoinedClass", "Talksmith.HelixClass", function(player, index)
    local character = available() and characterOf(player)
    local class = character and ix.class.list[index]
    if class and memoryValues(character).class ~= class.uniqueID then
        keepClass(character, nil)
    end
end)

hook.Add("PrePlayerLoadedCharacter", "Talksmith.HelixCharacter", stopFor("character_changed"))
hook.Add("PreCharacterDeleted", "Talksmith.HelixCharacter", stopFor("character_removed"))
hook.Add("OnPlayerRestricted", "Talksmith.HelixCharacter", stopFor("restricted"))
hook.Add("OnCharacterFallover", "Talksmith.HelixCharacter", stopFor("fallover"))
hook.Add("PlayerSpawn", "Talksmith.HelixCharacter", stopFor("respawned"))
