-- AirJump (PLAYER) – press your AirJump key mid-air to spawn a thin collision pad
-- under your feet. We keep the pad under you until contact, and we "buffer" the
-- Jump press before you land, then hold it after contact so the jump always fires.
-- OpenMW 0.49 API.

local core   = require('openmw.core')
local self   = require('openmw.self')
local types  = require('openmw.types')
local input  = require('openmw.input')

-- === Tunables (your mesh is 45×45×10 at scale=1) ============================
local ACTION_KEY                   = 'AirJump' -- custom action id (bind in Controls → Custom)
local FEET_OVERLAP                 = 0.03      -- how far the pad intrudes into your feet (world units)
local PAD_SCALE                    = 1.0       -- you sized it in Blender; no runtime scaling
local PAD_LIFE_MS                  = 700       -- pad lifetime (ms)
local MIN_AIRBORNE_TICKS           = 2         -- ignore the take-off frames
local PAD_HALF_THICK_AT_SCALE1     = 5.0       -- half of pad thickness at scale=1 (10/2)

-- Timing: ensure we press Jump across the "grounding" moment
local TRACK_PAD_FRAMES_MAX         = 20        -- how long we keep pad tracking your feet
local JUMP_BUFFER_BEFORE_FRAMES    = 16        -- hold Jump BEFORE contact (so it's down on landing)
local JUMP_HOLD_AFTER_FRAMES       = 12        -- keep holding AFTER contact for a clean takeoff

-- === Input registration (0.49 requires a non-empty `key`) ===================
input.registerAction{
  key          = ACTION_KEY,
  type         = input.ACTION_TYPE.Boolean,
  l10n         = 'AirJump',
  name         = 'Air Jump',
  description  = 'Perform a mid-air jump by dropping a brief invisible pad.',
  defaultValue = false,
}

-- === State ==================================================================
local prevDown        = false
local airborneTicks   = 0
local usedThisAir     = false

local armedForJump    = false     -- pad tracking active, waiting to ground
local trackFramesLeft = 0         -- remaining frames to keep the pad under us

local bufBefore       = 0         -- Jump pressed BEFORE ground
local holdAfter       = 0         -- Jump pressed AFTER ground

-- === Helpers ================================================================
local function isGrounded()  return types.Actor.isOnGround(self)  end
local function isSwimming()  return types.Actor.isSwimming(self)  end

-- Player feet (world AABB bottom)
local function feetBottomZ()
  local bb = self:getBoundingBox()
  return bb.center.z - bb.halfSize.z
end

-- Compute pad center so its TOP = feet + overlap
local function computePadCenterZ()
  local topZ    = feetBottomZ() + FEET_OVERLAP
  local centerZ = topZ - (PAD_HALF_THICK_AT_SCALE1 * PAD_SCALE)
  return centerZ
end

local function spawnPadUnderFeet()
  local pos = self.position
  core.sendGlobalEvent('AJ_SpawnPad', {
    x      = pos.x,
    y      = pos.y,
    z      = computePadCenterZ(),
    scale  = PAD_SCALE,
    lifeMs = PAD_LIFE_MS,
  })
  -- Track and buffer jump across landing
  armedForJump    = true
  trackFramesLeft = TRACK_PAD_FRAMES_MAX
  bufBefore       = JUMP_BUFFER_BEFORE_FRAMES  -- start holding Jump immediately
  usedThisAir     = true                       -- one air-jump per airtime
end

local function trackPadUnderFeet()
  if not armedForJump then return end
  local pos = self.position
  core.sendGlobalEvent('AJ_UpdatePadCenter', {
    x = pos.x,
    y = pos.y,
    z = computePadCenterZ(),
  })
end

-- === Main loop ==============================================================
return {
  engineHandlers = {
    onFrame = function(dt)
      -- read input (rising edge)
      local down        = input.getBooleanActionValue(ACTION_KEY) or false
      local justPressed = down and not prevDown
      prevDown = down

      -- apply buffered Jump presses
      if bufBefore > 0 then
        self.controls.jump = true
        bufBefore = bufBefore - 1
      end
      if holdAfter > 0 then
        self.controls.jump = true
        holdAfter = holdAfter - 1
      end

      -- finish armed jump once grounded; keep holding for a few frames
      if armedForJump then
        trackPadUnderFeet()
        if isGrounded() then
          armedForJump = false
          holdAfter    = math.max(holdAfter, JUMP_HOLD_AFTER_FRAMES)
        else
          trackFramesLeft = trackFramesLeft - 1
          if trackFramesLeft <= 0 then
            armedForJump = false -- timeout; pad will auto-despawn
          end
        end
      end

      -- grounded/swimming resets
      if isGrounded() then
        airborneTicks = 0
        if holdAfter == 0 and bufBefore == 0 then
          usedThisAir = false
        end
        return
      end
      if isSwimming() then return end

      -- now airborne
      airborneTicks = airborneTicks + 1
      if usedThisAir or airborneTicks < MIN_AIRBORNE_TICKS then return end

      if justPressed then
        spawnPadUnderFeet()
      end
    end,
  },
}
