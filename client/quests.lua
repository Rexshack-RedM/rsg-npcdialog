-- Quest journal, on-screen tracker, blips and kill detection.
-- Nothing here decides progress: the server does.
local RSGCore = exports['rsg-core']:GetCoreObject()

local data = { active = {}, completed = {} }
local blips = {}
local reported = {}    -- entity -> true
local journalOpen = false
local trackerOn = GetResourceKvpInt('tracker_off') ~= 1 -- per-player setting (client KVP)

function IsJournalOpen() return journalOpen end

local function localised()
    local out = { active = {}, completed = {} }
    for _, q in ipairs(data.active) do
        local objectives = {}
        for i, o in ipairs(q.objectives) do
            objectives[i] = { label = Text(o.label), current = o.current, count = o.count, done = o.done, open = o.open }
        end
        out.active[#out.active + 1] = {
            id = q.id, name = Text(q.name), description = Text(q.description),
            ready = q.ready and not q.autoComplete, objectives = objectives,
        }
    end
    for _, q in ipairs(data.completed) do
        out.completed[#out.completed + 1] = { id = q.id, name = Text(q.name), times = q.times }
    end
    return out
end

local function lang()
    local out = {}
    for _, k in ipairs({ 'journal', 'subtitle', 'active', 'completed', 'empty', 'abandon', 'abandon_confirm',
        'ready', 'times', 'cancel', 'confirm' }) do
        out[k] = locale('qj_' .. k)
    end
    return out
end

local hidden = false
local function pushTracker()
    SendNUIMessage({
        action = 'tracker', quests = localised().active, lang = { ready = locale('qj_ready') },
        visible = trackerOn and not hidden, max = Config.Quests.TrackerMax, position = Config.Quests.TrackerPosition,
    })
end

local function removeBlips()
    for _, b in ipairs(blips) do
        if DoesBlipExist(b) then RemoveBlip(b) end
    end
    blips = {}
end

local blipSignature = ''
local function refreshBlips()
    local wanted, signature = {}, {}
    for _, q in ipairs(data.active) do
        for _, o in ipairs(q.objectives) do
            if o.coords then
                wanted[#wanted + 1] = { coords = o.coords, label = Text(o.label) }
                signature[#signature + 1] = ('%s:%s:%.1f:%.1f'):format(q.id, o.id, o.coords.x, o.coords.y)
            end
        end
    end
    signature = table.concat(signature, '|')
    if signature == blipSignature then return end
    blipSignature = signature
    removeBlips()
    for _, w in ipairs(wanted) do
        local b = BlipAddForCoords(1664425300, w.coords.x, w.coords.y, w.coords.z)
        SetBlipSprite(b, joaat('blip_ambient_npc'), true)
        SetBlipScale(b, 0.2)
        Citizen.InvokeNative(0x9CB1A1623062F402, b, w.label) -- SetBlipName
        blips[#blips + 1] = b
    end
end

local function apply(view)
    if not view then return end
    data = { active = view.active or {}, completed = view.completed or {} }
    refreshBlips()
    pushTracker()
    if journalOpen then SendNUIMessage({ action = 'journalData', data = localised() }) end
end

RegisterNetEvent('rsg-npcdialog:client:quests', apply)

function ClearQuests()
    data = { active = {}, completed = {} }
    removeBlips()
    blipSignature = ''
    pushTracker()
end

local function request()
    RSGCore.Functions.TriggerCallback('rsg-npcdialog:server:getQuests', apply)
end

RegisterNetEvent('RSGCore:Client:OnPlayerLoaded', function()
    Wait(2000)
    request()
end)

CreateThread(function()
    Wait(2000)
    if LocalPlayer.state.isLoggedIn then request() end
end)

-------------------------------------------------
-- journal
-------------------------------------------------
function CloseJournal()
    if not journalOpen then return end
    journalOpen = false
    SendNUIMessage({ action = 'journalClose' })
    SetUIFocus(false)
end

local function openJournal()
    if journalOpen then return end
    if not LocalPlayer.state.isLoggedIn or IsDialogOpen() or IsEditorOpen() or IsPauseMenuActive() then return end
    local view = RSGCore.Functions.AwaitCallback('rsg-npcdialog:server:getQuests', 5000)
    if not view or journalOpen or IsDialogOpen() or IsEditorOpen() then return end
    apply(view)
    journalOpen = true
    SetUIFocus(true)
    SendNUIMessage({ action = 'journalOpen', data = localised(), lang = lang() })
end

RegisterCommand(Config.Quests.JournalCommand, function() CreateThread(openJournal) end, false)

RegisterCommand(Config.Quests.TrackerCommand, function()
    trackerOn = not trackerOn
    SetResourceKvpInt('tracker_off', trackerOn and 0 or 1)
    pushTracker()
end, false)

-- rebindable in the game's key settings (needs rsg-core 3.5.0+; the command always works)
CreateThread(function()
    pcall(function()
        exports['rsg-core']:RegisterKey('rsgnpcdialog_journal', locale('key_journal'), Config.Quests.JournalKey,
            function() CreateThread(openJournal) end)
    end)
end)

RegisterNUICallback('journalClose', function(_, cb)
    cb('ok')
    CloseJournal()
end)

RegisterNUICallback('journalAbandon', function(body, cb)
    cb('ok')
    RSGCore.Functions.AwaitCallback('rsg-npcdialog:server:abandonQuest', 5000, body.id)
end)

exports('OpenJournal', function() CreateThread(openJournal) end)

-------------------------------------------------
-- hide the tracker behind other screens
-------------------------------------------------
CreateThread(function()
    while true do
        Wait(500)
        local now = IsDialogOpen() or IsEditorOpen() or journalOpen or IsPauseMenuActive() or not LocalPlayer.state.isLoggedIn
        if now ~= hidden then
            hidden = now
            pushTracker()
        end
    end
end)

-------------------------------------------------
-- kill detection: only runs while a kill objective is open
-------------------------------------------------
local function wantedModels()
    local set
    for _, q in ipairs(data.active) do
        for _, o in ipairs(q.objectives) do
            for _, m in ipairs(o.models or {}) do
                set = set or {}
                set[joaat(m) & 0xFFFFFFFF] = true
            end
        end
    end
    return set
end

CreateThread(function()
    local alive = {} -- entity -> true once seen living, so old bodies are never reported
    while true do
        local models = wantedModels()
        if not models then
            alive, reported = {}, {}
            Wait(2000)
        else
            Wait(800)
            local me = PlayerPedId()
            local mount = GetMount(me)
            local pos = GetEntityCoords(me)
            for _, ped in ipairs(GetGamePool('CPed')) do
                if ped ~= me and not reported[ped] and models[GetEntityModel(ped) & 0xFFFFFFFF]
                    and #(pos - GetEntityCoords(ped)) <= Config.Quests.KillRange then
                    if not IsEntityDead(ped) then
                        alive[ped] = true
                    elseif alive[ped] then
                        local killer = GetPedSourceOfDeath(ped)
                        if (killer == me or (mount ~= 0 and killer == mount)) and NetworkGetEntityIsNetworked(ped) then
                            reported[ped] = true
                            TriggerServerEvent('rsg-npcdialog:server:questKill', NetworkGetNetworkIdFromEntity(ped))
                            Wait(800) -- the server accepts one report at a time
                        end
                    end
                end
            end
        end
    end
end)
