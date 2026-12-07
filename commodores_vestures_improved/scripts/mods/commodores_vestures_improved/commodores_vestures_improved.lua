local mod = get_mod("commodores_vestures_improved")

local Definitions = mod:io_dofile(
	"commodores_vestures_improved/scripts/mods/commodores_vestures_improved/commodores_vestures_improved_definitions"
)

local Archetypes = require("scripts/settings/archetype/archetypes")
local UIWidget = require("scripts/managers/ui/ui_widget")
local StoreItemDetailView = require("scripts/ui/views/store_item_detail_view/store_item_detail_view")
local StoreItemDetailViewDefinitions =
	require("scripts/ui/views/store_item_detail_view/store_item_detail_view_definitions")
local CosmeticsInspectView = require("scripts/ui/views/cosmetics_inspect_view/cosmetics_inspect_view")
local current_profiles = nil
local ItemUtils = require("scripts/utilities/items")
local ProfileUtils = require("scripts/utilities/profile_utils")
local CosmeticsInspectViewDefinitions =
	require("scripts/ui/views/cosmetics_inspect_view/cosmetics_inspect_view_definitions")
local UIWidgetGrid = require("scripts/ui/widget_logic/ui_widget_grid")
local ViewElementInputLegend = require("scripts/ui/view_elements/view_element_input_legend/view_element_input_legend")

local selected_profile
local hide_equipment = false
local view_whole_bundle = true
local refreshing_profiles = false

local function contains_value(search, t)
	if type(t) ~= "table" then
		return false
	end

	for _, entry in pairs(t) do
		if entry == search then
			return true
		end
	end

	return false
end

local function preview_item(self)
	local items = self._items

	if items and items[1] then
		local item = items[1].item or items[1].real_item

		if item then
			return item.__master_item or item
		end
	end

	local context = self._context

	if context and context.preview_item then
		return context.preview_item
	end

	return self._preview_item
end

local function equip_preview_item(mannequin_loadout, gear_loadout, item)
	if not item then
		return
	end

	local slot_name = item.slots and item.slots[1]

	if not slot_name then
		return
	end

	if mannequin_loadout then
		mannequin_loadout[slot_name] = item
	end

	if gear_loadout then
		gear_loadout[slot_name] = item
	end
end

local function count_allowed_profiles(archetypes)
	if not archetypes then
		return 0
	end

	local count = 0
	local num_profiles = current_profiles and #current_profiles or 0

	for i = 1, num_profiles do
		local profile = current_profiles[i]
		local archetype_name = profile and profile.archetype and profile.archetype.name

		if contains_value(archetype_name, archetypes) then
			count = count + 1
		end
	end

	return count
end

local INSPECTABLE_ITEM_TYPES = {
	"WEAPON_SKIN",
	"GEAR_EXTRA_COSMETIC",
	"GEAR_HEAD",
	"GEAR_LOWERBODY",
	"GEAR_UPPERBODY",
}

-- Grab all account operatives on load
mod:hook_safe(CLASS.StoreView, "on_enter", function(self)
	mod._refresh_profiles(self)
end)

-- Refresh widgets when "Show on operative" is toggled
mod:hook_safe(CLASS.StoreItemDetailView, "cb_on_preview_with_gear_toggled", function(self)
	if not self._weapon_preview then
		StoreItemDetailView._setup_side_panel(self)
	end
end)

mod:hook_safe(CLASS.PenanceOverviewView, "on_enter", function(self)
	mod._refresh_profiles(self)
end)

mod:hook_safe(CLASS.CosmeticsInspectView, "on_enter", function(self)
	mod._refresh_profiles(self)
	if self._selected_slot then
		self.is_weapon_preview = true
		mod.display_cosmetics(self, hide_equipment)
	end
end)

mod:hook_safe(CLASS.CosmeticsInspectView, "on_exit", function(self)
	self.is_weapon_preview = false
end)

mod:hook_require("scripts/ui/views/cosmetics_inspect_view/cosmetics_inspect_view_definitions", function(instance)
	local grid_margin = 30
	local item_grid_width = 542
	local grid_width = item_grid_width + grid_margin * 2

	instance.scenegraph_definition.side_panel_area = {
		horizontal_alignment = "left",
		parent = "canvas",
		vertical_alignment = "bottom",
		size = {
			300,
			0,
		},
		position = {
			grid_width + 100,
			-200,
			1,
		},
	}
end)
CosmeticsInspectView._setup_item_description = function(self, description_text, restriction_text, property_text)
	local widgets_by_name = self._widgets_by_name
	local description_background = widgets_by_name and widgets_by_name.description_background
	local scenegraph = self._ui_scenegraph and self._ui_scenegraph.description_grid
	local max_width = scenegraph and scenegraph.size and scenegraph.size[1]

	if not description_background or not description_background.content or type(max_width) ~= "number" then
		return
	end

	description_background.content.visible = false

	self:_destroy_description_grid()

	local any_text = description_text or restriction_text or property_text

	if not any_text then
		return
	end

	local widgets = {}
	local alignment_widgets = {}
	local num_widgets = 0
	local scenegraph_id = "description_content_pivot"

	local function _add_text_widget(pass_template, text)
		local widget_definition = UIWidget.create_definition(pass_template, scenegraph_id, nil, {
			max_width,
			0,
		})
		local widget = self:_create_widget(string.format("description_grid_widget_%d", num_widgets), widget_definition)

		if widget.content then
			widget.content.text = text
		end

		local widget_text_style = widget.style and widget.style.text

		if widget_text_style then
			local _, text_height = self:_text_size(text, widget_text_style, {
				max_width,
				math.huge,
			})

			if widget.content and widget.content.size then
				widget.content.size[2] = text_height
			end
		end

		num_widgets = num_widgets + 1
		widgets[num_widgets] = widget
		alignment_widgets[#alignment_widgets + 1] = widget
	end

	local function _add_spacing(height)
		alignment_widgets[#alignment_widgets + 1] = {
			size = {
				max_width,
				height,
			},
		}
	end

	local desired_spacing = 50

	if description_text then
		if num_widgets > 0 then
			_add_spacing(desired_spacing)
		end

		_add_text_widget(CosmeticsInspectViewDefinitions.text_description_pass_template, description_text)

		desired_spacing = 80
	end

	if property_text then
		if num_widgets > 0 then
			_add_spacing(desired_spacing)
		end

		_add_text_widget(
			CosmeticsInspectViewDefinitions.item_sub_title_pass,
			Utf8.upper(Localize("loc_item_property_header"))
		)
		_add_spacing(10)
		_add_text_widget(CosmeticsInspectViewDefinitions.item_text_pass, property_text)

		desired_spacing = 50
	end

	if restriction_text then
		if num_widgets > 0 then
			_add_spacing(desired_spacing)
		end

		_add_text_widget(
			CosmeticsInspectViewDefinitions.item_sub_title_pass,
			Utf8.upper(Localize("loc_item_equippable_on_header"))
		)
		_add_spacing(10)
		_add_text_widget(CosmeticsInspectViewDefinitions.item_text_pass, restriction_text)

		desired_spacing = 50

		if num_widgets > 0 then
			_add_spacing(desired_spacing)
		end

		if
			selected_profile
			and selected_profile.archetype
			and selected_profile.archetype.name
			and selected_profile.name
		then
			_add_text_widget(
				CosmeticsInspectViewDefinitions.item_sub_title_pass,
				Utf8.upper(Localize("loc_CVI_currently_showing"))
			)
			_add_spacing(10)
			local archetype = Archetypes[selected_profile.archetype.name]
			local archetype_symbol = mod.get_archetype_symbol(archetype)
			local text = string.format("%s %s", archetype_symbol, selected_profile.name)

			_add_text_widget(CosmeticsInspectViewDefinitions.item_text_pass, text)
		end
	end

	self._description_grid_widgets = widgets
	self._description_grid_alignment_widgets = alignment_widgets

	local grid_scenegraph_id = "description_grid"
	local grid_pivot_scenegraph_id = "description_content_pivot"
	local grid_spacing = {
		0,
		0,
	}
	local grid_direction = "down"
	local use_is_focused_for_navigation = true
	local grid = UIWidgetGrid:new(
		self._description_grid_widgets,
		self._description_grid_alignment_widgets,
		self._ui_scenegraph,
		grid_scenegraph_id,
		grid_direction,
		grid_spacing,
		nil,
		use_is_focused_for_navigation
	)

	self._description_grid = grid

	local scrollbar_widget = widgets_by_name.description_scrollbar

	if scrollbar_widget then
		grid:assign_scrollbar(scrollbar_widget, grid_pivot_scenegraph_id, grid_scenegraph_id)
		grid:set_scrollbar_progress(0)
	end

	grid:set_scroll_step_length(100)
	description_background.content.visible = true
end

-- For singular store items
mod:hook_safe(CLASS.StoreItemDetailView, "_present_item", function(self, item, visual_item)
	-- Do not display character if item is a weapon skin or trinket
	local item_type = item and item.item_type
	local preview_on_player = item_type ~= "WEAPON_RANGED"
		and item_type ~= "WEAPON_MELEE"
		and item_type ~= "WEAPON_SKIN"
		and item_type ~= "WEAPON_TRINKET"

	local element = self._selected_element
	self._valid_bundle = mod.show_toggle_view_bundle(self, element)
	self._valid_equipment = mod.show_toggle_equipment(self, element)

	if preview_on_player then
		mod.display_cosmetics(self, hide_equipment, nil, visual_item and (visual_item.__master_item or visual_item))
	end
end)

-- For item bundles
mod:hook_safe(CLASS.StoreItemDetailView, "_present_bundle", function(self)
	-- Remove artwork image from bundle
	local widgets_by_name = self._widgets_by_name
	local bundle_background_widget = widgets_by_name and widgets_by_name.bundle_background

	if bundle_background_widget then
		local bundle_style = bundle_background_widget.style and bundle_background_widget.style.bundle

		if bundle_style and bundle_style.material_values then
			bundle_style.material_values.texture_map = nil
		end

		-- hide png overlay of bundle character, so you can see on your actual characters...
		bundle_background_widget.visible = false
	end

	view_whole_bundle = true
	mod.display_cosmetics(self, hide_equipment)

	local element = self._selected_element
	self._valid_bundle = mod.show_toggle_view_bundle(self, element)
	self._valid_equipment = mod.show_toggle_equipment(self, element)

	-- change camera to full body view
	local default_camera_settings = self:_default_camera_settings()

	if default_camera_settings then
		self:_set_initial_viewport_camera_position(default_camera_settings)
	end
end)

mod.display_cosmetics = function(self, optional_remove_original_gear, optional_specific_profile, optional_item)
	local item = optional_item or preview_item(self)

	if not item then
		return
	end

	if not self._bundle_data then
		mod._generate_spawn_profile(self, item, optional_specific_profile)
	end

	if not self.is_weapon_preview and not self._bundle_data then
		local mannequin_loadout = self._mannequin_loadout
		local gear_loadout = self._gear_loadout
		local items = self._items
		local num_items = items and #items or 0

		if optional_remove_original_gear and gear_loadout then
			gear_loadout["slot_gear_extra_cosmetic"] = nil
			gear_loadout["slot_gear_upperbody"] = nil
			gear_loadout["slot_gear_lowerbody"] = nil
			gear_loadout["slot_gear_head"] = nil
		end

		if view_whole_bundle then
			if optional_item then
				equip_preview_item(mannequin_loadout, gear_loadout, item)
			else
				for i = 1, num_items do
					local item_data = items[i]

					if item_data then
						equip_preview_item(mannequin_loadout, gear_loadout, item_data.item or item_data.real_item)
					end
				end
			end
		else
			local element = self._selected_element
			local selected_offer = element and element.offer

			if selected_offer then
				for i = 1, num_items do
					local item_data = items[i]

					if item_data and item_data.offer and item_data.offer.offerId == selected_offer.offerId then
						equip_preview_item(mannequin_loadout, gear_loadout, item_data.item or item_data.real_item)
					end
				end
			end
		end

		-- temporarily remove doggo, so that they don't spawn in with character cosmetics.
		if gear_loadout then
			gear_loadout["slot_companion_gear_full"] = nil
		end

		StoreItemDetailView._setup_side_panel(self)
	elseif self.is_weapon_preview and not self._bundle_data then
		equip_preview_item(self._mannequin_loadout, self._gear_loadout, item)
		CosmeticsInspectView._start_preview_item(self)
	end

	if not self.hide_character then
		-- Show on operative not mannequin
		mod.show_on_character_by_default(self)
	end
end

mod.show_on_character_by_default = function(self)
	if self._weapon_preview then
		if not self._previewed_with_gear then
			CosmeticsInspectView.cb_on_preview_with_gear_toggled(self)
		elseif self._previewed_with_gear then
			CosmeticsInspectView.cb_on_preview_with_gear_toggled(self)
			CosmeticsInspectView.cb_on_preview_with_gear_toggled(self)
		end
	else
		if not self._previewed_with_gear then
			StoreItemDetailView.cb_on_preview_with_gear_toggled(self)
		elseif self._previewed_with_gear then
			StoreItemDetailView.cb_on_preview_with_gear_toggled(self)
			StoreItemDetailView.cb_on_preview_with_gear_toggled(self)
		end
	end
end

-- find the account profile matching an operative, by character id
mod.find_profile_by_character_id = function(profiles, profile)
	if not profiles or not profile or not profile.character_id then
		return nil
	end

	for i = 1, #profiles do
		local entry = profiles[i]

		if entry and entry.character_id == profile.character_id then
			return entry
		end
	end

	return nil
end

-- find the first account profile of the given archetype
mod.find_profile_by_archetype = function(profiles, archetype_name)
	if not profiles or not archetype_name then
		return nil
	end

	for i = 1, #profiles do
		local entry = profiles[i]

		if entry and entry.archetype and entry.archetype.name == archetype_name then
			return entry
		end
	end

	return nil
end

-- override generate spawn profile to include account's other characters for previewing
mod._generate_spawn_profile = function(self, item, optional_specific_profile)
	if not item then
		return
	end

	local player = self:_player()

	if not player then
		return
	end

	local played_profile = player:profile()
	local base_profile = self._preview_profile or played_profile

	if not base_profile then
		return
	end

	local profile = ProfileUtils.create_mannequin_profile(item, base_profile)

	if not profile or not profile.loadout then
		return
	end

	self._preview_profile = profile
	self._mannequin_loadout = profile.loadout
	self._default_mannequin_loadout = table.clone_instance(self._mannequin_loadout)
	self._mannequin_profile = table.clone_instance(profile)
	self._mannequin_profile.loadout = self._mannequin_loadout

	local player_profile = optional_specific_profile

	if not player_profile then
		-- Always start on the operative the player currently has selected, so both the preview and the operative cycle begin on the character being played
		player_profile = mod.find_profile_by_character_id(current_profiles, played_profile) or played_profile
	end

	local allowed_profiles_list = {}
	local item_archetypes = type(item.archetypes) == "table" and item.archetypes or nil
	local num_profiles = current_profiles and #current_profiles or 0

	if item_archetypes and num_profiles > 0 then
		for i = 1, num_profiles do
			local p = current_profiles[i]

			if p and p.archetype and p.archetype.name and table.contains(item_archetypes, p.archetype.name) then
				allowed_profiles_list[#allowed_profiles_list + 1] = p
			end
		end
	end

	local num_allowed_profiles = #allowed_profiles_list
	local chosen_profile

	if num_allowed_profiles > 0 then
		if
			item_archetypes
			and player_profile
			and player_profile.archetype
			and player_profile.archetype.name
			and table.contains(item_archetypes, player_profile.archetype.name)
		then
			chosen_profile = player_profile
		elseif
			item_archetypes
			and played_profile
			and played_profile.archetype
			and played_profile.archetype.name
			and table.contains(item_archetypes, played_profile.archetype.name)
		then
			chosen_profile = played_profile
		elseif profile.archetype and profile.archetype.name then
			for i = 1, num_allowed_profiles do
				local p = allowed_profiles_list[i]

				if p.archetype.name == profile.archetype.name then
					chosen_profile = p
					break
				end
			end
		end

		if not chosen_profile then
			chosen_profile = allowed_profiles_list[1]
		end
	end

	if chosen_profile and chosen_profile.loadout then
		local gear_profile = table.clone_instance(chosen_profile)
		self._default_gear_loadout = table.clone_instance(gear_profile.loadout)
		self._gear_loadout = table.clone_instance(gear_profile.loadout)
		gear_profile.loadout = self._gear_loadout
		gear_profile.character_id = "cosmetics_view_character"
		self._gear_profile = gear_profile
		self._can_preview_with_gear = true
		self._profile = chosen_profile
		self._presentation_profile = self._profile
		self._preview_profile = self._profile
		selected_profile = chosen_profile
	else
		self._can_preview_with_gear = false
		self._profile = self._mannequin_profile
		self._presentation_profile = self._profile
		self._preview_profile = self._profile
		selected_profile = nil
	end

	self._spawned_profile = nil
end

mod._refresh_profiles = function(self)
	if refreshing_profiles then
		return
	end

	local data_service = Managers and Managers.data_service
	local profiles_service = data_service and data_service.profiles

	if not profiles_service or type(profiles_service.fetch_all_profiles) ~= "function" then
		return
	end

	refreshing_profiles = true
	self._wait_for_character_profiles_refresh = true

	local promise = profiles_service:fetch_all_profiles()

	if not promise then
		refreshing_profiles = false
		self._wait_for_character_profiles_refresh = false
		return
	end

	local next_promise = promise:next(function(profile_data)
		refreshing_profiles = false
		self._wait_for_character_profiles_refresh = false

		if profile_data and profile_data.profiles then
			current_profiles = profile_data.profiles
		end
	end)

	if not next_promise then
		refreshing_profiles = false
		self._wait_for_character_profiles_refresh = false
		return
	end

	next_promise:catch(function()
		refreshing_profiles = false
		self._wait_for_character_profiles_refresh = false
	end)
end

-- Add buttons to swap preview characters
CosmeticsInspectView._setup_input_legend = function(self)
	local context = self._context
	local use_store_appearance = context and context.use_store_appearance

	self._input_legend_element = self:_add_element(ViewElementInputLegend, "input_legend", 50)

	local legend_inputs = Definitions.legend_inputs_cosmetics_inspect_view

	for i = 1, #legend_inputs do
		local legend_input = legend_inputs[i]
		local valid = true

		if legend_input.store_appearance_option and not use_store_appearance then
			valid = false
		end

		if valid then
			local on_pressed_callback = legend_input.on_pressed_callback
				and callback(self, legend_input.on_pressed_callback)

			self._input_legend_element:add_entry(
				legend_input.display_name,
				legend_input.input_action,
				legend_input.visibility_function,
				on_pressed_callback,
				legend_input.alignment
			)
		end
	end
end

CosmeticsInspectView._setup_side_panel = function(self, element) end

CosmeticsInspectView._destroy_side_panel = function(self) end

local ARCHETYPE_SYMBOLS = {
	veteran = "",
	zealot = "",
	psyker = "",
	ogryn = "",
	adamant = "",
	broker = "",
	cryptic = "",
	dauntless = "",
}

mod.get_archetype_symbol = function(archetype)
	if not archetype then
		return ""
	end

	return ARCHETYPE_SYMBOLS[archetype.name] or ""
end

local bundle_restrictions = {}
local allowed_profiles = {}
StoreItemDetailView._setup_side_panel = function(self, element)
	if not self._weapon_preview then
		local scenegraph = self._ui_scenegraph and self._ui_scenegraph.side_panel_area

		if not scenegraph or not scenegraph.size then
			return
		end

		self:_destroy_side_panel()

		local max_width = scenegraph.size and scenegraph.size[1]

		if type(max_width) ~= "number" then
			return
		end

		local y_offset = 0
		local scenegraph_id = "side_panel_area"
		local widgets = {}
		local num_widgets = 0

		self._side_panel_widgets = widgets

		local function _add_text_widget(pass_template, text)
			local widget_definition = UIWidget.create_definition(pass_template, scenegraph_id, nil, {
				max_width,
				0,
			})
			local widget = self:_create_widget(string.format("side_panel_widget_%d", num_widgets), widget_definition)

			if widget.content then
				widget.content.text = text
			end

			if widget.offset then
				widget.offset[2] = y_offset
			end

			local widget_text_style = widget.style and widget.style.text

			if widget_text_style then
				local _, text_height = self:_text_size(text, widget_text_style, {
					max_width,
					math.huge,
				})

				y_offset = y_offset + text_height

				if widget.content and widget.content.size then
					widget.content.size[2] = text_height
				end
			end

			num_widgets = num_widgets + 1
			widgets[num_widgets] = widget
		end

		local function _add_spacing(height)
			y_offset = y_offset + height
		end

		local item = element and element.item

		if not item then
			item = preview_item(self)
		end

		local is_bundle = false

		if
			element and element.sub_title and element.sub_title == "Bundle"
			or self._store_item and self._store_item.sub_title and self._store_item.sub_title == "Bundle"
		then
			is_bundle = true
		end

		local items = self._items
		local num_items = items and #items or 0

		if is_bundle and num_items > 1 then
			table.clear(bundle_restrictions)
			local restrictions_text
			local hide_restrictions = false

			for i = 1, num_items do
				local item_data = items[i]
				local bundle_item = item_data and item_data.item

				if bundle_item then
					local restrictions, present_restrictions = ItemUtils.restriction_text(bundle_item, true)

					local item_type

					if bundle_item.__master_item then
						item_type = bundle_item.__master_item.item_type
					elseif bundle_item.slot_weapon_skin and bundle_item.slot_weapon_skin.__master_item then
						item_type = bundle_item.slot_weapon_skin.__master_item.item_type
						hide_restrictions = true
					else
						local real_item = item_data.real_item

						if real_item and real_item.__master_item then
							item_type = real_item.__master_item.item_type
						end
					end

					if present_restrictions and restrictions and item_type then
						restrictions_text = restrictions
						local slot_list = bundle_restrictions[restrictions_text]

						if not slot_list then
							slot_list = {}
							bundle_restrictions[restrictions_text] = slot_list
						end

						if item_type == "GEAR_HEAD" then
							slot_list[#slot_list + 1] = Localize("slot_head")
						elseif item_type == "GEAR_LOWERBODY" then
							slot_list[#slot_list + 1] = Localize("slot_legs")
						elseif item_type == "GEAR_UPPERBODY" then
							slot_list[#slot_list + 1] = Localize("slot_body")
						elseif item_type == "WEAPON_SKIN" then
							slot_list[#slot_list + 1] = Localize("slot_weapon")
						elseif item_type == "GEAR_EXTRA_COSMETIC" then
							slot_list[#slot_list + 1] = Localize("slot_extra")
						elseif item_type == "WEAPON_TRINKET" then
							slot_list[#slot_list + 1] = Localize("slot_weapon_trinket")
							hide_restrictions = true
						end
					end
				end
			end

			local num_restrictions = 0
			local multi_restriction_text = ""

			for rest, slots in pairs(bundle_restrictions) do
				num_restrictions = num_restrictions + 1
				local num_slots = #slots

				for i = 1, num_slots do
					multi_restriction_text = "{#color(113,126,103)}" .. multi_restriction_text .. slots[i]

					if num_slots > i then
						multi_restriction_text = multi_restriction_text .. ", "
					end
				end

				multi_restriction_text = multi_restriction_text
					.. "\n{#color(169, 191, 153)}"
					.. rest
					.. "\n{#color(113,126,103)}"
			end

			if not hide_restrictions then
				if num_widgets > 0 then
					_add_spacing(24)
				end

				_add_text_widget(
					StoreItemDetailViewDefinitions.item_sub_title_pass,
					Utf8.upper(Localize("loc_item_equippable_on_header"))
				)
				_add_spacing(8)

				if num_restrictions > 1 then
					_add_text_widget(StoreItemDetailViewDefinitions.item_text_pass, multi_restriction_text)
				elseif restrictions_text then
					_add_text_widget(StoreItemDetailViewDefinitions.item_text_pass, restrictions_text)
				end

				local presentation_profile = self._presentation_profile

				if
					self._previewed_with_gear
					and presentation_profile
					and presentation_profile.archetype
					and presentation_profile.name
				then
					if num_widgets > 0 then
						_add_spacing(24)
					end

					_add_text_widget(
						StoreItemDetailViewDefinitions.item_sub_title_pass,
						Utf8.upper(Localize("loc_CVI_currently_showing"))
					)
					_add_spacing(8)
					local archetype = Archetypes[presentation_profile.archetype.name]
					local archetype_symbol = mod.get_archetype_symbol(archetype)
					local text = string.format("%s %s", archetype_symbol, presentation_profile.name)

					_add_text_widget(StoreItemDetailViewDefinitions.item_text_pass, text)
				end
			end

			for i = 1, num_widgets do
				local widget_offset = widgets[i].offset

				if widget_offset then
					widget_offset[1] = 48
					widget_offset[2] = widget_offset[2] - y_offset
				end
			end
		end

		-- Setup text for SINGLE items
		if item and not is_bundle then
			local properties_text = ItemUtils.item_property_text(item, true)
			local restrictions_text, present_restrictions = ItemUtils.restriction_text(item, true)

			if not present_restrictions then
				restrictions_text = nil
			end

			if properties_text then
				if num_widgets > 0 then
					_add_spacing(24)
				end

				_add_text_widget(
					StoreItemDetailViewDefinitions.premium_sub_title_pass,
					Utf8.upper(Localize("loc_item_property_header"))
				)
				_add_spacing(8)
				_add_text_widget(StoreItemDetailViewDefinitions.premium_text_pass, properties_text)
			end

			if restrictions_text then
				if num_widgets > 0 then
					_add_spacing(24)
				end

				_add_text_widget(
					StoreItemDetailViewDefinitions.item_sub_title_pass,
					Utf8.upper(Localize("loc_item_equippable_on_header"))
				)
				_add_spacing(8)
				_add_text_widget(StoreItemDetailViewDefinitions.item_text_pass, restrictions_text)
			end

			local presentation_profile = self._presentation_profile

			if
				self._previewed_with_gear
				and presentation_profile
				and presentation_profile.archetype
				and presentation_profile.name
			then
				if num_widgets > 0 then
					_add_spacing(24)
				end

				_add_text_widget(
					StoreItemDetailViewDefinitions.item_sub_title_pass,
					Utf8.upper(Localize("loc_CVI_currently_showing"))
				)
				_add_spacing(8)
				local archetype = Archetypes[presentation_profile.archetype.name]
				local archetype_symbol = mod.get_archetype_symbol(archetype)
				local text = string.format("%s %s", archetype_symbol, presentation_profile.name)

				_add_text_widget(StoreItemDetailViewDefinitions.item_text_pass, text)
			end

			for i = 1, num_widgets do
				local widget_offset = widgets[i].offset

				if widget_offset then
					widget_offset[1] = 48
					widget_offset[2] = widget_offset[2] - y_offset
				end
			end
		end
	end
end

-- Add buttons to swap preview characters
StoreItemDetailView._setup_input_legend = function(self)
	self._input_legend_element = self:_add_element(ViewElementInputLegend, "input_legend", 10)

	local legend_inputs = Definitions.legend_inputs

	for i = 1, #legend_inputs do
		local legend_input = legend_inputs[i]
		local on_pressed_callback = legend_input.on_pressed_callback
			and callback(self, legend_input.on_pressed_callback)

		self._input_legend_element:add_entry(
			legend_input.display_name,
			legend_input.input_action,
			legend_input.visibility_function,
			on_pressed_callback,
			legend_input.alignment
		)
	end
end

mod.cycle_preview_operative = function(self)
	local current_profile = self._presentation_profile

	if not current_profiles then
		mod._refresh_profiles(self)
	end

	-- disable swapping operatives on bundles with different item restrictions
	local element = self._selected_element
	local is_bundle = false

	if
		element and element.sub_title and element.sub_title == "Bundle"
		or self._store_item and self._store_item.sub_title and self._store_item.sub_title == "Bundle"
	then
		is_bundle = true
	end

	local item = preview_item(self)
	local master_item = item and item.__master_item
	local item_archetypes = master_item and master_item.archetypes or (item and item.archetypes)

	if item_archetypes and type(item_archetypes) ~= "table" then
		item_archetypes = nil
	end

	local allowed_archetypes

	if item_archetypes and (not is_bundle or next(bundle_restrictions)) then
		allowed_archetypes = item_archetypes
	end

	if not allowed_archetypes then
		return
	end

	table.clear(allowed_profiles)
	local num_profiles = current_profiles and #current_profiles or 0

	for i = 1, num_profiles do
		local profile = current_profiles[i]
		local archetype_name = profile and profile.archetype and profile.archetype.name

		if contains_value(archetype_name, allowed_archetypes) then
			allowed_profiles[#allowed_profiles + 1] = profile
		end
	end

	local num_allowed_profiles = #allowed_profiles

	if num_allowed_profiles == 0 then
		return
	end

	-- Resume the cycle from whichever operative is currently being shown, so the
	-- first press always advances from the operative the player has selected
	local current_profile_position = 0

	if current_profile and current_profile.name and current_profile.archetype and current_profile.archetype.name then
		for i = 1, num_allowed_profiles do
			local profile = allowed_profiles[i]

			if
				profile.name == current_profile.name
				and profile.archetype
				and profile.archetype.name == current_profile.archetype.name
			then
				current_profile_position = i
				break
			end
		end
	end

	if current_profile_position >= num_allowed_profiles then
		current_profile_position = 1
	else
		current_profile_position = current_profile_position + 1
	end

	local new_profile = allowed_profiles[current_profile_position]

	if new_profile then
		self._preview_profile = new_profile
		mod.display_cosmetics(self, hide_equipment, new_profile)
		selected_profile = new_profile
	end
end

StoreItemDetailView.cycle_preview_operative = function(self)
	mod.cycle_preview_operative(self)
end

CosmeticsInspectView.cycle_preview_operative = function(self)
	mod.cycle_preview_operative(self)
	CosmeticsInspectView._start_preview_item(self)
end

mod.has_multiple_operatives = function(self)
	if not current_profiles then
		mod._refresh_profiles(self)
	end

	if self._preview_player == false then
		return false
	end

	local item = preview_item(self)

	if not item then
		return false
	end

	-- Early return if item is a weapon trinket (not shown on characters)
	if item.item_type == "WEAPON_TRINKET" then
		return false
	end

	-- disable swapping operatives on bundles with different item restrictions
	local element = self._selected_element
	local is_bundle = false

	if
		element and element.sub_title and element.sub_title == "Bundle"
		or self._store_item and self._store_item.sub_title and self._store_item.sub_title == "Bundle"
	then
		is_bundle = true
	end

	local master_item = item.__master_item
	local item_archetypes = master_item and master_item.archetypes or item.archetypes

	if type(item_archetypes) ~= "table" then
		return false
	end

	if is_bundle then
		local presentation_profile = self._presentation_profile
		local presentation_archetype_name = presentation_profile
			and presentation_profile.archetype
			and presentation_profile.archetype.name

		if not contains_value(presentation_archetype_name, item_archetypes) then
			mod.cycle_preview_operative(self)
		end
	end

	return count_allowed_profiles(item_archetypes) > 1
end

StoreItemDetailView.has_multiple_operatives = function(self)
	self.is_weapon_preview = false
	return mod.has_multiple_operatives(self)
end

CosmeticsInspectView.has_multiple_operatives = function(self)
	self.is_weapon_preview = true
	return mod.has_multiple_operatives(self)
end

StoreItemDetailView._should_show_inspect = function(self, element)
	local appropriate_list = INSPECTABLE_ITEM_TYPES
	local offer = element and element.offer

	if not offer then
		return false
	end

	local is_bundle = not not offer.bundleInfo

	if is_bundle then
		return true
	end

	local item = element.item
	local item_type = item and item.item_type

	if not item_type then
		return false
	end

	return table.array_contains(appropriate_list, item_type)
end

CosmeticsInspectView.toggle_equipment = function(self)
	return mod.toggle_equipment(self)
end

StoreItemDetailView.toggle_equipment = function(self)
	return mod.toggle_equipment(self)
end

mod.toggle_equipment = function(self)
	hide_equipment = not hide_equipment
	mod.display_cosmetics(self, hide_equipment)
end

CosmeticsInspectView.toggle_view_bundle = function(self)
	return mod.toggle_view_bundle(self)
end

StoreItemDetailView.toggle_view_bundle = function(self)
	return mod.toggle_view_bundle(self)
end

mod.toggle_view_bundle = function(self)
	view_whole_bundle = not view_whole_bundle
	mod.display_cosmetics(self, hide_equipment)
end

CosmeticsInspectView.show_toggle_equipment = function(self)
	return mod.show_toggle_equipment(self)
end

StoreItemDetailView.show_toggle_equipment = function(self)
	return mod.show_toggle_equipment(self)
end

mod.show_toggle_equipment = function(self, element)
	local appropriate_list = INSPECTABLE_ITEM_TYPES
	local offer = element and element.offer

	if not offer then
		return false
	end

	local is_bundle = not not offer.bundleInfo

	if is_bundle then
		return true
	end

	local item = element.item
	local item_type = item and item.item_type

	if not item_type then
		return false
	end

	return table.array_contains(appropriate_list, item_type)
end

CosmeticsInspectView.show_toggle_view_bundle = function(self)
	return mod.show_toggle_view_bundle(self)
end

StoreItemDetailView.show_toggle_view_bundle = function(self)
	return mod.show_toggle_view_bundle(self)
end

local parent_bundle_offer
mod.show_toggle_view_bundle = function(self, element)
	local offer = element and element.offer

	if not offer then
		return false
	end

	if offer.bundleInfo then
		parent_bundle_offer = offer
		return false
	end

	if parent_bundle_offer then
		local bundle_info = parent_bundle_offer.bundleInfo

		if bundle_info then
			for i = 1, #bundle_info do
				local bundle_offer = bundle_info[i]

				if bundle_offer and bundle_offer.offerId == offer.offerId then
					return true
				end
			end
		end

		parent_bundle_offer = nil
	end

	return false
end
