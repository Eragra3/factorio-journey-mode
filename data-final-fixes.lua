local raw_cache = {}
local resolving = {}
local chosen_recipes = {}

local recipes_by_result = {}


--------------------------------------------------
-- Keep ingredient-free recipes out of furnaces
--------------------------------------------------

local furnace_categories = {}

for _, furnace in pairs(data.raw.furnace or {}) do
  for _, category in pairs(furnace.crafting_categories or {}) do
    furnace_categories[category] = true
  end
end


local function uses_furnace_category(recipe)
  for _, category in pairs(recipe.categories or {}) do
    if furnace_categories[category] then
      return true
    end
  end

  return false
end


for name, recipe in pairs(data.raw.recipe) do
  if string.sub(name, 1, 13) == "journey-free-" then
    recipe.ingredients = {}

    if recipe.normal then
      recipe.normal.ingredients = {}
    end

    if recipe.expensive then
      recipe.expensive.ingredients = {}
    end

    if uses_furnace_category(recipe) then
      -- Furnaces select recipes from their ingredients. The free clone has no
      -- ingredients, so leave the original recipe available for normal smelting.
      if recipe.categories then
        local categories = {}

        for _, category in pairs(recipe.categories) do
          if not furnace_categories[category] then
            table.insert(categories, category)
          end
        end

        if #categories == 0 then
          recipe.categories = { "crafting" }
        else
          recipe.categories = categories
        end
      else
        recipe.categories = { "crafting" }
      end
    end
  end
end


--------------------------------------------------
-- Recipe helpers and index
--------------------------------------------------

local function get_recipe_ingredients(recipe)
  if recipe.ingredients then
    return recipe.ingredients
  end

  if recipe.normal and recipe.normal.ingredients then
    return recipe.normal.ingredients
  end

  if recipe.expensive and recipe.expensive.ingredients then
    return recipe.expensive.ingredients
  end

  return {}
end


local function get_recipe_results(recipe)
  if recipe.results then
    return recipe.results
  end

  if recipe.normal and recipe.normal.results then
    return recipe.normal.results
  end

  if recipe.expensive and recipe.expensive.results then
    return recipe.expensive.results
  end

  local result_name =
      recipe.result
      or (recipe.normal and recipe.normal.result)
      or (recipe.expensive and recipe.expensive.result)

  if result_name then
    return {
      {
        type = "item",
        name = result_name,
        amount = recipe.result_count
            or (recipe.normal and recipe.normal.result_count)
            or (recipe.expensive and recipe.expensive.result_count)
            or 1
      }
    }
  end

  return {}
end


local function get_recipe_main_product(recipe, results)
  local main_product =
      recipe.main_product
      or (recipe.normal and recipe.normal.main_product)
      or (recipe.expensive and recipe.expensive.main_product)

  if main_product then
    for _, result in pairs(results) do
      if result.name == main_product then
        return result
      end
    end
  end

  return results[1]
end


local function get_recipe_icons(recipe)
  if recipe.icons then
    return table.deepcopy(recipe.icons)
  end

  if recipe.icon then
    return {
      { icon = recipe.icon, icon_size = recipe.icon_size or 64 }
    }
  end

  local result = get_recipe_main_product(
    recipe,
    get_recipe_results(recipe)
  )

  if not result then
    return nil
  end

  local result_type = result.type or "item"
  local proto = data.raw[result_type] and data.raw[result_type][result.name]

  if not proto and result_type == "item" then
    for _, prototypes in pairs(data.raw) do
      if type(prototypes) == "table" then
        local candidate = prototypes[result.name]

        if candidate and candidate.stack_size ~= nil then
          proto = candidate
          break
        end
      end
    end
  end

  if not proto then
    return nil
  end

  if proto.icons then
    return table.deepcopy(proto.icons)
  end

  if proto.icon then
    return {
      { icon = proto.icon, icon_size = proto.icon_size or 64 }
    }
  end

  return nil
end


local function create_free_recipe(name, recipe)
  local free_recipe = table.deepcopy(recipe)
  local has_fluid_product = false

  for _, product in pairs(get_recipe_results(recipe)) do
    if product.type == "fluid" then
      has_fluid_product = true
      break
    end
  end

  free_recipe.name = "journey-free-" .. name
  free_recipe.ingredients = {}

  if free_recipe.normal then
    free_recipe.normal.ingredients = {}
  end

  if free_recipe.expensive then
    free_recipe.expensive.ingredients = {}
  end

  free_recipe.enabled = false
  free_recipe.allow_as_intermediate = true
  free_recipe.allow_intermediates = true

  if uses_furnace_category(free_recipe) then
    local categories = {}

    for _, category in pairs(free_recipe.categories or {}) do
      if not furnace_categories[category] then
        table.insert(categories, category)
      end
    end

    free_recipe.categories =
        #categories > 0 and categories or { "crafting" }
  end

  free_recipe.localised_name =
      { "", "Free ", free_recipe.localised_name or name }

  local icons = get_recipe_icons(recipe)

  if icons then
    free_recipe.icons = icons
    free_recipe.icon = nil
    free_recipe.icon_size = nil
  end

  -- Keep the source category for fluid products; forcing those into crafting
  -- makes otherwise valid recipes fail prototype validation.
  if has_fluid_product then
    free_recipe.categories =
        recipe.categories or { recipe.category or "oil-processing" }
  end

  data:extend({ free_recipe })
end


local recipe_names_missing_free_clones = {}

for name in pairs(data.raw.recipe) do
  if string.sub(name, 1, 13) ~= "journey-free-"
      and not data.raw.recipe["journey-free-" .. name]
  then
    table.insert(recipe_names_missing_free_clones, name)
  end
end

for _, name in ipairs(recipe_names_missing_free_clones) do
  local recipe = data.raw.recipe[name]

  if recipe then
    create_free_recipe(name, recipe)
  end
end


-- Free recipes have no ingredients; keep them out of "Total raw" breakdowns.
for name, recipe in pairs(data.raw.recipe) do
  if string.sub(name, 1, 13) == "journey-free-" then
    recipe.allow_decomposition = false
  end
end


local intermediate_recipes_by_free_recipe = {}
local intermediate_recipes_by_original_recipe = {}
local recipe_names_with_free_clones = {}

for name, recipe in pairs(data.raw.recipe) do
  if string.sub(name, 1, 13) ~= "journey-free-"
      and data.raw.recipe["journey-free-" .. name]
  then
    table.insert(recipe_names_with_free_clones, name)
  end
end


local function has_hand_crafting_category(recipe)
  for _, category in pairs(
    recipe.categories or { recipe.category or "crafting" }
  ) do
    if category == "crafting" then
      return true
    end
  end

  return false
end


for _, name in ipairs(recipe_names_with_free_clones) do
  local recipe = data.raw.recipe[name]
  local free_recipe = data.raw.recipe["journey-free-" .. name]
  local can_be_intermediate = recipe.allow_as_intermediate ~= false

  -- The original remains directly craftable and usable by machines, but won't
  -- be selected for automatic hand-crafting of intermediates.
  recipe.allow_as_intermediate = false
  free_recipe.allow_as_intermediate = true

  if can_be_intermediate and has_hand_crafting_category(recipe) then
    local intermediate_recipe = table.deepcopy(recipe)
    local intermediate_name = "journey-intermediate-" .. name

    while data.raw.recipe[intermediate_name] do
      intermediate_name = intermediate_name .. "-fallback"
    end

    intermediate_recipe.name = intermediate_name
    intermediate_recipe.categories = { "crafting" }
    intermediate_recipe.category = nil
    intermediate_recipe.hidden = true
    intermediate_recipe.allow_as_intermediate = true
    intermediate_recipe.allow_intermediates = true
    intermediate_recipe.allow_decomposition = false

    data:extend({ intermediate_recipe })
    intermediate_recipes_by_free_recipe[free_recipe.name] =
        intermediate_recipe.name
    intermediate_recipes_by_original_recipe[name] =
        intermediate_recipe.name
  end
end


-- Tech-locked originals must unlock their hidden normal-cost fallback too.
for _, technology in pairs(data.raw.technology or {}) do
  local existing_unlocks = {}
  local fallback_unlocks = {}

  for _, effect in pairs(technology.effects or {}) do
    if effect.type == "unlock-recipe" then
      existing_unlocks[effect.recipe] = true

      local fallback_recipe =
          intermediate_recipes_by_original_recipe[effect.recipe]

      if fallback_recipe then
        fallback_unlocks[fallback_recipe] = true
      end
    end
  end

  for fallback_recipe in pairs(fallback_unlocks) do
    if not existing_unlocks[fallback_recipe] then
      technology.effects = technology.effects or {}
      table.insert(technology.effects, {
        type = "unlock-recipe",
        recipe = fallback_recipe
      })
    end
  end
end


-- Apply paired ordering after every recipe clone has been generated.
for name, free_recipe in pairs(data.raw.recipe) do
  if string.sub(name, 1, 13) == "journey-free-" then
    local original_name = string.sub(name, 14)
    local original_recipe = data.raw.recipe[original_name]

    if original_recipe and not uses_furnace_category(original_recipe) then
      local results = get_recipe_results(original_recipe)
      local main_product =
          get_recipe_main_product(original_recipe, results)
      local product_type =
          main_product and (main_product.type or "item")
      local product =
          main_product
          and data.raw[product_type]
          and data.raw[product_type][main_product.name]
      local base_order =
          original_recipe.order
          or (product and product.order)
          or original_name

      free_recipe.subgroup = original_recipe.subgroup
      free_recipe.order = base_order .. "-a[free]"
      original_recipe.order = base_order .. "-b[original]"
    end
  end
end


local function get_product_output_amount(result)
  local amount = result.amount

  if not amount and result.amount_min and result.amount_max then
    amount = (result.amount_min + result.amount_max) / 2
  end

  amount = amount or 1

  local probability = result.independent_probability or 1
  local shared_probability = result.shared_probability

  if shared_probability then
    probability = probability
        * math.max(0, shared_probability.max - shared_probability.min)
  end

  return amount * probability
end


for _, recipe in pairs(data.raw.recipe) do
  if not string.find(recipe.name, "journey") then
    for _, result in pairs(get_recipe_results(recipe)) do
      recipes_by_result[result.name] =
          recipes_by_result[result.name] or {}

      table.insert(
        recipes_by_result[result.name],
        recipe
      )
    end
  end
end


--------------------------------------------------
-- Give items without recipes a free crafting recipe
--------------------------------------------------

local items_with_free_recipes = {}
local items_with_craftable_free_recipes = {}
local fluids_with_free_recipes = {}

local function has_crafting_category(recipe)
  if recipe.hide_from_player_crafting or recipe.hidden then
    return false
  end

  for _, category in pairs(
    recipe.categories or { recipe.category or "crafting" }
  ) do
    if category == "crafting" then
      return true
    end
  end

  return false
end


local function mark_free_recipe_products(recipe)
  local craftable_in_crafting_category =
      has_crafting_category(recipe)
  local result_sets = {
    recipe.results,
    recipe.normal and recipe.normal.results,
    recipe.expensive and recipe.expensive.results
  }

  for _, results in pairs(result_sets) do
    for _, result in pairs(results or {}) do
      local product_type = result.type or "item"

      if product_type == "item" then
        items_with_free_recipes[result.name] = true

        if craftable_in_crafting_category then
          items_with_craftable_free_recipes[result.name] = true
        end
      elseif product_type == "fluid" then
        fluids_with_free_recipes[result.name] = true
      end
    end
  end


  local singular_results = {
    recipe.result,
    recipe.normal and recipe.normal.result,
    recipe.expensive and recipe.expensive.result
  }

  for _, result in pairs(singular_results) do
    if result then
      items_with_free_recipes[result] = true

      if craftable_in_crafting_category then
        items_with_craftable_free_recipes[result] = true
      end
    end
  end
end


for name, recipe in pairs(data.raw.recipe) do
  if string.sub(name, 1, 13) == "journey-free-" then
    mark_free_recipe_products(recipe)
  end
end


for item_name, item in pairs(data.raw.item) do
  if not items_with_craftable_free_recipes[item_name] then
    local recipe_name = "journey-free-item-" .. item_name

    while data.raw.recipe[recipe_name] do
      recipe_name = recipe_name .. "-fallback"
    end


    local free_recipe = {
      type = "recipe",
      name = recipe_name,
      categories = { "crafting" },
      enabled = false,
      ingredients = {},
      results = {
        { type = "item", name = item_name, amount = 1 }
      },
      localised_name = {
        "",
        "Free ",
        item.localised_name or item_name
      }
    }


    local icons = nil

    if item.icons then
      icons = table.deepcopy(item.icons)
    elseif item.icon then
      icons = {
        {
          icon = item.icon,
          icon_size = item.icon_size or 64
        }
      }
    end


    if icons then
      free_recipe.icons = icons
    end


    data:extend({ free_recipe })
    items_with_free_recipes[item_name] = true
    items_with_craftable_free_recipes[item_name] = true
  end
end


--------------------------------------------------
-- Give fluids without recipes a free refinery recipe
--------------------------------------------------

for fluid_name, fluid in pairs(data.raw.fluid) do
  if not fluids_with_free_recipes[fluid_name] then
    local recipe_name = "journey-free-fluid-" .. fluid_name

    while data.raw.recipe[recipe_name] do
      recipe_name = recipe_name .. "-fallback"
    end


    local free_recipe = {
      type = "recipe",
      name = recipe_name,
      categories = { "oil-processing" },
      subgroup = "fluid-recipes",
      order = "0[free-fluid]-" .. (fluid.order or fluid_name),
      enabled = false,
      energy_required = 1,
      allow_as_intermediate = true,
      ingredients = {},
      results = {
        { type = "fluid", name = fluid_name, amount = 100 }
      },
      localised_name = {
        "",
        "Free ",
        fluid.localised_name or fluid_name
      }
    }


    local icons = nil

    if fluid.icons then
      icons = table.deepcopy(fluid.icons)
    elseif fluid.icon then
      icons = {
        {
          icon = fluid.icon,
          icon_size = fluid.icon_size or 64
        }
      }
    end


    if icons then
      free_recipe.icons = icons
    end


    data:extend({ free_recipe })
    fluids_with_free_recipes[fluid_name] = true
  end
end


local signal_f =
    data.raw["virtual-signal"]
    and data.raw["virtual-signal"]["signal-F"]
local free_badge_icon =
    signal_f and signal_f.icon
    or "__base__/graphics/icons/signal/signal_F.png"
local free_badge_icon_size =
    signal_f and signal_f.icon_size or 64

local function add_free_recipe_badge(recipe)
  local icons = get_recipe_icons(recipe)

  if not icons then
    return
  end

  table.insert(icons, {
    icon = free_badge_icon,
    icon_size = free_badge_icon_size,
    scale = 0.38,
    shift = { -18, -18 },
    tint = { r = 0.55, g = 1, b = 0.55, a = 1 }
  })

  recipe.icons = icons
  recipe.icon = nil
  recipe.icon_size = nil
end


for name, recipe in pairs(data.raw.recipe) do
  if string.sub(name, 1, 13) == "journey-free-" then
    add_free_recipe_badge(recipe)
  end
end


local function get_output_amount(recipe, item_name)
  for _, result in pairs(get_recipe_results(recipe)) do
    if result.name == item_name then
      return get_product_output_amount(result)
    end
  end

  return 1
end


local function add_cost(target, source, multiplier)
  for item, amount in pairs(source) do
    target[item] =
        (target[item] or 0)
        + amount * multiplier
  end
end


local function cost_value(cost)
  local value = 0

  for item, amount in pairs(cost) do
    local multiplier = 1

    if item == "uranium-ore" then
      multiplier = 10
    elseif item == "crude-oil" then
      multiplier = 2
    elseif item == "water" then
      multiplier = 0.1
    elseif item == "steam" then
      multiplier = 0.2
    end

    value = value + amount * multiplier
  end

  return value
end


local function get_recipe_energy(recipe)
  return recipe.energy_required
      or (recipe.normal and recipe.normal.energy_required)
      or (recipe.expensive and recipe.expensive.energy_required)
      or 0.5
end


local function get_recipe_categories(recipe)
  return recipe.categories or { "crafting" }
end


--------------------------------------------------
-- Recursive raw calculator
--------------------------------------------------

local function calculate_raw(item_name, as_ingredient)
  -- Free recipes are available as sources for ingredients, but should not
  -- replace the ordinary recipe used to value the item itself.
  if as_ingredient
      and (items_with_free_recipes[item_name]
        or fluids_with_free_recipes[item_name])
  then
    return {}
  end


  if raw_cache[item_name] then
    return raw_cache[item_name]
  end


  -- Prevent infinite loops
  if resolving[item_name] then
    log(
      "Recipe cycle detected: "
      .. item_name
    )

    return {
      [item_name] = 1
    }
  end


  resolving[item_name] = true


  local recipes =
      recipes_by_result[item_name]


  -- No recipe = raw resource
  if not recipes then
    local result = {
      [item_name] = 1
    }

    raw_cache[item_name] = result
    chosen_recipes[item_name] = nil
    resolving[item_name] = nil

    return result
  end


  local best_cost = nil
  local best_value = math.huge
  local best_recipe = nil


  for _, recipe in pairs(recipes) do
    local output =
        get_output_amount(
          recipe,
          item_name
        )


    if output > 0 then
      local current = {}

      for _, ingredient in pairs(
        get_recipe_ingredients(recipe)
      ) do
        local ingredient_cost =
            calculate_raw(
              ingredient.name,
              true
            )

        add_cost(
          current,
          ingredient_cost,
          ingredient.amount / output
        )
      end

      local value = cost_value(current)

      if value < best_value then
        best_value = value
        best_cost = current
        best_recipe = recipe
      end
    end
  end


  resolving[item_name] = nil


  -- Fallback for broken recipes
  if not best_cost then
    best_cost = {
      [item_name] = 1
    }
  end


  raw_cache[item_name] = best_cost
  chosen_recipes[item_name] = best_recipe

  return best_cost
end


--------------------------------------------------
-- Calculate material, time, and structure requirements
--------------------------------------------------

local item_prototypes = {}


for _, prototypes in pairs(data.raw) do
  if type(prototypes) == "table" then
    for item_name, prototype in pairs(prototypes) do
      if type(prototype) == "table"
          and prototype.stack_size ~= nil
      then
        item_prototypes[item_name] = prototype
      end
    end
  end
end


local material_values = {}
local machine_items = {}

for item_name, prototype in pairs(item_prototypes) do
  local raw = calculate_raw(item_name)
  material_values[item_name] = cost_value(raw)

  if prototype.place_result then
    local previous = machine_items[prototype.place_result]

    if not previous or material_values[item_name] < previous then
      machine_items[prototype.place_result] = material_values[item_name]
    end
  end
end


for fluid_name in pairs(data.raw.fluid) do
  local raw = calculate_raw(fluid_name)
  material_values[fluid_name] = cost_value(raw)
end


local machine_cost_by_category = {
  crafting = 0
}

for _, prototypes in pairs(data.raw) do
  if type(prototypes) == "table" then
    for entity_name, machine in pairs(prototypes) do
      if type(machine) == "table" and machine.crafting_categories then
        local machine_cost = machine_items[entity_name]

        if machine_cost then
          for _, category in pairs(machine.crafting_categories) do
            local previous = machine_cost_by_category[category]

            if not previous or machine_cost < previous then
              machine_cost_by_category[category] = machine_cost
            end
          end
        end
      end
    end
  end
end


local function get_structure_cost(recipe)
  local best_cost = math.huge

  for _, category in pairs(get_recipe_categories(recipe)) do
    local cost = machine_cost_by_category[category]

    if cost and cost < best_cost then
      best_cost = cost
    end
  end

  if best_cost == math.huge then
    return 0
  end

  return best_cost
end


local structure_cost_cache = {}
local structure_cost_resolving = {}

local function calculate_structure_cost(item_name)
  if structure_cost_cache[item_name] ~= nil then
    return structure_cost_cache[item_name]
  end


  if structure_cost_resolving[item_name] then
    return 0
  end


  local recipe = chosen_recipes[item_name]

  if not recipe then
    structure_cost_cache[item_name] = 0
    return 0
  end


  structure_cost_resolving[item_name] = true

  local output = math.max(0.001, get_output_amount(recipe, item_name))
  local cost = get_structure_cost(recipe)

  for _, ingredient in pairs(get_recipe_ingredients(recipe)) do
    cost = cost
        + ingredient.amount / output
        * calculate_structure_cost(ingredient.name)
  end


  structure_cost_resolving[item_name] = nil
  structure_cost_cache[item_name] = cost

  return cost
end


local crafting_time_cache = {}
local crafting_time_resolving = {}

local function calculate_crafting_time(item_name)
  if crafting_time_cache[item_name] ~= nil then
    return crafting_time_cache[item_name]
  end


  if crafting_time_resolving[item_name] then
    return 0
  end


  local recipe = chosen_recipes[item_name]

  if not recipe then
    crafting_time_cache[item_name] = 1
    return 1
  end


  crafting_time_resolving[item_name] = true

  local output = math.max(0.001, get_output_amount(recipe, item_name))
  local time = get_recipe_energy(recipe) / output

  for _, ingredient in pairs(get_recipe_ingredients(recipe)) do
    time = time
        + ingredient.amount / output
        * calculate_crafting_time(ingredient.name)
  end


  crafting_time_resolving[item_name] = nil
  crafting_time_cache[item_name] = time

  return time
end


local function get_raw_amount(raw)
  local amount = 0

  for _, count in pairs(raw) do
    amount = amount + count
  end

  return amount
end


local function calculate_item_cost(item_name)
  local raw = calculate_raw(item_name)
  local material_value = cost_value(raw)
  local recipe = chosen_recipes[item_name]

  if not recipe then
    return {
      value = material_value,
      work_per_item = 1,
      raw = raw,
      ingredient_amount = get_raw_amount(raw),
      crafting_time = 1,
      structure_cost = 0
    }
  end


  local ingredient_amount =
      get_raw_amount(raw)
  local crafting_time =
      calculate_crafting_time(item_name)
  local structure_cost =
      calculate_structure_cost(item_name)

  local work_per_item =
      math.max(
        0.1,
        crafting_time
        + material_value * 0.01
        + ingredient_amount * 0.01
        + structure_cost * 0.005
      )


  return {
    value = material_value,
    work_per_item = work_per_item,
    raw = raw,
    ingredient_amount = ingredient_amount,
    crafting_time = crafting_time,
    structure_cost = structure_cost
  }
end


local journey_costs = {}

for item_name in pairs(item_prototypes) do
  journey_costs[item_name] =
      calculate_item_cost(item_name)
end


for fluid_name in pairs(data.raw.fluid) do
  journey_costs[fluid_name] =
      calculate_item_cost(fluid_name)
end


local free_recipes_by_product = {}

for recipe_name, recipe in pairs(data.raw.recipe) do
  if string.sub(recipe_name, 1, 13) == "journey-free-" then
    for _, product in pairs(get_recipe_results(recipe)) do
      local product_type = product.type or "item"

      if product_type == "item" or product_type == "fluid" then
        free_recipes_by_product[product.name] =
            free_recipes_by_product[product.name] or {}

        table.insert(
          free_recipes_by_product[product.name],
          recipe_name
        )
      end
    end
  end
end


--------------------------------------------------
-- Export
--------------------------------------------------

data:extend({
  {
    type = "mod-data",
    name = "journey-cost-data",
    data = journey_costs
  },
  {
    type = "mod-data",
    name = "journey-free-recipe-map",
    data = free_recipes_by_product
  },
  {
    type = "mod-data",
    name = "journey-intermediate-recipe-map",
    data = intermediate_recipes_by_free_recipe
  }
})
