local TS = Talksmith
local ID = "nmoney2"

local WALLET = { value = "WalletMoney", folder = "wallet" }
local BANK = { value = "BankMoney", folder = "bank" }

TS.Integrations.Register(ID, {
    name = "nMoney2",
    category = "economy",
    priority = 75,
    capabilities = { "currency" },
    detect = function()
        return NMONEY2_MAXVALUE ~= nil and istable(nMoneyServerSettings), "nMoney2"
    end,
})

local function dataFile(player, place)
    return "nmoney2/" .. place.folder .. "/" .. string.Replace(player:SteamID(), ":", "") .. ".txt"
end

local function read(player, place)
    local value = tonumber(player:GetNWString(place.value))
    if not value and not player:IsBot() then
        value = tonumber(file.Read(dataFile(player, place), "DATA") or "")
    end
    return math.max(0, math.floor(value or 0))
end

local function write(player, place, value)
    local text = string.format("%.0f", value)
    player:SetNWString(place.value, text)
    if not player:IsBot() then
        file.Write(dataFile(player, place), text)
    end
end

local function walletRoom(player)
    local limit = math.floor(tonumber(nMoneyServerSettings.MAX_WALLET_MONEY) or 5000)
    return math.max(0, limit - read(player, WALLET))
end

local function balance(player)
    return read(player, WALLET) + read(player, BANK)
end

local function canGive(player, value)
    local bankRoom = math.max(0, (tonumber(NMONEY2_MAXVALUE) or math.huge) - read(player, BANK))
    return value <= walletRoom(player) + bankRoom
end

local function give(player, value)
    if not canGive(player, value) then return false end
    local cash = math.min(value, walletRoom(player))
    if cash > 0 then write(player, WALLET, read(player, WALLET) + cash) end
    if value > cash then write(player, BANK, read(player, BANK) + value - cash) end
    return true
end

local function take(player, value)
    if balance(player) < value then return false end
    local cash = math.min(value, read(player, WALLET))
    if cash > 0 then write(player, WALLET, read(player, WALLET) - cash) end
    if value > cash then write(player, BANK, read(player, BANK) - (value - cash)) end
    return true
end

local amount = { type = "number", required = true, integer = true, min = 1, max = 1000000 }

TS.Integrations.RegisterCondition(ID, "has_money", {
    name = "nMoney2: has money",
    params = { amount = amount },
    run = function(context, params)
        return balance(context.player) >= params.amount
    end,
})

TS.Integrations.RegisterAction(ID, "give_money", {
    name = "nMoney2: give money",
    permission = "talksmith.actions.economy",
    params = { amount = amount },
    preflight = function(context, params)
        return canGive(context.player, params.amount)
    end,
    run = function(context, params)
        return give(context.player, params.amount)
    end,
})

TS.Integrations.RegisterAction(ID, "take_money", {
    name = "nMoney2: take money",
    dangerous = true,
    permission = "talksmith.actions.economy",
    params = { amount = amount },
    preflight = function(context, params)
        return balance(context.player) >= params.amount
    end,
    run = function(context, params)
        return take(context.player, params.amount)
    end,
})

TS.Providers.Register("currency", ID, {
    integration = ID,
    priority = 75,
    get_balance = function(_, player)
        return balance(player)
    end,
    add = function(_, player, _, value)
        return give(player, value)
    end,
    take = function(_, player, _, value)
        return take(player, value)
    end,
})

local function variable(name, resolve)
    TS.Integrations.RegisterVariable("nmoney2." .. name, {
        integration = ID,
        resolve = function(context)
            return resolve(context.player)
        end,
    })
end

variable("money", balance)
variable("wallet", function(player) return read(player, WALLET) end)
variable("bank", function(player) return read(player, BANK) end)
