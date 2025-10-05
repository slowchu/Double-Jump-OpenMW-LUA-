-- AirJump (GLOBAL) – spawns one invisible collision pad, can reposition it for a few frames,
-- then cleans it up. OpenMW 0.49 API.

local world = require('openmw.world')
local types = require('openmw.types')
local async = require('openmw.async')
local util  = require('openmw.util')

print('[AJ][G] loaded')

-- Path to your invisible collision mesh (OpenMW COLLADA export, with Collision node)
local PAD_MODEL_PATH = 'meshes/airjump/invis_pad.dae'

-- Cache the runtime record id once per session
local PAD_RECORD_ID = nil
local function ensurePadRecordId()
  if PAD_RECORD_ID then return PAD_RECORD_ID end
  local draft = types.Activator.createRecordDraft({
    name  = 'AirJump Pad',
    model = PAD_MODEL_PATH,
  })
  local rec = world.createRecord(draft)
  PAD_RECORD_ID = rec.id
  print('[AJ][G] created pad record id: ' .. tostring(PAD_RECORD_ID))
  return PAD_RECORD_ID
end

-- Keep a single live pad that we can move for this player
local currentPad = nil
local currentPadScale = 1.0

local function spawnPad(data)
  if not data or not data.x or not data.y or not data.z then
    print('[AJ][G] spawnPad: missing coords'); return false
  end
  local player = world.players and world.players[1]
  if not (player and player:isValid()) then print('[AJ][G] spawnPad: no player'); return false end
  local cell = player.cell
  if not cell then print('[AJ][G] spawnPad: no cell'); return false end

  local recordId = ensurePadRecordId()
  local obj = world.createObject(recordId, 1)
  if not (obj and obj:isValid()) then print('[AJ][G] spawnPad: failed create'); return false end

  currentPad      = obj
  currentPadScale = tonumber(data.scale) or 1.0

  -- Place once at the center Z computed by the player script
  obj:teleport(cell, util.vector3(tonumber(data.x), tonumber(data.y), tonumber(data.z)))
  if currentPadScale ~= 1.0 then obj:setScale(currentPadScale) end

  -- Despawn after lifetime (milliseconds)
  local life = math.max(50, tonumber(data.lifeMs) or 600)
  async:newUnsavableSimulationTimer(life / 1000.0, function()
    if currentPad and currentPad:isValid() then currentPad:remove() end
    currentPad = nil
  end)

  print(string.format('[AJ][G] spawn ok @ (%.2f, %.2f, %.2f), scale=%.2f, life=%dms',
    data.x, data.y, data.z, currentPadScale, life))
  return true
end

-- Reposition the same pad next simulation tick (avoid double-teleport in same frame)
local function updatePadCenter(data)
  if not (currentPad and currentPad:isValid()) then return end
  if not (data and data.x and data.y and data.z) then return end

  local player = world.players and world.players[1]
  if not (player and player:isValid()) then return end
  local cell = player.cell

  local x, y, z = tonumber(data.x), tonumber(data.y), tonumber(data.z)
  async:newUnsavableSimulationTimer(0.0, function()
    if currentPad and currentPad:isValid() then
      currentPad:teleport(cell, util.vector3(x, y, z))
    end
  end)
end

local function clearPad()
  if currentPad and currentPad:isValid() then currentPad:remove() end
  currentPad = nil
end

return {
  interfaceName = 'AirJumpGlobal',
  interface     = { spawnPad = spawnPad, updatePadCenter = updatePadCenter, clearPad = clearPad },
  eventHandlers = {
    AJ_SpawnPad        = function(payload) spawnPad(payload) end,
    AJ_UpdatePadCenter = function(payload) updatePadCenter(payload) end,
    AJ_ClearPad        = function() clearPad() end,
  },
}
