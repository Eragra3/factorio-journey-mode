local Research = {}

local BASE_REQUIREMENT = 10000
local FLUID_REQUIREMENT = 25000 -- One standard storage tank
local DIFFICULTY_MULTIPLIERS = {
  Fast = 0.5,
  Regular = 1,
  Chore = 3,
  Endgame = 10
}
local FIXED_REQUIREMENTS = {
  ["100"] = 100
}

local function get_free_recipe_names(item)
  local recipe_map = prototypes.mod_data["journey-free-recipe-map"]

  local recipe_names = recipe_map and recipe_map.data[item]

  if recipe_names and next(recipe_names) then
    return recipe_names
  end

  -- Some mods name the recipe exactly after its product.
  return { "journey-free-" .. item }
end


function Research.sync_intermediate_recipes(force, item)
  local recipe_map =
      prototypes.mod_data["journey-intermediate-recipe-map"]
  local intermediate_recipes =
      recipe_map and recipe_map.data or {}

  local function sync_recipe(free_recipe_name, intermediate_recipe_name)
    local free_recipe = force.recipes[free_recipe_name]
    local intermediate_recipe = force.recipes[intermediate_recipe_name]
    local original_recipe_name =
        string.sub(free_recipe_name, 14)
    local original_recipe = force.recipes[original_recipe_name]

    if free_recipe and intermediate_recipe and original_recipe then
      intermediate_recipe.enabled =
          original_recipe.enabled and not free_recipe.enabled
    end
  end

  if item then
    for _, free_recipe_name in pairs(get_free_recipe_names(item)) do
      local intermediate_recipe_name =
          intermediate_recipes[free_recipe_name]

      if intermediate_recipe_name then
        sync_recipe(free_recipe_name, intermediate_recipe_name)
      end
    end

    return
  end

  for free_recipe_name, intermediate_recipe_name
      in pairs(intermediate_recipes)
  do
    sync_recipe(free_recipe_name, intermediate_recipe_name)
  end
end


function Research.print_unlocked(item)
  local icon = ""

  local found_icon, icon_tag = pcall(function()
    if prototypes.item[item] then
      return "[img=item/" .. item .. "] "
    elseif prototypes.fluid[item] then
      return "[img=fluid/" .. item .. "] "
    end
  end)

  if found_icon and icon_tag then
    icon = icon_tag
  end


  game.print(
    "[Journey] "
    .. icon
    .. item
    .. " unlocked"
  )
end


function Research.has_recipe(force, item)
  for _, recipe_name in pairs(get_free_recipe_names(item)) do
    if force.recipes[recipe_name] then
      return true
    end
  end

  return false
end


function Research.is_unlocked(force, item)
  local found_recipe = false

  for _, recipe_name in pairs(get_free_recipe_names(item)) do
    local recipe = force.recipes[recipe_name]

    if recipe then
      found_recipe = true

      if not recipe.enabled then
        return false
      end
    end
  end

  return found_recipe
end

function Research.get_force_data(force)
  storage.journey = storage.journey or {}

  storage.journey.forces =
      storage.journey.forces or {}


  storage.journey.forces[force.index] =
      storage.journey.forces[force.index] or {
        progress = {},
        difficulty = "Regular"
      }

  local force_data = storage.journey.forces[force.index]
  force_data.progress = force_data.progress or {}
  force_data.difficulty = force_data.difficulty or "Regular"

  return force_data
end


function Research.get_difficulty(force)
  local difficulty =
      Research.get_force_data(force).difficulty

  return difficulty,
      DIFFICULTY_MULTIPLIERS[difficulty] or 1,
      FIXED_REQUIREMENTS[difficulty]
end


function Research.set_difficulty(force, requested_difficulty)
  local requested =
      string.lower(requested_difficulty or "")

  for difficulty, multiplier in pairs(DIFFICULTY_MULTIPLIERS) do
    if string.lower(difficulty) == requested then
      Research.get_force_data(force).difficulty = difficulty
      return true, difficulty, multiplier
    end
  end


  for difficulty, requirement in pairs(FIXED_REQUIREMENTS) do
    if string.lower(difficulty) == requested then
      Research.get_force_data(force).difficulty = difficulty
      return true, difficulty, 1, requirement
    end
  end

  return false
end


function Research.get_required_count(item_name, force)
  if force then
    local difficulty = Research.get_difficulty(force)
    local fixed_requirement = FIXED_REQUIREMENTS[difficulty]

    if fixed_requirement then
      return fixed_requirement
    end
  end


  local cost_data =
      prototypes.mod_data["journey-cost-data"]

  local item =
      cost_data.data[item_name]

  local base_requirement =
      prototypes.fluid[item_name]
      and FLUID_REQUIREMENT
      or BASE_REQUIREMENT

  local work_per_item =
      item and item.work_per_item or 1

  local difficulty_multiplier = 1

  if force then
    local _, multiplier = Research.get_difficulty(force)
    difficulty_multiplier = multiplier
  end

  return math.max(
    1,
    math.floor(
      base_requirement
      / work_per_item
      * difficulty_multiplier
    )
  )
end


function Research.get_remaining_count(item_name, force)
  local progress =
      Research.get_force_data(force).progress[item_name] or 0

  return math.max(
    0,
    Research.get_required_count(item_name, force) - progress
  )
end


function Research.get_estimated_ticks(force, item_name)
  local force_data = Research.get_force_data(force)
  local progress = force_data.progress[item_name] or 0
  local required = Research.get_required_count(item_name, force)

  force_data.estimate_tracking =
      force_data.estimate_tracking or {}

  local tracking = force_data.estimate_tracking[item_name]

  if not tracking then
    force_data.estimate_tracking[item_name] = {
      progress = progress,
      tick = game.tick
    }

    return nil
  end


  local progress_gained = progress - tracking.progress
  local ticks_elapsed = game.tick - tracking.tick
  local remaining = required - progress

  if progress_gained <= 0 or ticks_elapsed <= 0 or remaining <= 0 then
    return nil
  end


  return remaining * ticks_elapsed / progress_gained
end

function Research.unlock_item(force, item)
  local unlocked = false

  for _, recipe_name in pairs(get_free_recipe_names(item)) do
    local recipe = force.recipes[recipe_name]

    if recipe then
      recipe.enabled = true
      unlocked = recipe.enabled or unlocked
    end
  end

  Research.sync_intermediate_recipes(force, item)

  return unlocked
end

function Research.add_progress(force, item, amount)
  local data = Research.get_force_data(force)


  if Research.is_unlocked(force, item) then
    return false, false
  end


  local required =
      Research.get_required_count(item, force)


  local previous_progress =
      data.progress[item] or 0

  local new_progress =
      math.min(previous_progress + amount, required)

  data.progress[item] = new_progress
  local progress_changed =
      new_progress ~= previous_progress
  local unlocked = false


  if data.progress[item] >= required then
    unlocked = Research.unlock_item(force, item)

    if unlocked and previous_progress < required then
      Research.print_unlocked(item)
    end
  end


  return progress_changed, unlocked
end

return Research
