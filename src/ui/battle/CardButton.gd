extends Button
class_name CardButton

signal card_requested(runtime_id: String)
signal card_hovered(runtime_id: String)
signal card_unhovered(runtime_id: String)

const ART_PATH_TEMPLATE := "res://assets/icons/cards/%s.png"
const FRAME_FILL := Color(0.09, 0.10, 0.13, 0.96)
const NAME_BAR_COLOR := Color(0.03, 0.04, 0.06, 0.84)
const BADGE_DARK := Color(0.07, 0.08, 0.10, 0.88)
const BADGE_ACTIVE := Color(0.16, 0.44, 0.70, 0.92)
const COST_BADGE_COLOR := Color(0.12, 0.72, 0.32, 0.96)
const LOADOUT_COST_BADGE_COLOR := Color(0.88, 0.61, 0.20, 0.98)
const TEXT_LIGHT := Color(0.97, 0.96, 0.93, 1.0)
const COOLDOWN_SHADE := Color(0.01, 0.02, 0.03, 0.70)
const PROGRESS_EDGE := Color(1.0, 0.95, 0.72, 0.38)
const BLEACH_COLOR := Color(1.0, 1.0, 1.0, 0.34)
const TIMELINE_NEXT_BADGE := Color(1.0, 0.70, 0.16, 0.96)
const EFFECT_CHIP_FILL := Color(0.025, 0.035, 0.050, 0.91)
const EFFECT_CHIP_BORDER := Color(0.66, 0.78, 0.84, 0.58)
const EFFECT_REMAINDER_FILL := Color(0.08, 0.12, 0.16, 0.94)
const COMMON_BORDER := Color(0.88, 0.80, 0.67, 1.0)
const RARE_BORDER := Color(0.47, 0.86, 0.90, 1.0)
const EPIC_BORDER := Color(0.97, 0.69, 0.34, 1.0)
const LEGENDARY_BORDER := Color(1.0, 0.93, 0.48, 1.0)
const ACTIVE_PLAYER_BORDER := Color(0.24, 0.56, 1.0, 1.0)
const ACTIVE_ENEMY_BORDER := Color(0.95, 0.28, 0.25, 1.0)
const TOOLTIP_BUFF_COLOR := "#72d36f"
const TOOLTIP_NERF_COLOR := "#ff6868"
const TOOLTIP_STATUS_COLOR := "#ffd45a"
const NAME_FONT_MAX_SIZE: int = 15
const NAME_FONT_MIN_SIZE: int = 10

static var _texture_cache: Dictionary = {}
static var _use_legacy_tooltips: bool = false


static func warm_texture_cache(card_ids: Array[String]) -> int:
	var warmed_count: int = 0
	for card_id in card_ids:
		if _load_card_texture(card_id) != null:
			warmed_count += 1
	return warmed_count


static func get_cached_texture_count() -> int:
	return _texture_cache.size()


var runtime_id: String = ""
var _can_use: bool = false
var _click_enabled: bool = true
var _recovery_ratio: float = 1.0
var _tooltip_bbcode: String = ""
var _simple_tooltip_text: String = ""
var _simple_tooltip_bbcode: String = ""
var _legacy_tooltip_text: String = ""
var _legacy_tooltip_bbcode: String = ""
var _comparison_card_override: CardDef

var _art_rect: TextureRect
var _bleach_overlay: ColorRect
var _frame_overlay: Panel
var _cooldown_shade: ColorRect
var _progress_edge: ColorRect
var _name_bar: ColorRect
var _name_label: Label
var _state_badge: ColorRect
var _state_label: Label
var _cost_badge: ColorRect
var _cost_label: Label
var _loadout_cost_badge: ColorRect
var _loadout_cost_label: Label
var _meta_badge: ColorRect
var _meta_label: Label
var _timeline_next_badge: ColorRect
var _timeline_next_label: Label
var _repeat_badge: Panel
var _repeat_label: Label
var _reservation_badge: Panel
var _reservation_label: Label
var _reservation_icon: TextureRect
var _timing_badge: ColorRect
var _timing_icon: TextureRect
var _timing_label: Label
var _effect_strip: Control
var _effect_chip_panels: Array[Panel] = []
var _effect_chip_icons: Array[TextureRect] = []
var _effect_chip_labels: Array[RichTextLabel] = []
var _effect_remainder_badge: Panel
var _effect_remainder_label: Label
var _tile_size: Vector2 = Vector2(108.0, 108.0)
var _face_summaries: Array[Dictionary] = []
var _face_cast_time: float = 0.0
var _face_data_key: Array = []
var _face_layout_key: Array = []
var _face_revision: int = 0
var _tooltip_cache_key: Array = []
var _cached_tooltips: Array[String] = []
var _frame_key: Array = []


func _ready() -> void:
	_ensure_visuals()


static func get_tile_extent(art_size: Vector2) -> Vector2:
	var width: float = maxf(48.0, art_size.x)
	return Vector2(width, width + _header_height(width) + _name_height(width))


static func _header_height(width: float) -> float:
	return 32.0 if width >= 112.0 else 26.0


static func _name_height(width: float) -> float:
	return 30.0 if width >= 140.0 else 28.0


func set_tile_size(art_size: Vector2) -> void:
	_tile_size = Vector2.ONE * maxf(48.0, art_size.x)
	custom_minimum_size = get_tile_extent(_tile_size)
	size = custom_minimum_size
	if _art_rect != null:
		call_deferred("_refresh_card_face")


func get_art_rect() -> Rect2:
	var width: float = minf(_tile_size.x, maxf(48.0, size.x))
	return Rect2(Vector2((size.x - width) * 0.5, _header_height(width)), Vector2.ONE * width)


func _place_rect(control: Control, rect: Rect2) -> void:
	if control.get_rect().is_equal_approx(rect) and control.anchor_left == 0.0 and control.anchor_top == 0.0 and control.anchor_right == 0.0 and control.anchor_bottom == 0.0:
		return
	control.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	control.position = rect.position
	control.size = rect.size


func set_bleach_enabled(enabled: bool, amount: float = BLEACH_COLOR.a) -> void:
	_ensure_visuals()
	_bleach_overlay.visible = enabled
	_bleach_overlay.color = Color(BLEACH_COLOR.r, BLEACH_COLOR.g, BLEACH_COLOR.b, clampf(amount, 0.0, 1.0))
	if enabled:
		_bleach_overlay.z_index = 100
		move_child(_bleach_overlay, get_child_count() - 1)


func bind(
	card_def: CardDef,
	runtime_state: CardRuntimeState,
	can_use: bool,
	click_enabled: bool = true,
	blocked_reason: String = "",
	comparison_card_def: CardDef = null
) -> void:
	_ensure_visuals()
	_comparison_card_override = comparison_card_def
	runtime_id = runtime_state.runtime_id
	_click_enabled = click_enabled
	_can_use = can_use and click_enabled
	text = ""
	_art_rect.texture = _get_card_texture(card_def.id)
	_set_card_name(card_def.name)
	_set_cost_value(card_def.active_slot_cost)
	_set_card_face_data(card_def)

	var meta_text: String = "%dS" % card_def.active_slot_cost
	var tooltip_blocked: String = ""
	var modulate_color: Color = Color(1.0, 1.0, 1.0, 1.0)
	var recovery_ratio: float = 1.0

	match runtime_state.state:
		CardRuntimeState.CardState.READY:
			if can_use:
				meta_text = Localization.get_text("card.meta.ready", "ready")
			elif click_enabled:
				tooltip_blocked = blocked_reason
				if tooltip_blocked == "":
					tooltip_blocked = Localization.get_text("card.blocked_slots", "Blocked: active slots full")
				modulate_color = Color(0.84, 0.84, 0.84, 1.0)
		CardRuntimeState.CardState.PREPARING:
			meta_text = Localization.get_text("card.meta.casting", "casting")
		CardRuntimeState.CardState.COOLDOWN:
			meta_text = "%.1fs" % runtime_state.get_display_cooldown_remaining()
			recovery_ratio = _compute_cooldown_ratio(card_def, runtime_state)
		CardRuntimeState.CardState.DISABLED:
			modulate_color = Color(0.72, 0.72, 0.72, 1.0)
		CardRuntimeState.CardState.INTERRUPTED:
			modulate_color = Color(0.78, 0.78, 0.78, 1.0)

	_state_label.text = ""
	_state_badge.visible = false
	_set_timeline_indicators(false, false)
	_meta_label.text = meta_text
	_meta_badge.visible = true
	_meta_badge.color = BADGE_DARK
	modulate = modulate_color
	set_bleach_enabled(false)
	_set_mouse_cursor(_can_use)
	_apply_frame(_get_rarity_border(card_def.rarity))
	_set_recovery_ratio(recovery_ratio)
	_bind_cached_tooltips(card_def, tooltip_blocked)


func bind_preview(
	card_def: CardDef,
	preview_id: String,
	click_enabled: bool = false,
	badge_text: String = "CARD",
	comparison_card_def: CardDef = null,
	loadout_cost: int = -1
) -> void:
	_ensure_visuals()
	_comparison_card_override = comparison_card_def
	runtime_id = preview_id
	_click_enabled = click_enabled
	_can_use = click_enabled
	text = ""
	modulate = Color(1.0, 1.0, 1.0, 1.0)
	_art_rect.texture = _get_card_texture(card_def.id)
	_set_card_name(card_def.name)
	_set_cost_value(card_def.active_slot_cost)
	if loadout_cost >= 0:
		if _loadout_cost_badge == null:
			_loadout_cost_badge = _create_cost_badge("LoadoutCostBadge", "LoadoutCost", LOADOUT_COST_BADGE_COLOR)
			_loadout_cost_label = _loadout_cost_badge.get_node("LoadoutCost") as Label
		_loadout_cost_badge.show()
		_loadout_cost_label.text = str(loadout_cost)
	_set_card_face_data(card_def)
	_state_label.text = ""
	_state_badge.visible = false
	_set_timeline_indicators(false, false)
	_meta_label.text = ""
	_meta_badge.visible = false
	_meta_badge.color = BADGE_DARK
	set_bleach_enabled(false)
	_apply_frame(_get_rarity_border(card_def.rarity))
	_set_mouse_cursor(_can_use)
	_set_recovery_ratio(1.0)
	_bind_cached_tooltips(card_def)
	if _loadout_cost_badge != null:
		_refresh_card_face()


func bind_balance_preview(card_def: CardDef, comparison: CardDef) -> void:
	bind_preview(card_def, card_def.id, false, "", comparison)
	# A draft must never fall back to the published grade table on right click.
	_set_tooltip_variants(_simple_tooltip_text, _simple_tooltip_bbcode, _simple_tooltip_text, _simple_tooltip_bbcode)


func bind_active(card_def: CardDef, instance: ActiveCardInstance, battle_time: float, comparison_card_def: CardDef = null) -> void:
	_ensure_visuals()
	_comparison_card_override = comparison_card_def
	runtime_id = instance.runtime_id
	_click_enabled = false
	_can_use = false
	text = ""
	modulate = Color(1.0, 1.0, 1.0, 1.0)
	_art_rect.texture = _get_card_texture(card_def.id)
	_set_card_name(card_def.name)
	_set_cost_value(card_def.active_slot_cost)
	_set_card_face_data(card_def)
	_state_label.text = ""
	_state_badge.visible = false
	_set_timeline_indicators(false, false)

	_meta_label.text = Localization.get_text("card.meta.casting", "casting")
	_meta_badge.visible = true
	_meta_badge.color = BADGE_DARK
	set_bleach_enabled(false)
	_apply_frame(_get_active_border(instance.owner_side))
	_set_mouse_cursor(false)
	_set_recovery_ratio(_compute_active_ratio(instance, battle_time))
	_bind_cached_tooltips(card_def)


func bind_timeline(
	card_def: CardDef,
	entry: TimelineEntry,
	battle_time: float,
	is_next: bool = false,
	friendly_side: String = "player",
	comparison_card_def: CardDef = null
) -> void:
	_ensure_visuals()
	_comparison_card_override = comparison_card_def
	runtime_id = entry.runtime_id
	_click_enabled = false
	_can_use = false
	text = ""
	modulate = Color(1.0, 1.0, 1.0, 1.0)
	_art_rect.texture = _get_card_texture(card_def.id)
	_set_card_name(card_def.name)
	_set_cost_value(card_def.active_slot_cost)
	_set_card_face_data(card_def)
	_state_label.text = ""
	_state_badge.visible = false

	var remaining: float = maxf(0.0, entry.scheduled_time - battle_time)
	_meta_label.text = "%.1fs" % remaining
	_meta_badge.visible = true
	_meta_badge.color = BADGE_ACTIVE if is_next else BADGE_DARK
	set_bleach_enabled(false)
	var display_side: String = "player" if entry.owner_side == friendly_side else "enemy"
	if entry.owner_side == FatigueRules.SIDE:
		display_side = FatigueRules.SIDE
		_cost_badge.visible = false
	_apply_frame(_get_active_border(display_side), 4 if is_next else 2, 8 if is_next else 4)
	_set_mouse_cursor(false)
	_set_recovery_ratio(1.0)
	_set_timeline_indicators(true, is_next)
	_bind_cached_tooltips(card_def)
	if entry.owner_side == FatigueRules.SIDE:
		var fatigue_tooltip: String = FatigueRules.get_tooltip(entry.fatigue_damage)
		_set_tooltip_variants(fatigue_tooltip, _escape_bbcode(fatigue_tooltip), fatigue_tooltip, _escape_bbcode(fatigue_tooltip))


func append_tooltip_line(line_text: String, line_bbcode: String = "") -> void:
	if line_text == "":
		return
	if line_bbcode == "":
		line_bbcode = _escape_bbcode(line_text)
	_simple_tooltip_text = _append_tooltip_text(_simple_tooltip_text, line_text)
	_simple_tooltip_bbcode = _append_tooltip_text(_simple_tooltip_bbcode, line_bbcode)
	_legacy_tooltip_text = _append_tooltip_text(_legacy_tooltip_text, line_text)
	_legacy_tooltip_bbcode = _append_tooltip_text(_legacy_tooltip_bbcode, line_bbcode)
	_apply_stored_tooltip_mode()


func _on_pressed() -> void:
	if not _click_enabled or not _can_use or runtime_id == "":
		return
	card_requested.emit(runtime_id)


func _on_mouse_entered() -> void:
	if _frame_overlay != null:
		_frame_overlay.self_modulate = Color(1.2, 1.2, 1.2)
	if runtime_id == "":
		return
	card_hovered.emit(runtime_id)


func _on_mouse_exited() -> void:
	if _frame_overlay != null:
		_frame_overlay.self_modulate = Color.WHITE
	if runtime_id == "":
		return
	card_unhovered.emit(runtime_id)


func _on_gui_input(event: InputEvent) -> void:
	var mouse_button_event: InputEventMouseButton = event as InputEventMouseButton
	if mouse_button_event == null:
		return
	if mouse_button_event.button_index != MOUSE_BUTTON_RIGHT or not mouse_button_event.pressed:
		return
	_use_legacy_tooltips = not _use_legacy_tooltips
	get_tree().call_group("CardButtons", "_apply_stored_tooltip_mode")
	accept_event()


func _make_custom_tooltip(for_text: String) -> Object:
	var panel: PanelContainer = PanelContainer.new()
	panel.name = "CardTooltipPopup"
	panel.custom_minimum_size = Vector2(460.0, 0.0)

	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_bottom", 8)
	panel.add_child(margin)

	var label: RichTextLabel = RichTextLabel.new()
	label.name = "CardTooltipText"
	label.bbcode_enabled = true
	label.fit_content = true
	label.scroll_active = false
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(440.0, 0.0)
	if _tooltip_bbcode != "":
		label.text = _tooltip_bbcode
	else:
		label.text = _escape_bbcode(for_text)
	margin.add_child(label)
	return panel


func _ensure_visuals() -> void:
	if _art_rect != null:
		return

	focus_mode = Control.FOCUS_NONE
	flat = true
	clip_contents = true
	size_flags_horizontal = 0
	size_flags_vertical = 0
	if custom_minimum_size == Vector2.ZERO:
		set_tile_size(_tile_size)

	if not pressed.is_connected(_on_pressed):
		pressed.connect(_on_pressed)
	if not resized.is_connected(_update_cooldown_mask):
		resized.connect(_update_cooldown_mask)
	if not resized.is_connected(_fit_name_label_to_text):
		resized.connect(_fit_name_label_to_text)
	if not resized.is_connected(_refresh_card_face):
		resized.connect(_refresh_card_face)
	if not mouse_entered.is_connected(_on_mouse_entered):
		mouse_entered.connect(_on_mouse_entered)
	if not mouse_exited.is_connected(_on_mouse_exited):
		mouse_exited.connect(_on_mouse_exited)
	if not gui_input.is_connected(_on_gui_input):
		gui_input.connect(_on_gui_input)
	if not is_in_group("CardButtons"):
		add_to_group("CardButtons")

	_art_rect = TextureRect.new()
	_art_rect.name = "Art"
	_art_rect.anchor_right = 1.0
	_art_rect.anchor_bottom = 1.0
	_art_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_configure_overlay(_art_rect)
	add_child(_art_rect)

	_bleach_overlay = ColorRect.new()
	_bleach_overlay.name = "BleachOverlay"
	_bleach_overlay.anchor_right = 1.0
	_bleach_overlay.anchor_bottom = 1.0
	_bleach_overlay.color = BLEACH_COLOR
	_bleach_overlay.visible = false
	_bleach_overlay.z_index = 100
	_configure_overlay(_bleach_overlay)
	add_child(_bleach_overlay)

	_frame_overlay = Panel.new()
	_frame_overlay.name = "FrameOverlay"
	_frame_overlay.anchor_right = 1.0
	_frame_overlay.anchor_bottom = 1.0
	_configure_overlay(_frame_overlay)
	add_child(_frame_overlay)

	_cooldown_shade = ColorRect.new()
	_cooldown_shade.name = "CooldownShade"
	_cooldown_shade.anchor_bottom = 1.0
	_cooldown_shade.color = COOLDOWN_SHADE
	_configure_overlay(_cooldown_shade)
	add_child(_cooldown_shade)

	_progress_edge = ColorRect.new()
	_progress_edge.name = "ProgressEdge"
	_progress_edge.anchor_bottom = 1.0
	_progress_edge.color = PROGRESS_EDGE
	_configure_overlay(_progress_edge)
	add_child(_progress_edge)

	_name_bar = ColorRect.new()
	_name_bar.name = "NameBar"
	_name_bar.anchor_top = 1.0
	_name_bar.anchor_right = 1.0
	_name_bar.anchor_bottom = 1.0
	_name_bar.offset_top = -34.0
	_name_bar.color = NAME_BAR_COLOR
	_configure_overlay(_name_bar)
	add_child(_name_bar)

	_name_label = Label.new()
	_name_label.name = "Name"
	_name_label.anchor_right = 1.0
	_name_label.anchor_bottom = 1.0
	_name_label.offset_left = 8.0
	_name_label.offset_top = 4.0
	_name_label.offset_right = -8.0
	_name_label.offset_bottom = -4.0
	_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_name_label.clip_text = true
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_name_label.add_theme_color_override("font_color", TEXT_LIGHT)
	_configure_overlay(_name_label)
	_name_bar.add_child(_name_label)

	_effect_strip = Control.new()
	_effect_strip.name = "EffectStrip"
	_effect_strip.anchor_right = 1.0
	_effect_strip.anchor_bottom = 1.0
	_configure_overlay(_effect_strip)
	add_child(_effect_strip)
	for chip_index in range(2):
		_create_effect_chip(chip_index)

	_effect_remainder_badge = Panel.new()
	_effect_remainder_badge.name = "EffectRemainder"
	_effect_remainder_badge.add_theme_stylebox_override("panel", _make_effect_chip_style(EFFECT_REMAINDER_FILL, EFFECT_CHIP_BORDER))
	_effect_remainder_badge.visible = false
	_configure_overlay(_effect_remainder_badge)
	_effect_strip.add_child(_effect_remainder_badge)

	_effect_remainder_label = Label.new()
	_effect_remainder_label.name = "Count"
	_effect_remainder_label.anchor_right = 1.0
	_effect_remainder_label.anchor_bottom = 1.0
	_effect_remainder_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_effect_remainder_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_effect_remainder_label.add_theme_color_override("font_color", TEXT_LIGHT)
	_effect_remainder_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.86))
	_effect_remainder_label.add_theme_constant_override("outline_size", 2)
	_effect_remainder_label.add_theme_font_size_override("font_size", 11)
	_configure_overlay(_effect_remainder_label)
	_effect_remainder_badge.add_child(_effect_remainder_label)

	_state_badge = ColorRect.new()
	_state_badge.name = "StateBadge"
	_state_badge.visible = false
	_configure_overlay(_state_badge)
	add_child(_state_badge)

	_state_label = Label.new()
	_state_label.name = "State"
	_state_label.visible = false
	_configure_overlay(_state_label)
	_state_badge.add_child(_state_label)

	_cost_badge = _create_cost_badge("CostBadge", "Cost", COST_BADGE_COLOR)
	_cost_badge.offset_left = -5.0
	_cost_badge.offset_top = -5.0
	_cost_badge.offset_right = 25.0
	_cost_badge.offset_bottom = 25.0
	_cost_label = _cost_badge.get_node("Cost") as Label

	_meta_badge = ColorRect.new()
	_meta_badge.name = "MetaBadge"
	_meta_badge.anchor_left = 1.0
	_meta_badge.anchor_right = 1.0
	_meta_badge.offset_left = -66.0
	_meta_badge.offset_top = 8.0
	_meta_badge.offset_right = -8.0
	_meta_badge.offset_bottom = 30.0
	_configure_overlay(_meta_badge)
	add_child(_meta_badge)

	_meta_label = Label.new()
	_meta_label.name = "Meta"
	_meta_label.anchor_right = 1.0
	_meta_label.anchor_bottom = 1.0
	_meta_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_meta_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_meta_label.add_theme_color_override("font_color", TEXT_LIGHT)
	_configure_overlay(_meta_label)
	_meta_badge.add_child(_meta_label)

	_timing_badge = ColorRect.new()
	_timing_badge.name = "TimingBadge"
	_timing_badge.color = BADGE_DARK
	_timing_badge.visible = false
	_configure_overlay(_timing_badge)
	add_child(_timing_badge)

	_timing_icon = TextureRect.new()
	_timing_icon.name = "Icon"
	_timing_icon.texture = CardEffectIconFactory.get_icon("time")
	_timing_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_timing_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_configure_overlay(_timing_icon)
	_timing_badge.add_child(_timing_icon)

	_timing_label = Label.new()
	_timing_label.name = "Value"
	_timing_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_timing_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_timing_label.add_theme_color_override("font_color", TEXT_LIGHT)
	_timing_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.84))
	_timing_label.add_theme_constant_override("outline_size", 2)
	_timing_label.add_theme_font_size_override("font_size", 11)
	_configure_overlay(_timing_label)
	_timing_badge.add_child(_timing_label)

	_timeline_next_badge = ColorRect.new()
	_timeline_next_badge.name = "TimelineNextBadge"
	_timeline_next_badge.visible = false
	_timeline_next_badge.offset_left = 38.0
	_timeline_next_badge.offset_top = 8.0
	_timeline_next_badge.offset_right = 94.0
	_timeline_next_badge.offset_bottom = 30.0
	_timeline_next_badge.color = TIMELINE_NEXT_BADGE
	_configure_overlay(_timeline_next_badge)
	add_child(_timeline_next_badge)

	_timeline_next_label = Label.new()
	_timeline_next_label.name = "Next"
	_timeline_next_label.anchor_right = 1.0
	_timeline_next_label.anchor_bottom = 1.0
	_timeline_next_label.text = Localization.get_text("timeline.next", "NEXT")
	_timeline_next_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_timeline_next_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_timeline_next_label.add_theme_color_override("font_color", Color(0.06, 0.04, 0.02, 1.0))
	_configure_overlay(_timeline_next_label)
	_timeline_next_badge.add_child(_timeline_next_label)
	_repeat_badge = Panel.new(); _repeat_badge.name = "RepeatBadge"; _repeat_badge.visible = false
	_repeat_badge.add_theme_stylebox_override("panel", _make_effect_chip_style(Color(0.035, 0.12, 0.18, 0.96), Color("f6cf68")))
	_configure_overlay(_repeat_badge); add_child(_repeat_badge)
	_repeat_label = Label.new(); _repeat_label.name = "RepeatCount"; _repeat_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_repeat_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; _repeat_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_repeat_label.add_theme_color_override("font_color", Color("f6cf68")); _repeat_label.add_theme_font_size_override("font_size", 15)
	_configure_overlay(_repeat_label); _repeat_badge.add_child(_repeat_label)
	_reservation_badge = Panel.new(); _reservation_badge.name = "ReservationBadge"; _reservation_badge.visible = false
	_reservation_badge.add_theme_stylebox_override("panel", _make_effect_chip_style(Color(0.035, 0.12, 0.18, 0.96), Color("70dfc0")))
	_configure_overlay(_reservation_badge); add_child(_reservation_badge)
	_reservation_icon = TextureRect.new(); _reservation_icon.position = Vector2(2, 2); _reservation_icon.size = Vector2(19, 19)
	_reservation_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE; _configure_overlay(_reservation_icon); _reservation_badge.add_child(_reservation_icon)
	_reservation_label = Label.new(); _reservation_label.position = Vector2(21, 0); _reservation_label.size = Vector2(15, 23)
	_reservation_label.add_theme_font_size_override("font_size", 13); _configure_overlay(_reservation_label); _reservation_badge.add_child(_reservation_label)

	_apply_frame(COMMON_BORDER)
	_update_cooldown_mask()
	_refresh_card_face()


func _configure_overlay(control: Control) -> void:
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_effect_repeats(count: int) -> void:
	_ensure_visuals()
	_repeat_badge.visible = count > 1
	_repeat_label.text = "x%d" % maxi(1, count)


func set_reservations(entries: Array[Dictionary]) -> void:
	_ensure_visuals()
	_reservation_badge.visible = not entries.is_empty()
	_reservation_label.text = str(entries.size())
	var hostile: bool = entries.any(func(entry: Dictionary) -> bool: return bool(entry.get("hostile", false)))
	_reservation_icon.texture = CardEffectIconFactory.get_icon("status:reservation_hex" if hostile else "status:reservation_boost")
	for entry: Dictionary in entries: append_tooltip_line(ReservedCardRules.kind_name(entry.get("reservation", "")) + ": " + ReservedCardRules.describe(entry))


func _create_effect_chip(chip_index: int) -> void:
	var panel: Panel = Panel.new()
	panel.name = "EffectChip%d" % (chip_index + 1)
	panel.add_theme_stylebox_override("panel", _make_effect_chip_style(EFFECT_CHIP_FILL, EFFECT_CHIP_BORDER))
	panel.visible = false
	_configure_overlay(panel)
	_effect_strip.add_child(panel)
	_effect_chip_panels.append(panel)

	var icon: TextureRect = TextureRect.new()
	icon.name = "Icon"
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_configure_overlay(icon)
	panel.add_child(icon)
	_effect_chip_icons.append(icon)

	var value_label: RichTextLabel = RichTextLabel.new()
	value_label.name = "Value"
	value_label.bbcode_enabled = true
	value_label.fit_content = false
	value_label.scroll_active = false
	value_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	value_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	value_label.add_theme_color_override("default_color", TEXT_LIGHT)
	value_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.88))
	value_label.add_theme_constant_override("outline_size", 2)
	value_label.add_theme_font_size_override("normal_font_size", 11)
	_configure_overlay(value_label)
	panel.add_child(value_label)
	_effect_chip_labels.append(value_label)


func _make_effect_chip_style(fill_color: Color, border_color: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = fill_color
	style.border_color = border_color
	style.border_width_left = 1
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 1
	style.corner_radius_top_left = 6
	style.corner_radius_top_right = 6
	style.corner_radius_bottom_left = 6
	style.corner_radius_bottom_right = 6
	style.content_margin_left = 0.0
	style.content_margin_top = 0.0
	style.content_margin_right = 0.0
	style.content_margin_bottom = 0.0
	return style


func _set_card_face_data(card_def: CardDef) -> void:
	var key: Array = [_card_presentation_key(card_def), _card_presentation_key(_get_comparison_card(card_def)), Localization.get_language()]
	if key == _face_data_key:
		return
	_face_data_key = key.duplicate(true)
	_face_revision += 1
	_face_summaries = CardFaceSummaryResolver.build_summaries(card_def, _get_comparison_card(card_def))
	_face_cast_time = maxf(0.0, card_def.cast_time)
	_refresh_card_face()
	call_deferred("_refresh_card_face")


func _refresh_card_face() -> void:
	if _effect_strip == null or _name_bar == null:
		return
	var show_loadout_cost: bool = _loadout_cost_badge != null and _loadout_cost_badge.visible
	var key: Array = [size, _tile_size, _face_revision, _name_label.text, _meta_badge.visible, _timeline_next_badge.visible, show_loadout_cost]
	if key == _face_layout_key:
		return
	_face_layout_key = key

	var art: Rect2 = get_art_rect()
	var resolved_width: float = art.size.x
	var name_height: float = _name_height(resolved_width)
	var strip_height: float = 24.0 if resolved_width >= 112.0 else 18.0
	var strip_y: float = art.position.y - strip_height - 8.0
	_place_rect(_art_rect, art)
	_place_rect(_frame_overlay, art)
	_place_rect(_bleach_overlay, art)
	_place_rect(_name_bar, Rect2(Vector2(art.position.x, art.end.y + 3.0), Vector2(resolved_width, name_height - 3.0)))
	_place_rect(_effect_strip, Rect2(Vector2(art.position.x, 0.0), Vector2(resolved_width, art.position.y)))
	_place_rect(_repeat_badge, Rect2(art.end - Vector2(40, 27), Vector2(36, 23)))
	_place_rect(_reservation_badge, Rect2(Vector2(art.position.x + 4, art.end.y - 27), Vector2(36, 23)))

	var has_summary: bool = not _face_summaries.is_empty()
	_name_label.offset_left = 4.0
	_name_label.offset_top = 1.0
	_name_label.offset_right = -4.0
	_name_label.offset_bottom = -1.0

	var row_height: float = 20.0 if resolved_width >= 112.0 else 18.0
	var cost_width: float = 26.0 if resolved_width >= 112.0 else 22.0
	var row_y: float = art.position.y + 5.0
	_place_rect(_cost_badge, Rect2(art.position + Vector2(0.0, -3.0), Vector2.ONE * cost_width))
	_cost_label.add_theme_font_size_override("font_size", 16 if resolved_width >= 112.0 else 14)
	if show_loadout_cost:
		_place_rect(_loadout_cost_badge, Rect2(Vector2(art.position.x, art.end.y - cost_width + 3.0), Vector2.ONE * cost_width))
		_loadout_cost_label.add_theme_font_size_override("font_size", _cost_label.get_theme_font_size("font_size"))
	var meta_width: float = minf(62.0, resolved_width - cost_width - 8.0)
	if resolved_width >= 112.0:
		meta_width = clampf(resolved_width * 0.4, 44.0, 62.0)
	_place_rect(_meta_badge, Rect2(Vector2(art.end.x - meta_width - 4.0, row_y), Vector2(meta_width, row_height)))
	_meta_label.add_theme_font_size_override("font_size", 13 if resolved_width >= 156.0 else 11)

	# Stack cast time below the live state instead of squeezing both into one row.
	var timing_width: float = 52.0
	var show_timing: bool = has_summary and resolved_width >= 112.0 and not _timeline_next_badge.visible
	_timing_badge.visible = show_timing
	if show_timing:
		var timing_y: float = row_y + row_height + 3.0 if _meta_badge.visible else row_y
		_place_rect(_timing_badge, Rect2(Vector2(art.end.x - timing_width - 4.0, timing_y), Vector2(timing_width, row_height)))
		_timing_icon.position = Vector2(2.0, 2.0)
		_timing_icon.size = Vector2(12.0, 12.0)
		_timing_label.position = Vector2(14.0, 0.0)
		_timing_label.size = Vector2(timing_width - 14.0, row_height)
		_timing_label.add_theme_font_size_override("font_size", 10 if timing_width < 48.0 else 11)
		_timing_label.text = "%ss" % _format_face_number(_face_cast_time, 1, false)

	_place_rect(_timeline_next_badge, Rect2(Vector2(art.position.x + cost_width + 4.0, row_y), Vector2(maxf(0.0, resolved_width - cost_width - meta_width - 12.0), row_height)))
	_timeline_next_label.add_theme_font_size_override("font_size", 12)
	_update_cooldown_mask()

	_effect_strip.visible = has_summary
	if not has_summary:
		for hidden_panel in _effect_chip_panels:
			hidden_panel.visible = false
		_effect_remainder_badge.visible = false
		_fit_name_label_to_text()
		return

	var visible_limit: int = 2 if resolved_width >= 104.0 else 1
	var visible_count: int = mini(visible_limit, _face_summaries.size())
	var remaining_count: int = maxi(0, _face_summaries.size() - visible_count)
	var outer_margin: float = 4.0
	var chip_gap: float = 3.0
	var remainder_width: float = 25.0 if remaining_count > 0 else 0.0
	var occupied_gaps: int = maxi(0, visible_count - 1) + (1 if remaining_count > 0 else 0)
	var available_chip_width: float = resolved_width - outer_margin * 2.0 - remainder_width - chip_gap * float(occupied_gaps)
	var chip_width: float = maxf(26.0, available_chip_width / float(maxi(1, visible_count)))
	var cursor_x: float = outer_margin
	var icon_size: float = 18.0 if strip_height >= 24.0 else (15.0 if strip_height >= 20.0 else 13.0)
	var show_delta: bool = chip_width >= 50.0

	for chip_index in range(_effect_chip_panels.size()):
		var panel: Panel = _effect_chip_panels[chip_index]
		if chip_index >= visible_count:
			panel.visible = false
			continue
		var summary: Dictionary = _face_summaries[chip_index]
		panel.visible = true
		panel.position = Vector2(cursor_x, strip_y)
		panel.size = Vector2(chip_width, strip_height)
		var icon: TextureRect = _effect_chip_icons[chip_index]
		icon.texture = CardEffectIconFactory.get_icon(String(summary.get("icon_id", "effect")))
		icon.position = Vector2(3.0, (strip_height - icon_size) * 0.5)
		icon.size = Vector2(icon_size, icon_size)
		var value_label: RichTextLabel = _effect_chip_labels[chip_index]
		value_label.position = Vector2(icon_size + 4.0, 0.0)
		value_label.size = Vector2(maxf(1.0, chip_width - icon_size - 6.0), strip_height)
		value_label.add_theme_font_size_override("normal_font_size", 12 if strip_height >= 24.0 else 10)
		value_label.text = _build_face_value_bbcode(summary, show_delta)
		cursor_x += chip_width + chip_gap

	_effect_remainder_badge.visible = remaining_count > 0
	if remaining_count > 0:
		_effect_remainder_badge.position = Vector2(cursor_x, strip_y)
		_effect_remainder_badge.size = Vector2(remainder_width, strip_height)
		_effect_remainder_label.text = "+%d" % remaining_count
		_effect_remainder_label.add_theme_font_size_override("font_size", 12 if strip_height >= 24.0 else 10)

	_fit_name_label_to_text()


func _build_face_value_bbcode(summary: Dictionary, show_delta: bool) -> String:
	var value_text: String = String(summary.get("value_text", ""))
	var delta_text: String = String(summary.get("delta_text", ""))
	var delta_state: String = String(summary.get("delta_state", "neutral"))
	if value_text == "":
		return ""
	if delta_text == "" or delta_state == "neutral":
		return "[center]%s[/center]" % value_text

	var color: String = TOOLTIP_BUFF_COLOR if delta_state == "buff" else TOOLTIP_NERF_COLOR
	if show_delta:
		return "[center]%s[font_size=9][color=%s](%s)[/color][/font_size][/center]" % [value_text, color, delta_text]
	return "[center][color=%s]%s[/color][/center]" % [color, value_text]


func _format_face_number(value: float, decimals: int, force_sign: bool) -> String:
	var value_text: String
	if decimals <= 0 or is_equal_approx(value, roundf(value)):
		value_text = "%d" % int(roundf(value))
	else:
		var pattern: String = "%." + str(decimals) + "f"
		value_text = pattern % value
	if force_sign and value > 0.0:
		return "+%s" % value_text
	return value_text


func _set_card_name(card_name: String) -> void:
	if _name_label == null or _name_label.text == card_name:
		return
	_name_label.text = card_name
	_fit_name_label_to_text()
	call_deferred("_fit_name_label_to_text")


func _fit_name_label_to_text() -> void:
	if _name_label == null:
		return
	var resolved_width: float = size.x if size.x > 1.0 else custom_minimum_size.x
	var available_width: float = maxf(24.0, resolved_width - 10.0)
	var font: Font = _name_label.get_theme_font("font")
	var maximum_size: int = NAME_FONT_MAX_SIZE if resolved_width >= 104.0 else (13 if resolved_width >= 84.0 else 11)
	var minimum_size: int = mini(NAME_FONT_MIN_SIZE, maximum_size)
	var chosen_size: int = maximum_size
	if font != null and _name_label.text != "":
		chosen_size = minimum_size
		for candidate_size: int in range(maximum_size, minimum_size - 1, -1):
			var measured_size: Vector2 = font.get_string_size(_name_label.text, HORIZONTAL_ALIGNMENT_CENTER, -1.0, candidate_size)
			if measured_size.x <= available_width:
				chosen_size = candidate_size
				break
	_name_label.add_theme_font_size_override("font_size", chosen_size)


func _create_cost_badge(badge_name: String, label_name: String, badge_color: Color) -> ColorRect:
	var badge: ColorRect = ColorRect.new()
	badge.name = badge_name
	badge.color = badge_color
	_configure_overlay(badge)
	add_child(badge)
	var label: Label = Label.new()
	label.name = label_name
	label.anchor_right = 1.0
	label.anchor_bottom = 1.0
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", Color(0.95, 1.0, 0.88, 1.0))
	label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.88))
	label.add_theme_constant_override("outline_size", 3)
	label.add_theme_font_size_override("font_size", 16)
	_configure_overlay(label)
	badge.add_child(label)
	return badge


func _set_cost_value(cost: int) -> void:
	if _cost_badge == null or _cost_label == null:
		return
	_cost_badge.visible = true
	_cost_label.text = "%d" % maxi(0, cost)
	if _loadout_cost_badge != null:
		_loadout_cost_badge.hide()


func _apply_frame(border_color: Color, border_width: int = 2, overlay_width: int = 4) -> void:
	var key: Array = [border_color, border_width, overlay_width]
	if key == _frame_key:
		return
	_frame_key = key
	var hover_color: Color = border_color.lerp(Color(1.0, 1.0, 1.0, 1.0), 0.35)
	var pressed_color: Color = border_color.lerp(Color(1.0, 0.92, 0.72, 1.0), 0.45)
	add_theme_stylebox_override("normal", _make_stylebox(border_color, border_width))
	add_theme_stylebox_override("hover", _make_stylebox(hover_color, border_width + 1))
	add_theme_stylebox_override("pressed", _make_stylebox(pressed_color, border_width + 1))
	add_theme_stylebox_override("focus", _make_stylebox(pressed_color, border_width + 1))
	if _frame_overlay != null:
		_frame_overlay.add_theme_stylebox_override("panel", _make_overlay_stylebox(border_color, overlay_width))


func _make_stylebox(border_color: Color, _border_width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color.TRANSPARENT
	style.border_color = border_color
	style.set_border_width_all(0)
	style.corner_radius_top_left = 14
	style.corner_radius_top_right = 14
	style.corner_radius_bottom_left = 14
	style.corner_radius_bottom_right = 14
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.24)
	style.shadow_size = 0
	style.content_margin_left = 0.0
	style.content_margin_top = 0.0
	style.content_margin_right = 0.0
	style.content_margin_bottom = 0.0
	return style


func _make_overlay_stylebox(border_color: Color, border_width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	style.border_color = border_color
	style.border_width_left = border_width
	style.border_width_top = border_width
	style.border_width_right = border_width
	style.border_width_bottom = border_width
	style.corner_radius_top_left = 14
	style.corner_radius_top_right = 14
	style.corner_radius_bottom_left = 14
	style.corner_radius_bottom_right = 14
	style.content_margin_left = 0.0
	style.content_margin_top = 0.0
	style.content_margin_right = 0.0
	style.content_margin_bottom = 0.0
	return style


func _set_recovery_ratio(value: float) -> void:
	_recovery_ratio = clampf(value, 0.0, 1.0)
	_update_cooldown_mask()


func _set_timeline_indicators(show_timeline: bool, is_next: bool) -> void:
	if not show_timeline and _repeat_badge != null: _repeat_badge.visible = false
	if not show_timeline and _reservation_badge != null: _reservation_badge.visible = false
	if _timeline_next_badge != null:
		_timeline_next_badge.visible = show_timeline and is_next


func _set_mouse_cursor(enabled: bool) -> void:
	if enabled:
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	else:
		mouse_default_cursor_shape = Control.CURSOR_ARROW


func _update_cooldown_mask() -> void:
	if _cooldown_shade == null or _progress_edge == null:
		return

	var art: Rect2 = get_art_rect()
	var hidden_width: float = art.size.x * (1.0 - _recovery_ratio)
	_place_rect(_cooldown_shade, Rect2(art.position, Vector2(hidden_width, art.size.y)))
	_cooldown_shade.visible = hidden_width > 1.0

	if hidden_width <= 1.0 or _recovery_ratio <= 0.0 or _recovery_ratio >= 1.0:
		_progress_edge.visible = false
		return

	_progress_edge.visible = true
	var edge_left: float = maxf(0.0, hidden_width - 3.0)
	var edge_right: float = minf(art.size.x, hidden_width + 1.0)
	_place_rect(_progress_edge, Rect2(art.position + Vector2(edge_left, 0.0), Vector2(edge_right - edge_left, art.size.y)))


func _compute_cooldown_ratio(card_def: CardDef, runtime_state: CardRuntimeState) -> float:
	if card_def.recast_time <= 0.0:
		return 1.0
	return clampf(1.0 - (runtime_state.cooldown_remaining / card_def.recast_time), 0.0, 1.0)


func _compute_active_ratio(instance: ActiveCardInstance, battle_time: float) -> float:
	var total_duration: float = max(0.001, instance.scheduled_time - instance.created_at)
	var elapsed: float = clampf(battle_time - instance.created_at, 0.0, total_duration)
	return clampf(elapsed / total_duration, 0.0, 1.0)


func _compute_timeline_ratio(entry: TimelineEntry, battle_time: float) -> float:
	var total_duration: float = max(0.001, entry.scheduled_time - entry.created_at)
	var elapsed: float = clampf(battle_time - entry.created_at, 0.0, total_duration)
	return clampf(elapsed / total_duration, 0.0, 1.0)


func _build_hand_tooltip(card_def: CardDef, _tooltip_state: String, tooltip_blocked: String, _runtime_state: CardRuntimeState, rich: bool = false) -> String:
	var lines: Array[String] = _build_battle_tooltip_lines(card_def, rich)
	if tooltip_blocked != "":
		lines.append("")
		lines.append(tooltip_blocked)
	return "\n".join(lines)


func _card_presentation_key(card: CardDef) -> Array:
	if card == null:
		return []
	return [card.id, card.name, card.description, card.rarity, card.tags, card.boss_only, card.enemy_only,
		card.loadout_cost, card.active_slot_cost, card.cast_time, card.recast_time,
		card.target_type, card.effects, card.upgrade_profile, card.grade_overrides]


func _bind_cached_tooltips(card: CardDef, blocked: String = "") -> void:
	var key: Array = [Localization.get_language(), Database.presentation_revision,
		_card_presentation_key(card), _card_presentation_key(_get_comparison_card(card)),
		_card_presentation_key(Database.get_card(card.id))]
	if key != _tooltip_cache_key:
		# Snapshot values, not CardDef identity: combat context creates fresh copies,
		# and the balance lab can edit nested effect dictionaries in place.
		_tooltip_cache_key = key.duplicate(true)
		_cached_tooltips.assign([_build_preview_simple_tooltip(card), _build_preview_simple_tooltip(card, true),
			_build_legacy_tooltip(card), _build_legacy_tooltip(card, "", true)])
	var suffix: String = "\n\n" + blocked if blocked != "" else ""
	# Reset base text each bind so reservations/repeats cannot accumulate.
	_set_tooltip_variants(_cached_tooltips[0] + suffix, _cached_tooltips[1] + suffix,
		_cached_tooltips[2] + suffix, _cached_tooltips[3] + suffix)
	_refresh_card_face()


func _build_preview_simple_tooltip(card_def: CardDef, rich: bool = false) -> String:
	return "\n".join(_build_battle_tooltip_lines(card_def, rich))


func _build_preview_tooltip(card_def: CardDef, rich: bool = false) -> String:
	var comparison_card: CardDef = _get_comparison_card(card_def)
	var base_cast_time: float = card_def.cast_time
	var base_recast_time: float = card_def.recast_time
	if comparison_card != null:
		base_cast_time = comparison_card.cast_time
		base_recast_time = comparison_card.recast_time
	var lines: Array[String] = [
		card_def.name,
		card_def.description,
		"",
		Localization.get_textf("card.tooltip.rarity", "Rarity: {value}", {"value": Localization.get_rarity_name(card_def.rarity)}),
		Localization.get_textf("card.tooltip.tags", "Tags: {value}", {"value": _build_tags_text(card_def.tags)}),
		Localization.get_textf("card.tooltip.cast", "Cast: {value}s", {"value": _format_compared_float(card_def.cast_time, base_cast_time, 1, false, rich)}),
		Localization.get_textf("card.tooltip.recast", "Recast: {value}s", {"value": _format_compared_float(card_def.recast_time, base_recast_time, 1, false, rich)}),
		Localization.get_textf("card.tooltip.loadout_cost", "Loadout Cost: {cost}", {"cost": card_def.loadout_cost}),
		Localization.get_textf("card.tooltip.slots", "Slots: {value}", {"value": card_def.active_slot_cost}),
		Localization.get_textf("card.tooltip.target", "Target: {value}", {"value": Localization.get_target_name(card_def.target_type)}),
	]
	_append_effect_lines(lines, card_def, rich)
	_append_grade_lines(lines, card_def.id)
	return "\n".join(lines)


func _build_legacy_tooltip(card_def: CardDef, extra_note: String = "", rich: bool = false) -> String:
	var lines: Array[String] = []
	for raw_line in _build_preview_tooltip(card_def, rich).split("\n"):
		lines.append(String(raw_line))
	if extra_note != "":
		lines.append("")
		lines.append(extra_note)
	return "\n".join(lines)


func _build_active_tooltip(card_def: CardDef, _instance: ActiveCardInstance, _remaining: float, rich: bool = false) -> String:
	return "\n".join(_build_battle_tooltip_lines(card_def, rich))


func _build_timeline_tooltip(card_def: CardDef, _entry: TimelineEntry, _remaining: float, rich: bool = false) -> String:
	return "\n".join(_build_battle_tooltip_lines(card_def, rich))


func _build_battle_tooltip_lines(card_def: CardDef, rich: bool = false) -> Array[String]:
	var comparison_card: CardDef = _get_comparison_card(card_def)
	var base_cast_time: float = card_def.cast_time
	var base_recast_time: float = card_def.recast_time
	if comparison_card != null:
		base_cast_time = comparison_card.cast_time
		base_recast_time = comparison_card.recast_time

	var lines: Array[String] = [card_def.name]
	if card_def.boss_only:
		lines.append(Localization.get_text("card.boss_only", "Boss only - not collectible"))
	elif card_def.enemy_only:
		lines.append(Localization.get_text("card.enemy_only", "Enemy only - not collectible"))
	_append_battle_effect_lines(lines, card_def, rich)
	lines.append(Localization.get_textf("card.tooltip.cast", "Cast: {value}s", {
		"value": _format_compared_float(card_def.cast_time, base_cast_time, 1, false, rich),
	}))
	lines.append(Localization.get_textf("card.tooltip.recast", "Recast: {value}s", {
		"value": _format_compared_float(card_def.recast_time, base_recast_time, 1, false, rich),
	}))
	lines.append(Localization.get_textf("card.tooltip.loadout_cost", "Loadout Cost: {cost}", {
		"cost": card_def.loadout_cost,
	}))
	_append_status_detail_lines(lines, card_def, rich)
	return lines


func _build_tags_text(tags: Array[String]) -> String:
	return Localization.get_tags_text(tags)


func _set_tooltip_variants(simple_text: String, simple_bbcode: String, legacy_text: String, legacy_bbcode: String) -> void:
	_simple_tooltip_text = simple_text
	_simple_tooltip_bbcode = simple_bbcode
	_legacy_tooltip_text = legacy_text
	_legacy_tooltip_bbcode = legacy_bbcode
	_apply_stored_tooltip_mode()


func _append_tooltip_text(base_text: String, line_text: String) -> String:
	if base_text == "":
		return line_text
	return "%s\n%s" % [base_text, line_text]


func _apply_stored_tooltip_mode() -> void:
	if _use_legacy_tooltips:
		tooltip_text = _legacy_tooltip_text
		_tooltip_bbcode = _legacy_tooltip_bbcode
	else:
		tooltip_text = _simple_tooltip_text
		_tooltip_bbcode = _simple_tooltip_bbcode


func _get_comparison_card(card_def: CardDef) -> CardDef:
	if card_def == null:
		return null
	if _comparison_card_override != null and _comparison_card_override.id == card_def.id:
		return _comparison_card_override
	return Database.get_card(card_def.id)


func _format_compared_float(current_value: float, base_value: float, decimals: int, higher_is_beneficial: bool, rich: bool) -> String:
	var current_text: String = _format_float_value(current_value, decimals, false)
	var delta: float = current_value - base_value
	if absf(delta) < 0.001:
		return current_text

	var delta_text: String = _format_float_value(delta, decimals, true)
	var compared_text: String = "%s(%s)" % [current_text, delta_text]
	if not rich:
		return compared_text

	var is_beneficial: bool = delta > 0.0 if higher_is_beneficial else delta < 0.0
	var color: String = TOOLTIP_BUFF_COLOR if is_beneficial else TOOLTIP_NERF_COLOR
	return "%s[color=%s](%s)[/color]" % [current_text, color, delta_text]


func _format_float_value(value: float, decimals: int, force_sign: bool) -> String:
	if decimals <= 0:
		var int_value: int = int(roundf(value))
		if force_sign:
			if int_value >= 0:
				return "+%d" % int_value
			return "%d" % int_value
		return "%d" % int_value
	var pattern: String = "%." + str(decimals) + "f"
	var value_text: String = pattern % value
	if force_sign and value >= 0.0:
		return "+%s" % value_text
	return value_text


func _escape_bbcode(value: String) -> String:
	return value.replace("[", "[lb]").replace("]", "[rb]")


func _append_effect_lines(lines: Array[String], card_def: CardDef, rich: bool = false) -> void:
	var effect_lines: Array[String] = CardInfoFormatter.build_effect_lines(card_def, _get_comparison_card(card_def), rich)
	if effect_lines.is_empty():
		return
	lines.append(Localization.get_text("card.tooltip.effects", "Effects:"))
	for effect_line in effect_lines:
		lines.append("- %s" % effect_line)


func _append_battle_effect_lines(lines: Array[String], card_def: CardDef, rich: bool = false) -> void:
	var effect_lines: Array[String] = CardInfoFormatter.build_effect_lines(card_def, _get_comparison_card(card_def), rich)
	if effect_lines.is_empty():
		if card_def.description != "":
			lines.append("%s %s" % [
				Localization.get_text("card.tooltip.effects", "Effects:"),
				_highlight_status_names(card_def.description, card_def, rich),
			])
		return

	for effect_index in range(effect_lines.size()):
		var highlighted_line: String = _highlight_status_names(effect_lines[effect_index], card_def, rich)
		if effect_index == 0:
			lines.append("%s %s" % [Localization.get_text("card.tooltip.effects", "Effects:"), highlighted_line])
		else:
			lines.append("- %s" % highlighted_line)


func _highlight_status_names(text: String, card_def: CardDef, rich: bool) -> String:
	if not rich:
		return text
	var highlighted_text: String = text
	for status_id in _get_applied_status_ids(card_def):
		var status_name: String = Localization.get_status_name(status_id)
		highlighted_text = highlighted_text.replace(status_name, "[color=%s]%s[/color]" % [TOOLTIP_STATUS_COLOR, status_name])
	return highlighted_text


func _append_status_detail_lines(lines: Array[String], card_def: CardDef, rich: bool = false) -> void:
	var status_ids: Array[String] = _get_applied_status_ids(card_def)
	if status_ids.is_empty():
		return
	lines.append("")
	lines.append(Localization.get_text("card.tooltip.status_details", "Status Details:"))
	for status_id in status_ids:
		var status_name: String = Localization.get_status_name(status_id)
		if rich:
			status_name = "[color=%s]%s[/color]" % [TOOLTIP_STATUS_COLOR, status_name]
		lines.append("%s: %s" % [status_name, _get_status_detail_text(status_id, card_def)])


func _get_applied_status_ids(card_def: CardDef) -> Array[String]:
	var status_ids: Array[String] = []
	for effect in card_def.effects:
		if effect.get("type", "") == "damage_conversion":
			if not status_ids.has("damage_conversion"): status_ids.append("damage_conversion")
			continue
		if String(effect.get("type", "")) != "apply_status":
			continue
		var status_id: String = String(effect.get("status", ""))
		if status_id != "" and not status_ids.has(status_id):
			status_ids.append(status_id)
	return status_ids


func _get_status_detail_text(status_id: String, card_def: CardDef = null) -> String:
	match status_id:
		"damage_conversion":
			return Localization.get_text("conversion.generic", "Prevents non-fatigue combat damage before shield, then converts a portion. Fractions accumulate. Reapplication does not extend the window; HP costs are not damage.")
		"regen":
			var power: int = 1
			if card_def != null:
				for effect: Dictionary in card_def.effects:
					if effect.get("type") == "apply_status" and effect.get("status") == "regen": power = int(effect.get("regen_power", 1))
			return StatusInfoFormatter.regen_detail(power)
		"bleed":
			var power: int = 1
			if card_def != null:
				for effect: Dictionary in card_def.effects:
					if effect.get("type", "") == "apply_status" and effect.get("status", "") == "bleed": power = int(effect.get("bleed_power", 1))
			return StatusInfoFormatter.bleed_detail(power)
		"weak":
			return Localization.get_textf("status.detail.weak", "Attack -{amount} while active.", {"amount": 2})
		"slow":
			return Localization.get_textf("status.detail.slow", "Cast time +{percent}% while active.", {"percent": 10})
		"vulnerable":
			return Localization.get_textf("status.detail.vulnerable", "Incoming damage +{amount} while active.", {"amount": 3})
		_:
			return Localization.get_text("status.detail.unknown", "Temporary status effect.")


func _append_grade_lines(lines: Array[String], card_id: String) -> void:
	var grade_lines: Array[String] = CardInfoFormatter.build_grade_lines(card_id)
	if grade_lines.is_empty():
		return
	lines.append(Localization.get_text("card.tooltip.grades", "Grades:"))
	for grade_line in grade_lines:
		lines.append("- %s" % grade_line)


func _get_rarity_border(rarity: String) -> Color:
	match rarity:
		"rare":
			return RARE_BORDER
		"epic":
			return EPIC_BORDER
		"legendary":
			return LEGENDARY_BORDER
		_:
			return COMMON_BORDER


func _get_active_border(owner_side: String) -> Color:
	if owner_side == FatigueRules.SIDE:
		return FatigueRules.BORDER_COLOR
	if owner_side == "enemy":
		return ACTIVE_ENEMY_BORDER
	return ACTIVE_PLAYER_BORDER


func _get_card_texture(card_id: String) -> Texture2D:
	return CardButton._load_card_texture(card_id)


static func _load_card_texture(card_id: String) -> Texture2D:
	if _texture_cache.has(card_id):
		return _texture_cache[card_id] as Texture2D

	var path: String = FatigueRules.ART_PATH if card_id == FatigueRules.CARD_ID else ART_PATH_TEMPLATE % card_id
	var texture: Texture2D = null
	if ResourceLoader.exists(path):
		var resource: Resource = load(path)
		texture = resource as Texture2D
	if texture == null:
		texture = _build_placeholder_texture(card_id)
	_texture_cache[card_id] = texture
	return texture


static func _build_placeholder_texture(card_id: String) -> Texture2D:
	var image: Image = Image.create(256, 256, false, Image.FORMAT_RGBA8)
	var hue: float = float(abs(card_id.hash()) % 1000) / 1000.0
	var base_color: Color = Color.from_hsv(hue, 0.58, 0.78, 1.0)
	var accent_color: Color = base_color.lightened(0.18)
	var panel_color: Color = base_color.darkened(0.22)
	var name_bar_color: Color = base_color.darkened(0.42)

	image.fill(base_color)
	image.fill_rect(Rect2i(18, 18, 220, 220), accent_color)
	image.fill_rect(Rect2i(36, 36, 184, 184), panel_color)
	image.fill_rect(Rect2i(0, 198, 256, 58), name_bar_color)

	for band_index in range(0, 256, 28):
		image.fill_rect(Rect2i(0, band_index, 256, 8), base_color.darkened(0.10))
	for stripe_index in range(0, 256, 32):
		image.fill_rect(Rect2i(stripe_index, 0, 10, 256), accent_color.darkened(0.08))

	return ImageTexture.create_from_image(image)
