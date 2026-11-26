# rsg-npcdialog 3.0.0 — Documentation

## Contents
1. Architecture
2. Dialog format
3. Exports
4. Events
5. Actions and custom conditions
6. Saving
7. Security model
8. Database schema
9. Server owner how-tos
10. Troubleshooting
11. Quests

## 1. Architecture
| File | Purpose |
|---|---|
| `shared/config.lua` | Settings and named actions |
| `shared/npcs.lua` | File-defined NPCs |
| `server/validate.lua` | Cleans and checks every NPC definition |
| `server/database.lua` | Tables, editor NPCs, progress cache |
| `server/engine.lua` | Requirements, costs, rewards |
| `shared/quests.lua` | File-defined quests |
| `server/quests.lua` | Quest registry, progress, rewards, kill checks |
| `client/quests.lua` | Journal, tracker, blips, kill watching |
| `server/main.lua` | Registry, conversation sessions, exports |
| `server/admin.lua` | Editor command, save and delete |
| `client/main.lua` | Peds, blips, targeting |
| `client/dialog.lua` | Camera, conversation UI, NUI focus |
| `client/admin.lua` | Editor bridge and rsg-gizmo placement |
| `html/` | Conversation, journal, tracker, editor and preview UI |

NPCs come from three sources: `config` (files), `export` (other resources) and `db` (editor). IDs are unique across all three. Clients only receive an NPC's name, model, position, scenario, blip and talk distance. Dialog lines are sent one at a time.

## 2. Dialog format
Text starting with `@` is a locale key from `locales/*.json`. Anything else is shown as written. IDs, node names, flags and condition names use letters, numbers, `_` and `-` (max 50).

### NPC
| Field | Required | Notes |
|---|---|---|
| `id`, `name`, `model`, `coords`, `start`, `nodes` | yes | `coords` is `vector4(x, y, z, heading)` using a character's standing position (the ped spawns 1.0 lower) |
| `title` | no | Subtitle under the name |
| `scenario` | no | e.g. `WORLD_HUMAN_SMOKE` |
| `distance` | no | Talk distance, 1.0 to 10.0 |
| `enabled` | no | `false` hides the NPC |
| `blip` | no | `{ enabled = true, sprite = 'blip_ambient_npc' }` |
| `requires` | no | Needed to talk at all |
| `starts` | no | `{ { node = 'x', requires = {...} } }`, first match replaces `start` |

Up to 100 nodes. Each node is `{ text = '...', choices = {...} }` with up to 9 choices. Other lists hold up to 30 entries.

### Choice
| Field | Notes |
|---|---|
| `label` | Required |
| `id` | Required with `once` or `cooldown`. Keep it stable: saved progress uses `npc:node:id` |
| `next` | Next node. Leave out to end the conversation |
| `requires` | See below |
| `lock` | `'hide'` (default) or `'show'` (greyed out with the reason) |
| `once` | Disappears after use, per character |
| `cooldown` | Seconds, per character, survives restarts |
| `repeatable` | Allows a reward with no `once` or `cooldown` |
| `cost` | `{ money = { { type, amount } }, items = { { name, amount } } }` |
| `reward` | `money`, `items`, `skillXP = { { skill, amount } }`, `honor = n`, `standing = { { region, amount } }` |
| `setFlags`, `clearFlags` | Lists of flag names (clear runs before set) |
| `action` | Name from `Config.Actions` or `RegisterAction` |
| `startQuest` | Quest ID. The reply is only available when the quest can be taken |
| `turnInQuest` | Quest ID. The reply is only available when the quest is ready. Can't be combined with `startQuest`; its own reward needs no `once` or `cooldown` |

Money types: `cash`, `bank`, `gold`, `bloodmoney`. `bank` is the legacy rsg-core account type.

### Requirements (all must pass)
```lua
requires = {
    job = { vallaw = 2 },              -- current job : minimum grade (any one listed)
    anyJob = { doctor = 0 },           -- any held job : minimum grade (any one listed)
    quests = { { id = 'my_fishing', state = 'completed' } },
    gang = { odriscoll = 0 },
    onduty = true,
    items = { { name = 'bread', amount = 1 } },  -- checked, not taken
    money = { { type = 'cash', amount = 5 } },   -- checked, not taken
    flags = { 'met_sheriff' },
    notFlags = { 'banned' },
    skills = { { skill = 'hunting', level = 5 } },
    honor = { min = 0, max = 100 },
    standing = { { region = 'valentine', min = 10 } },
    custom = { { name = 'owns_horse', arg = 'any' } },
}
```
`job` checks the player's **current** job. `anyJob` checks every job they hold through rsg-core `HasPlayerJob`. Skill keys come from rsg-skills and region keys from rsg-reputation.

Quest states: `available` (can be taken now, ignoring the active limit), `active` (includes ready), `ready`, `completed` (at least once, including repeatable quests), `notcompleted`. If quest progress can't be loaded, these fail.

On save, the editor checks item, job, gang, skill, region, quest, NPC, line and reply names. A list that is unavailable (for example, rsg-skills not running) isn't checked. File and export definitions are checked for shape only.

## 3. Exports
### Server
| Export | Returns | Notes |
|---|---|---|
| `RegisterNPC(def)` | `true, id` or `false, error` | Owned by the calling resource; calling again replaces it. Removed when that resource stops |
| `RemoveNPC(id)` | boolean | Only your own NPCs |
| `OpenDialog(src, npcId, node?)` | boolean | Skips the NPC position check; the player must then stay within 5m of where they were. `requires` still applies |
| `CloseDialog(src)` | – | |
| `RegisterAction(name, function(src, npcId))` | boolean | |
| `RegisterCondition(name, function(src, arg, npcId))` | boolean | Return `true`, or `false, 'reason'` |
| `HasFlag(src, flag)` | boolean | |
| `SetFlag(src, flag)` / `ClearFlag(src, flag)` | boolean | Online players |
| `ResetProgress(citizenid, npcId?)` | boolean | With `npcId`: clears that NPC's once and cooldown records. Without: clears everything, including flags and quest progress |
| `RegisterQuest(def)` | `true, id` or `false, error` | Owned by the caller; removed when it stops |
| `RemoveQuest(id)` | boolean | Only your own quests. Saved progress is kept |
| `StartQuest(src, id)` | `ok, reason` | Applies requirements, cooldown and active limit |
| `AbandonQuest(src, id)` | boolean | |
| `CompleteQuest(src, id)` | `ok, reason` | The quest must be active and ready. Takes delivery items and gives rewards |
| `AddQuestProgress(src, questId, objectiveId, amount?)` | boolean | `custom` objectives only |
| `GetQuestState(src, id)` | string or nil | `available`, `active`, `ready`, `completed`, `cooldown`, `locked` |

Export functions that touch progress may wait for the database, so call them from an event or thread. If rsg-npcdialog restarts, other resources must register their NPCs, actions and conditions again.

### Client
| Export | Notes |
|---|---|
| `Open(npcId)` | Normal distance checks apply. Call from a thread |
| `IsOpen()` | boolean |
| `Close()` | |
| `OpenJournal()` | Opens the quest journal |

## 4. Events
| Event | Side | Arguments |
|---|---|---|
| `rsg-npcdialog:server:opened` | server (local) | `src, npcId` |
| `rsg-npcdialog:server:choice` | server (local) | `src, npcId, nodeId, choiceId` after a reply is accepted |
| `rsg-npcdialog:client:opened` / `closed` | client (local) | `npcId` |
| `rsg-npcdialog:server:questStarted` | server (local) | `src, questId` |
| `rsg-npcdialog:server:questCompleted` | server (local) | `src, questId` |
| `rsg-npcdialog:server:questAbandoned` | server (local) | `src, questId` |

Callbacks and net events with other names are internal.

## 5. Actions and custom conditions
```lua
-- shared/config.lua
Config.Actions = {
    open_shop = { side = 'client', event = 'my-shop:client:open', args = { shop = 'valentine' } },
    start_job = { side = 'server', event = 'my-job:server:start' },
}
```
- `client` receives `(npcId, args)`.
- `server` receives `(src, npcId, args)`. Use `AddEventHandler`, **not** `RegisterNetEvent`, or players could trigger it themselves.

```lua
exports['rsg-npcdialog']:RegisterCondition('has_clean_record', function(src, arg)
    local ok = exports['my-records']:IsClean(src) -- your own check
    return ok == true, 'Come back when your name is clean.'
end)
```
The editor lists actions and registered custom conditions. A choice whose action is not registered is unavailable.

An action runs after costs and rewards. If it opens another UI, put it on a choice with no `next`.

## 6. Saving
- Editor NPCs are stored as JSON in `rsg_npcdialog_npcs` and apply to everyone immediately. Saving an NPC ends conversations with it.
- Flags, one-time replies and cooldowns are saved per `citizenid` as they happen.
- If progress cannot be loaded, conversations are refused rather than treated as empty.

## 7. Security model
**Checked by this resource**
- The server holds each player's current node. Clients send only a session number and a reply position.
- Every reply re-checks distance, dead or cuffed state, requirements, once and cooldown.
- Only one reply per player can be processed at a time, with a rate limit.
- Costs and rewards come from the server's copy. Items are validated before anything is taken. If removing a cost or adding an item fails, earlier steps are undone. A refunded unique item does not keep its old metadata.
- Skill XP and reputation are awarded after that step.
- Editor callbacks check permission every time, validate the whole definition, cap values with `Config.Limits`, and log saves and deletes through rsg-log.
- Editor users can only choose registered actions.
- Missing optional resources or conditions count as "not met".

**Your responsibility**
- Anyone with `Config.AdminPermission` can create dialogs that give money and items, within `Config.Limits` per reply. Only grant it to trusted staff.
- Validate anything your actions do (job, ownership, limits).
- A `cost` plus `repeatable` reward is a trade: check it can't be turned into profit elsewhere.
- Skill XP or reputation rewards need `once`, `cooldown` or `repeatable` too.

## 8. Database schema
See `install.sql`.
| Table | Columns |
|---|---|
| `rsg_npcdialog_npcs` | `id` (PK), `data`, `updated_by`, `updated_at` |
| `rsg_npcdialog_progress` | `citizenid`, `kind` (`flag`, `once`, `cd`), `name`, `value` (cooldowns store the expiry time); PK is the first three |
| `rsg_npcdialog_quests` | `id` (PK), `data`, `updated_by`, `updated_at` |
| `rsg_npcdialog_quest_progress` | `citizenid`, `quest_id`, `data` (JSON); PK is the first two |

## 9. Server owner how-tos
- **Move the camera:** change `Config.Camera.offset` (right, forward, up) and `lookAt`.
- **Disable the example:** set `enabled = false` in `shared/npcs.lua`.
- **Reset a conversation:** call `ResetProgress(citizenid, npcId)`, and `ClearFlag` for its flags.
- **Add a translated NPC:** add keys to all 11 locale files and use `@key` text.

## 10. Troubleshooting
A reply with no `next` ends the conversation straight away, so put any final words on their own line with a goodbye reply. The conversation box has a fixed size (`.dlg` and `.dlg .speech` in `html/style.css`); longer text and reply lists scroll. Replies show three to a row, with two rows visible.

| Symptom | Check |
|---|---|
| NPC missing | `enabled`, coords, spawn distance, F8 for an invalid model, server console for a validation error |
| No target option | rsg-target is started; you are within the talk distance |
| "That did not work" | Database errors in the console; unknown item names |
| Reply always locked | Optional resource started; skill, region, action and condition names |
| Editor won't open | Your permission matches `Config.AdminPermission`; no conversation is open |
| Save rejected | The message names the node or field |
| Placement fails | rsg-gizmo is started; the model name is valid; stay within `Config.PlaceDistance` |
| NPC floats or sinks | Adjust `z`; coords are a standing position, not ground height |

## 11. Quests
Quests come from `shared/quests.lua`, `RegisterQuest` or the editor. File and export quests are read-only in the editor.

### Format
| Field | Notes |
|---|---|
| `id`, `name`, `objectives` | Required. 1 to 10 objectives |
| `description` | Shown in the journal |
| `enabled` | `false` hides the quest |
| `ordered` | Only the first unfinished objective can progress |
| `autoComplete` | Completes as soon as it is ready. Not allowed with `deliver` objectives |
| `repeatable`, `cooldown` | `cooldown` (seconds) is required when repeatable, at least `MinRepeatCooldown` |
| `requires` | Same format as dialog requirements |
| `reward` | Same format as dialog rewards |

Every objective has `id`, `type`, `label` and usually `count` (default 1).

| Type | Extra fields | How it counts |
|---|---|---|
| `deliver` | `item` | Counts what is carried. Taken when the quest is completed |
| `visit` | `coords`, `radius` (1-200, default 5), `blip` (default true) | Checked on the server every `TickMs`. Count is always 1 |
| `talk` | `npc`, `node?`, `choice?` | Opening the NPC; or reaching `node`; or picking reply `choice` of `node` (use the reply's `id`) |
| `kill` | `models` | Ped model names. One body counts once, for one objective |
| `custom` | none | Added with `AddQuestProgress` |

Talk progress only counts after the quest is active, so a reply that starts a quest doesn't also complete its talk objective.

### Turning in
A `turnInQuest` reply applies its own cost and reward together with the delivery items and quest reward in one step. If anything fails (for example, no inventory space) earlier steps are undone and the quest stays ready. Skill XP and reputation follow. Auto-complete quests that can't pay out tell the player once and keep trying.

### Abandoning and repeats
Abandoning loses objective progress but keeps completion history, so it can't skip a cooldown. Removing or disabling a quest hides it but keeps saved progress. If you reuse a quest ID, old progress applies to it, so use new IDs for new quests. Changing objective IDs resets their progress.

### Journal, tracker and blips
The client receives only the character's active and completed quests. The tracker hides while other UI is open, and each player's on/off choice is saved with client KVP. Visit objectives with `blip` show a map blip while open.

### Security
- All progress and rewards are decided on the server.
- For kills, the client only sends a network ID. The server checks it is an existing, dead, non-player ped with a listed model, within `KillRange`, not counted before, with a per-player rate limit. With `CheckKiller`, a body is rejected when the server knows a different killer.
- **Limits:** the server can't always tell who killed a ped, so a cheater could claim another player's or a world kill nearby, or spawn and kill peds. Keep rewards for kill quests modest and give repeatable ones a sensible cooldown. Kills only count for networked peds.
- `visit` uses the server's view of the player's position. It can't detect a teleport cheat.
- `AddQuestProgress` and the other exports trust the calling resource. Validate before calling them.
- Editor users can create quests with rewards up to `Config.Limits`.

### Quest troubleshooting
| Symptom | Check |
|---|---|
| Start reply missing | Quest enabled, requirements, cooldown, one-time already done |
| "Too many active quests" | `Config.Quests.MaxActive` |
| Kill not counted | Model name; the ped is networked; objective is open (ordered quests); stay near the body |
| Visit not counted | Coords and radius; dead players don't count; wait one tick |
| No tracker | `/questhud`; another UI may be open |
| Hand-in greyed out or hidden | All objectives met and items carried |

Support: https://rexshack.tebex.store
