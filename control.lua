local Research = require("lib.research")

local pending_journey_gui_updates = {}
local flush_pending_journey_gui_updates
local startup_journey_recheck_pending = true


local function queue_journey_gui_item_update(force, item)
  local update =
      pending_journey_gui_updates[force.index]

  if not update then
    update = {
      full = false,
      items = {}
    }

    pending_journey_gui_updates[force.index] = update
  end

  if not update.full then
    update.items[item] = true
  end
end


local function queue_journey_gui_full_update(force)
  pending_journey_gui_updates[force.index] = {
    full = true,
    items = {}
  }
end


local function recheck_force_progress(force)
  local data = Research.get_force_data(force)
  local unlocked_count = 0

  for item, progress in pairs(data.progress) do
    if not Research.is_unlocked(force, item)
        and progress >= Research.get_required_count(item, force)
    then
      local unlocked = Research.unlock_item(force, item)

      if unlocked then
        unlocked_count = unlocked_count + 1
        Research.print_unlocked(item)
      end
    end
  end

  Research.sync_intermediate_recipes(force)

  if unlocked_count > 0 then
    queue_journey_gui_full_update(force)
  end

  return unlocked_count
end


commands.add_command(
  "journey_research",
  "Add research progress. Parameters: <item-or-fluid> <integer-amount>",
  function(command)
    local player =
        game.get_player(command.player_index)

    if not player then
      return
    end


    local item = command.parameter:match("^(%S+)")

    local amount =
        tonumber(
          command.parameter:match("%S+ (%d+)")
        )


    if not item or not amount then
      player.print(
        "Usage: /journey_research <item-or-fluid> <integer-amount>"
      )
      return
    end


    local progress_changed, unlocked =
        Research.add_progress(
          player.force,
          item,
          amount
        )

    if progress_changed or unlocked then
      queue_journey_gui_item_update(player.force, item)
    end


    player.print(
      "Researched "
      .. item
      .. " +"
      .. amount
    )
  end
)


commands.add_command(
  "journey_difficulty",
  "Show current difficulty or set it with [Fast|Regular|Chore|Endgame|100]",
  function(command)
    local player =
        game.get_player(command.player_index)

    if not player then
      return
    end


    local requested =
        command.parameter
        and command.parameter:match("^%s*(%S+)")

    if not requested then
      local difficulty, multiplier, fixed_requirement =
          Research.get_difficulty(player.force)

      local setting_description =
          fixed_requirement
          and (" (" .. fixed_requirement .. " per item/fluid)")
          or (" (x" .. multiplier .. ")")

      player.print(
        "Journey difficulty: "
        .. difficulty
        .. setting_description
        .. ". Usage: /journey_difficulty [Fast|Regular|Chore|Endgame|100]"
      )

      return
    end


    local changed, difficulty, multiplier, fixed_requirement =
        Research.set_difficulty(player.force, requested)

    if not changed then
      player.print(
        "Usage: /journey_difficulty [Fast|Regular|Chore|Endgame|100]"
      )

      return
    end


    local data =
        Research.get_force_data(player.force)

    for item, progress in pairs(data.progress) do
      if not Research.is_unlocked(player.force, item)
          and progress >= Research.get_required_count(item, player.force)
      then
        Research.unlock_item(player.force, item)
        Research.print_unlocked(item)
      end
    end

    queue_journey_gui_full_update(player.force)


    local setting_description =
        fixed_requirement
        and (" (" .. fixed_requirement .. " per item/fluid)")
        or (" (x" .. multiplier .. ")")

    player.print(
      "Journey difficulty set to "
      .. difficulty
      .. setting_description
      .. "."
    )
  end
)


commands.add_command(
  "journey_recheck",
  "Re-check stored progress and unlock completed items. No parameters.",
  function(command)
    local player =
        game.get_player(command.player_index)

    if not player then
      return
    end


    local unlocked_count =
        recheck_force_progress(player.force)


    player.print(
      "Journey recheck complete. Unlocked "
      .. unlocked_count
      .. " item(s)."
    )
  end
)


-- Chest handler


local function get_research_chests()
  storage.research_chests =
      storage.research_chests or {}

  return storage.research_chests
end


local function get_research_fluid_tanks()
  storage.research_fluid_tanks =
      storage.research_fluid_tanks or {}

  return storage.research_fluid_tanks
end


script.on_init(function()
  storage.research_chests = {}
  storage.research_fluid_tanks = {}

  for _, force in pairs(game.forces) do
    Research.sync_intermediate_recipes(force)
  end
end)


script.on_configuration_changed(function()
  storage.research_chests =
      storage.research_chests or {}
  storage.research_fluid_tanks =
      storage.research_fluid_tanks or {}


  for _, force in pairs(game.forces) do
    local data = Research.get_force_data(force)

    for item, progress in pairs(data.progress) do
      if progress >= Research.get_required_count(item, force) then
        Research.unlock_item(force, item)
      end
    end

    Research.sync_intermediate_recipes(force)
    queue_journey_gui_full_update(force)
  end
end)


script.on_event(
  {
    defines.events.on_research_finished,
    defines.events.on_force_created
  },
  function(event)
    local force =
        event.force
        or (event.research and event.research.force)

    if force then
      Research.sync_intermediate_recipes(force)
    end
  end
)


script.on_event(
  {
    defines.events.on_built_entity,
    defines.events.on_robot_built_entity
  },
  function(event)
    local entity = event.entity

    if entity.name == "journey-research-chest" then
      local chests = get_research_chests()

      chests[entity.unit_number] = entity
    elseif entity.name == "journey-research-fluid-tank" then
      local tanks = get_research_fluid_tanks()

      tanks[entity.unit_number] = entity
    end
  end
)


script.on_event(
  defines.events.on_entity_died,
  function(event)
    local entity = event.entity

    if entity.name == "journey-research-chest" then
      local chests = get_research_chests()

      chests[entity.unit_number] = nil
    elseif entity.name == "journey-research-fluid-tank" then
      local tanks = get_research_fluid_tanks()

      tanks[entity.unit_number] = nil
    end
  end
)


script.on_nth_tick(
  60,
  function()
    if startup_journey_recheck_pending then
      startup_journey_recheck_pending = false

      for _, force in pairs(game.forces) do
        recheck_force_progress(force)
      end
    end

    local chests = get_research_chests()

    for id, chest in pairs(chests) do
      if not chest.valid then
        chests[id] = nil
      else
        local inventory =
            chest.get_inventory(
              defines.inventory.chest
            )


        if inventory then
          for _, item in pairs(
            inventory.get_contents()
          ) do
            if not Research.is_unlocked(chest.force, item.name) then
              local needed =
                  Research.get_remaining_count(item.name, chest.force)

              local to_remove =
                  math.min(item.count, needed)

              if to_remove > 0 then
                local removed =
                    inventory.remove({
                      name = item.name,
                      count = to_remove
                    })


                if removed > 0 then
                  local progress_changed, unlocked =
                      Research.add_progress(
                        chest.force,
                        item.name,
                        removed
                      )

                  if progress_changed or unlocked then
                    queue_journey_gui_item_update(
                      chest.force,
                      item.name
                    )
                  end
                end
              end
            end
          end
        end
      end
    end


    local tanks = get_research_fluid_tanks()

    for id, tank in pairs(tanks) do
      if not tank.valid then
        tanks[id] = nil
      else
        local fluid = tank.get_fluid(1)

        if fluid
            and fluid.amount > 0
            and Research.has_recipe(tank.force, fluid.name)
            and not Research.is_unlocked(tank.force, fluid.name)
        then
          local needed =
              Research.get_remaining_count(fluid.name, tank.force)

          local to_remove =
              math.min(fluid.amount, needed)

          if to_remove > 0 then
            local removed =
                tank.remove_fluid(1, to_remove)

            if removed and removed.amount > 0 then
              local progress_changed, unlocked =
                  Research.add_progress(
                    tank.force,
                    fluid.name,
                    removed.amount
                  )

              if progress_changed or unlocked then
                queue_journey_gui_item_update(
                  tank.force,
                  fluid.name
                )
              end
            end
          end
        end
      end
    end


    flush_pending_journey_gui_updates()
  end
)


-- GUI
local function create_journey_button(player)
  if player.gui.top.journey_button then
    return
  end

  player.gui.top.add({
    type = "button",
    name = "journey_button",
    caption = "Journey"
  })
end


script.on_event(
  defines.events.on_player_created,
  function(event)
    create_journey_button(
      game.get_player(event.player_index)
    )
  end
)


local journey_item_caption_cache = {}
local journey_item_group_cache = {}
local journey_item_sprite_cache = {}


local function get_journey_item_caption(item)
  if journey_item_caption_cache[item] then
    return journey_item_caption_cache[item]
  end

  local found_prototype, caption = pcall(function()
    local prototype =
        prototypes.item[item]
        or prototypes.fluid[item]

    return prototype and prototype.localised_name
  end)

  if found_prototype and caption then
    journey_item_caption_cache[item] = caption
  else
    journey_item_caption_cache[item] = item
  end

  return journey_item_caption_cache[item]
end


local function get_journey_item_group(item)
  if journey_item_group_cache[item] then
    return journey_item_group_cache[item]
  end

  local found_group, group = pcall(function()
    local prototype = prototypes.item[item]
    local item_group = prototype and prototype.group

    if item_group then
      return {
        name = item_group.name,
        caption = item_group.localised_name or item_group.name,
        order = item_group.order or item_group.name
      }
    end


    if prototypes.fluid[item] then
      return {
        name = "fluids",
        caption = "Fluids",
        order = "zz-fluids"
      }
    end
  end)

  if found_group and group then
    journey_item_group_cache[item] = group
  else
    journey_item_group_cache[item] = {
      name = "other",
      caption = "Other",
      order = "zzzz"
    }
  end

  return journey_item_group_cache[item]
end


local function get_journey_icon_sprite(item)
  if journey_item_sprite_cache[item] ~= nil then
    return journey_item_sprite_cache[item] or nil
  end

  local found_icon, sprite = pcall(function()
    if prototypes.item[item] then
      return "item/" .. item
    elseif prototypes.fluid[item] then
      return "fluid/" .. item
    end
  end)

  if found_icon then
    journey_item_sprite_cache[item] = sprite or false
    return sprite
  end

  journey_item_sprite_cache[item] = false
  return nil
end


local function get_journey_category_container_name(group_name, researched)
  local section =
      researched and "journey_researched_category_"
      or "journey_progress_category_"

  return section .. group_name
end


local function get_journey_category_groups(items)
  local groups_by_name = {}
  local groups = {}

  for _, item in ipairs(items) do
    local item_group = get_journey_item_group(item)
    local group = groups_by_name[item_group.name]

    if not group then
      group = {
        name = item_group.name,
        caption = item_group.caption,
        order = item_group.order,
        items = {}
      }

      groups_by_name[group.name] = group
      table.insert(groups, group)
    end

    table.insert(group.items, item)
  end

  table.sort(groups, function(left, right)
    if left.order == right.order then
      return left.name < right.name
    end

    return left.order < right.order
  end)

  return groups
end


local journey_item_catalog


local function get_journey_item_catalog(force)
  if journey_item_catalog then
    return journey_item_catalog
  end


  local item_set = {}
  local recipe_map =
      prototypes.mod_data["journey-free-recipe-map"]

  for item in pairs(recipe_map and recipe_map.data or {}) do
    item_set[item] = true
  end


  -- Compatibility fallback for saves/prototype data without the exported map.
  if not next(item_set) then
    for name, recipe in pairs(force.recipes) do
      if string.sub(name, 1, 13) == "journey-free-" then
        for _, product in pairs(recipe.products or {}) do
          if (product.type or "item") == "item"
              or product.type == "fluid"
          then
            item_set[product.name] = true
          end
        end
      end
    end
  end


  local items = {}

  for item in pairs(item_set) do
    table.insert(items, item)
  end

  table.sort(items)

  journey_item_catalog = {
    items = items,
    item_set = item_set
  }

  return journey_item_catalog
end


local function get_journey_items(force, force_data)
  local progress = {}

  for item, amount in pairs(force_data.progress) do
    progress[item] = amount
  end


  local catalog = get_journey_item_catalog(force)


  local todo_items = {}
  local researched_items = {}

  local function add_to_list(item)
    progress[item] = progress[item] or 0

    if Research.is_unlocked(force, item) then
      table.insert(researched_items, item)
    else
      table.insert(todo_items, item)
    end
  end


  for _, item in ipairs(catalog.items) do
    add_to_list(item)
  end


  local extra_items = {}

  for item in pairs(force_data.progress) do
    if not catalog.item_set[item] then
      table.insert(extra_items, item)
    end
  end

  table.sort(extra_items)

  for _, item in ipairs(extra_items) do
    add_to_list(item)
  end


  return progress, todo_items, researched_items
end


local function get_journey_in_progress_items(force, force_data)
  local progress = {}
  local items = {}

  for item, amount in pairs(force_data.progress) do
    if amount > 0 then
      progress[item] = amount

      if not Research.is_unlocked(force, item) then
        table.insert(items, item)
      end
    end
  end

  table.sort(items)

  return progress, items
end


local function get_journey_researched_items(force, force_data)
  local catalog = get_journey_item_catalog(force)
  local progress = {}
  local items = {}

  local function add_if_researched(item)
    if Research.is_unlocked(force, item) then
      progress[item] = force_data.progress[item] or 0
      table.insert(items, item)
    end
  end


  for _, item in ipairs(catalog.items) do
    add_if_researched(item)
  end


  local extra_items = {}

  for item in pairs(force_data.progress) do
    if not catalog.item_set[item] then
      table.insert(extra_items, item)
    end
  end

  table.sort(extra_items)

  for _, item in ipairs(extra_items) do
    add_if_researched(item)
  end


  return progress, items
end


local function update_journey_item_row(row, force, item, progress, researched)
  local required =
      Research.get_required_count(item, force)

  local displayed_progress =
      math.max(0, math.min(progress, required))
  local displayed_count = displayed_progress

  if prototypes.fluid[item] then
    displayed_count = math.floor(displayed_progress + 0.5)
  end


  local details = row.journey_item_details
  local progress_bar = details.journey_progress_bar

  local progress_value =
      displayed_progress / required

  if progress_bar.value ~= progress_value then
    progress_bar.value = progress_value
  end

  local progress_caption =
      displayed_count .. " / " .. required
  local progress_count = details.journey_progress_count

  if progress_count.caption ~= progress_caption then
    progress_count.caption = progress_caption
  end


  local estimate_ok, estimate_caption = pcall(function()
    if researched then
      return "Complete"
    end


    local estimated_ticks =
        Research.get_estimated_ticks(force, item)

    if not estimated_ticks then
      return "ETA: ∞"
    end


    local estimated_seconds = math.ceil(estimated_ticks / 60)
    local days = math.floor(estimated_seconds / 86400)
    local hours = math.floor(estimated_seconds % 86400 / 3600)
    local minutes = math.floor(estimated_seconds % 3600 / 60)
    local seconds = estimated_seconds % 60
    local estimate

    if days > 0 then
      estimate = days .. "d " .. hours .. "h"
    elseif hours > 0 then
      estimate = hours .. "h " .. minutes .. "m"
    elseif minutes > 0 then
      estimate = minutes .. "m " .. seconds .. "s"
    else
      estimate = seconds .. "s"
    end

    return "ETA: ~" .. estimate
  end)

  local estimated_time = details.journey_estimated_time

  if not estimated_time then
    local label_added, label = pcall(function()
      return details.add({
        type = "label",
        name = "journey_estimated_time",
        caption = "ETA: ∞",
        tooltip = "ETA is based on the observed research progress rate. ∞ means no rate can be measured yet."
      })
    end)

    if label_added then
      estimated_time = label
      pcall(function()
        estimated_time.style.font_color = {
          r = 0.7,
          g = 0.7,
          b = 0.7
        }
      end)
    end
  end

  if estimated_time then
    local caption = estimate_ok and estimate_caption or "ETA: ∞"

    if estimated_time.caption ~= caption then
      local caption_updated = pcall(function()
        estimated_time.caption = caption
      end)

      if not caption_updated then
        pcall(function()
          estimated_time.caption = "ETA: ∞"
        end)
      end
    end
  end
end


local function get_journey_row_name(item, researched)
  local section =
      researched and "journey_researched_item_row_"
      or "journey_progress_item_row_"

  return section .. item
end


local function get_journey_item_row(scroll, item, researched)
  local group = get_journey_item_group(item)
  local category =
      scroll[get_journey_category_container_name(group.name, researched)]

  return category and category[get_journey_row_name(item, researched)]
end


local function is_current_journey_item_row(row)
  local details = row and row.journey_item_details

  return details
      and details.journey_progress_bar
      and details.journey_progress_count
      and details.journey_estimated_time
end


local function add_journey_item_row(scroll, force, item, progress, researched)
  local row =
      scroll.add({
        type = "flow",
        name = get_journey_row_name(item, researched),
        direction = "horizontal"
      })

  row.style.horizontal_spacing = 8
  row.style.bottom_padding = 2


  local icon_added = pcall(function()
    row.add({
      type = "sprite",
      name = "journey_item_icon",
      sprite = get_journey_icon_sprite(item),
      tooltip = item
    })
  end)


  if not icon_added then
    row.add({
      type = "label",
      caption = "?",
      tooltip = "No icon available for " .. item
    })
  end


  local details =
      row.add({
        type = "flow",
        name = "journey_item_details",
        direction = "horizontal"
      })

  details.style.horizontally_stretchable = true
  details.style.horizontal_spacing = 8

  local item_caption = get_journey_item_caption(item)
  local item_name =
      details.add({
        type = "label",
        name = "journey_item_name",
        caption = item_caption,
        tooltip = item_caption
      })

  item_name.style.width = 220
  item_name.style.single_line = true


  local progress_bar =
      details.add({
        type = "progressbar",
        name = "journey_progress_bar"
      })

  progress_bar.style.width = 190
  progress_bar.style.height = 12
  progress_bar.style.color = researched and {
    r = 0.25,
    g = 0.8,
    b = 0.35
  } or {
    r = 0.25,
    g = 0.6,
    b = 0.9
  }

  local progress_count =
      details.add({
        type = "label",
        name = "journey_progress_count"
      })

  progress_count.style.width = 100
  progress_count.style.single_line = true


  local estimated_time =
      details.add({
      type = "label",
      name = "journey_estimated_time",
      caption = "ETA: ∞",
      tooltip = "ETA is based on the observed research progress rate. ∞ means no rate can be measured yet."
      })

  estimated_time.style.width = 110
  estimated_time.style.single_line = true
  estimated_time.style.font_color = {
    r = 0.7,
    g = 0.7,
    b = 0.7
  }


  update_journey_item_row(row, force, item, progress, researched)
end


local function get_or_create_journey_category(scroll, group, researched)
  local empty_message_name =
      researched and "journey_no_researched"
      or "journey_no_in_progress"
  local empty_message = scroll[empty_message_name]

  if empty_message then
    empty_message.destroy()
  end


  local category_name =
      get_journey_category_container_name(group.name, researched)
  local category = scroll[category_name]

  if category then
    return category
  end


  category =
      scroll.add({
        type = "flow",
        name = category_name,
        direction = "vertical"
      })

  category.style.vertical_spacing = 4
  category.add({
    type = "label",
    name = "journey_category_header",
    caption = group.caption
  })

  return category
end


local function add_journey_category_groups(
    scroll,
    groups,
    force,
    progress,
    researched,
    empty_message_name,
    empty_message
  )
  if #groups == 0 then
    scroll.add({
      type = "label",
      name = empty_message_name,
      caption = empty_message
    })

    return
  end


  for _, group in ipairs(groups) do
    local category =
        get_or_create_journey_category(
          scroll,
          group,
          researched
        )


    for _, item in ipairs(group.items) do
      add_journey_item_row(
        category,
        force,
        item,
        progress[item],
        researched
      )
    end
  end
end


local function update_journey_category_scroll(
    scroll,
    groups,
    force,
    progress,
    researched,
    empty_message_name,
    empty_message
  )
  local expected_child_count =
      #groups > 0 and #groups or 1
  local rebuild =
      #scroll.children ~= expected_child_count

  for _, group in ipairs(groups) do
    local category =
        scroll[get_journey_category_container_name(
          group.name,
          researched
        )]

    if not category then
      rebuild = true
      break
    end


    if #category.children ~= #group.items + 1 then
      rebuild = true
      break
    end


    for _, item in ipairs(group.items) do
      local row = category[get_journey_row_name(item, researched)]

      if not is_current_journey_item_row(row) then
        rebuild = true
        break
      end
    end

    if rebuild then
      break
    end
  end


  if rebuild then
    scroll.clear()
    add_journey_category_groups(
      scroll,
      groups,
      force,
      progress,
      researched,
      empty_message_name,
      empty_message
    )

    return
  end


  for _, group in ipairs(groups) do
    local category =
        scroll[get_journey_category_container_name(
          group.name,
          researched
        )]

    for _, item in ipairs(group.items) do
      update_journey_item_row(
        category[get_journey_row_name(item, researched)],
        force,
        item,
        progress[item],
        researched
      )
    end
  end
end


local journey_summary_stats_by_force = {}


local function get_journey_summary_category_name(group_name)
  return "journey_summary_category_" .. group_name
end


local function get_journey_summary_category_caption(category)
  return {
    "",
    category.caption,
    ": ",
    tostring(category.researched),
    " / ",
    tostring(category.total),
    " researched"
  }
end


local function get_journey_summary_total_caption(stats)
  return {
    "",
    "Total researched: ",
    tostring(stats.researched),
    " / ",
    tostring(stats.total),
    " items"
  }
end


local function update_journey_summary(scroll, todo_items, researched_items, force)
  local categories_by_name = {}
  local categories = {}
  local stats = {
    categories = categories_by_name,
    researched = 0,
    total = 0
  }

  local function add_item(item, researched)
    local group = get_journey_item_group(item)
    local category = categories_by_name[group.name]

    if not category then
      category = {
        name = group.name,
        caption = group.caption,
        order = group.order,
        researched = 0,
        total = 0
      }

      categories_by_name[group.name] = category
      table.insert(categories, category)
    end

    category.total = category.total + 1
    stats.total = stats.total + 1

    if researched then
      category.researched = category.researched + 1
      stats.researched = stats.researched + 1
    end
  end


  for _, item in ipairs(todo_items) do
    add_item(item, false)
  end

  for _, item in ipairs(researched_items) do
    add_item(item, true)
  end

  table.sort(categories, function(left, right)
    if left.order == right.order then
      return left.name < right.name
    end

    return left.order < right.order
  end)

  journey_summary_stats_by_force[force.index] = stats

  scroll.clear()
  scroll.add({
    type = "label",
    name = "journey_summary_header",
    caption = "Research by category"
  })

  scroll.add({
    type = "label",
    name = "journey_summary_total",
    caption = get_journey_summary_total_caption(stats)
  })

  for _, category in ipairs(categories) do
    scroll.add({
      type = "label",
      name = get_journey_summary_category_name(category.name),
      caption = get_journey_summary_category_caption(category)
    })
  end
end


local function update_journey_summary_item(scroll, force, item, researched)
  local stats = journey_summary_stats_by_force[force.index]

  if not stats then
    local _, todo_items, researched_items =
        get_journey_items(force, Research.get_force_data(force))

    update_journey_summary(
      scroll,
      todo_items,
      researched_items,
      force
    )

    return
  end


  local group = get_journey_item_group(item)
  local category = stats.categories[group.name]
  local category_label =
      scroll[get_journey_summary_category_name(group.name)]
  local total_label = scroll.journey_summary_total

  if not category or not category_label or not total_label then
    local _, todo_items, researched_items =
        get_journey_items(force, Research.get_force_data(force))

    update_journey_summary(
      scroll,
      todo_items,
      researched_items,
      force
    )

    return
  end


  local change = researched and 1 or -1
  category.researched =
      math.max(0, math.min(category.total, category.researched + change))
  stats.researched =
      math.max(0, math.min(stats.total, stats.researched + change))

  category_label.caption =
      get_journey_summary_category_caption(category)
  total_label.caption =
      get_journey_summary_total_caption(stats)
end


local function update_journey_in_progress_tab(player)
  local tabs = player.gui.screen.journey_window.journey_tabs
  local data = Research.get_force_data(player.force)
  local progress, items =
      get_journey_in_progress_items(player.force, data)

  update_journey_category_scroll(
    tabs.journey_in_progress,
    get_journey_category_groups(items),
    player.force,
    progress,
    false,
    "journey_no_in_progress",
    "No items in progress."
  )
end


local function update_journey_researched_tab(player)
  local tabs = player.gui.screen.journey_window.journey_tabs
  local data = Research.get_force_data(player.force)
  local progress, items =
      get_journey_researched_items(player.force, data)

  update_journey_category_scroll(
    tabs.journey_researched,
    get_journey_category_groups(items),
    player.force,
    progress,
    true,
    "journey_no_researched",
    "No researched recipes yet."
  )
end


local function update_journey_summary_tab(player)
  local tabs = player.gui.screen.journey_window.journey_tabs
  local _, todo_items, researched_items =
      get_journey_items(
        player.force,
        Research.get_force_data(player.force)
      )

  update_journey_summary(
    tabs.journey_summary,
    todo_items,
    researched_items,
    player.force
  )
end


local function update_journey_gui(player)
  local window = player.gui.screen.journey_window

  if not window then
    return
  end


  if not window.journey_tabs then
    window.destroy()
    return
  end


  local tabs = window.journey_tabs

  update_journey_in_progress_tab(player)

  if #tabs.journey_researched.children > 0 then
    update_journey_researched_tab(player)
  end

  if #tabs.journey_summary.children > 0 then
    update_journey_summary_tab(player)
  end
end


local function remove_journey_item_row(
    scroll,
    item,
    researched,
    empty_message_name,
    empty_message
  )
  local group = get_journey_item_group(item)
  local category =
      scroll[get_journey_category_container_name(
        group.name,
        researched
      )]
  local row =
      category and category[get_journey_row_name(item, researched)]

  if not row then
    return
  end


  row.destroy()

  if category and #category.children == 1 then
    category.destroy()
  end


  if #scroll.children == 0 then
    scroll.add({
      type = "label",
      name = empty_message_name,
      caption = empty_message
    })
  end
end


local function update_journey_item_in_gui(player, item)
  local window = player.gui.screen.journey_window

  if not window or not window.journey_tabs then
    return
  end


  local force = player.force
  local force_data = Research.get_force_data(force)
  local progress = force_data.progress[item] or 0
  local researched = Research.is_unlocked(force, item)
  local tabs = window.journey_tabs
  local in_progress_scroll = tabs.journey_in_progress
  local researched_scroll = tabs.journey_researched
  local in_progress_row =
      get_journey_item_row(in_progress_scroll, item, false)
  local researched_tab_populated =
      #researched_scroll.children > 0
  local researched_row =
      researched_tab_populated
      and get_journey_item_row(researched_scroll, item, true)
  local summary_scroll = tabs.journey_summary
  local summary_populated =
      #summary_scroll.children > 0

  if (in_progress_row and not is_current_journey_item_row(in_progress_row))
      or (researched_row and not is_current_journey_item_row(researched_row))
  then
    update_journey_gui(player)
    return
  end

  local previously_researched = researched_row ~= nil


  if researched then
    remove_journey_item_row(
      in_progress_scroll,
      item,
      false,
      "journey_no_in_progress",
      "No items in progress."
    )

    if researched_tab_populated then
      if researched_row then
        update_journey_item_row(
          researched_row,
          force,
          item,
          progress,
          true
        )
      else
        local group = get_journey_item_group(item)
        local category =
            get_or_create_journey_category(
              researched_scroll,
              group,
              true
            )

        add_journey_item_row(
          category,
          force,
          item,
          progress,
          true
        )
      end
    end
  else
    if researched_tab_populated then
      remove_journey_item_row(
        researched_scroll,
        item,
        true,
        "journey_no_researched",
        "No researched recipes yet."
      )
    end

    if progress > 0 then
      if in_progress_row then
        update_journey_item_row(
          in_progress_row,
          force,
          item,
          progress,
          false
        )
      else
        local group = get_journey_item_group(item)
        local category =
            get_or_create_journey_category(
              in_progress_scroll,
              group,
              false
            )

        add_journey_item_row(
          category,
          force,
          item,
          progress,
          false
        )
      end
    else
      remove_journey_item_row(
        in_progress_scroll,
        item,
        false,
        "journey_no_in_progress",
        "No items in progress."
      )
    end
  end


  if summary_populated and previously_researched ~= researched then
    update_journey_summary_item(
      summary_scroll,
      force,
      item,
      researched
    )
  end
end


flush_pending_journey_gui_updates = function()
  if not next(pending_journey_gui_updates) then
    return
  end


  local updates = pending_journey_gui_updates
  pending_journey_gui_updates = {}

  for _, player in pairs(game.connected_players) do
    local update = updates[player.force.index]

    if update and player.gui.screen.journey_window then
      if update.full then
        update_journey_gui(player)
      else
        for item in pairs(update.items) do
          update_journey_item_in_gui(player, item)
        end
      end
    end
  end
end


local function open_journey_gui(player)
  if player.gui.screen.journey_window then
    player.gui.screen.journey_window.destroy()
    return
  end


  local window =
      player.gui.screen.add({
        type = "frame",
        name = "journey_window",
        caption = "Journey Research",
        direction = "vertical"
      })


  window.auto_center = true
  window.style.width = 850


  local tabs =
      window.add({
        type = "tabbed-pane",
        name = "journey_tabs"
      })

  tabs.style.width = 820


  local in_progress_tab =
      tabs.add({
        type = "tab",
        name = "journey_in_progress_tab",
        caption = "In Progress"
      })

  local in_progress_scroll =
      tabs.add({
        type = "scroll-pane",
        name = "journey_in_progress"
      })

  in_progress_scroll.style.maximal_height = 500
  in_progress_scroll.style.width = 820
  tabs.add_tab(in_progress_tab, in_progress_scroll)


  local researched_tab =
      tabs.add({
        type = "tab",
        name = "journey_researched_tab",
        caption = "Researched"
      })

  local researched_scroll =
      tabs.add({
        type = "scroll-pane",
        name = "journey_researched"
      })

  researched_scroll.style.maximal_height = 500
  researched_scroll.style.width = 820
  tabs.add_tab(researched_tab, researched_scroll)


  local summary_tab =
      tabs.add({
        type = "tab",
        name = "journey_summary_tab",
        caption = "Summary"
      })

  local summary_scroll =
      tabs.add({
        type = "scroll-pane",
        name = "journey_summary"
      })

  summary_scroll.style.maximal_height = 500
  summary_scroll.style.width = 820
  tabs.add_tab(summary_tab, summary_scroll)


  window.add({
    type = "button",
    name = "journey_close",
    caption = "Close"
  })


  update_journey_gui(player)
end


script.on_event(
  defines.events.on_gui_click,
  function(event)
    local element = event.element

    if not element.valid then
      return
    end


    local player =
        game.get_player(event.player_index)


    if element.name == "journey_button" then
      open_journey_gui(player)
    elseif element.name == "journey_close" then
      if player.gui.screen.journey_window then
        player.gui.screen.journey_window.destroy()
      end
    end
  end
)


script.on_event(
  defines.events.on_gui_selected_tab_changed,
  function(event)
    local tabs = event.element

    if not tabs.valid or tabs.name ~= "journey_tabs" then
      return
    end


    local player =
        game.get_player(event.player_index)

    if not player or not player.gui.screen.journey_window then
      return
    end


    local panes =
        player.gui.screen.journey_window.journey_tabs

    if not panes then
      return
    end


    if tabs.selected_tab_index == 2
        and #panes.journey_researched.children == 0
    then
      update_journey_researched_tab(player)
    elseif tabs.selected_tab_index == 3
        and #panes.journey_summary.children == 0
    then
      update_journey_summary_tab(player)
    end
  end
)
