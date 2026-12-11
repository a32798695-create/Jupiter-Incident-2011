extends SceneTree
## ============================================================================
##  Builds the UI fonts (FontVariation .tres) and res://ui/theme/main_theme.tres.
##  Reproducible: edit the values here, then run
##      godot --headless --path . --script res://tools/ui/build_theme.gd
##  Palette & sizes are mirrored in res://scripts/ui/ui_palette.gd.
## ============================================================================

const CYAN := Color("#39d7ff")
const ORANGE := Color("#ffad33")
const RED := Color("#ff3b3b")
const GREEN := Color("#53f2a0")
const TEXT := Color("#e8f4ff")
const TEXT_DIM := Color("#8fa8c0")
const TEXT_DISABLED := Color("#4f6274")
const INK := Color("#04121c")
const PANEL_BG := Color(0.016, 0.047, 0.086, 0.86)
const PANEL_BG_LIGHT := Color(0.035, 0.09, 0.15, 0.9)
const BTN_BG := Color(0.027, 0.078, 0.13, 0.8)

const CHAMFER := 14
const FONT_DIR := "res://ui/fonts/"
const ICON_DIR := "res://ui/icons/"
const THEME_PATH := "res://ui/theme/main_theme.tres"

var _fonts: Dictionary = {}


func _initialize() -> void:
	_build_fonts()
	var theme := _build_theme()
	var err := ResourceSaver.save(theme, THEME_PATH)
	print("theme saved: ", THEME_PATH, " err=", err)
	quit(0 if err == OK else 1)


# --------------------------------------------------------------------------- fonts
func _build_fonts() -> void:
	var specs := {
		"exo2_regular": ["Exo2-Regular.ttf", 0, []],
		"exo2_medium": ["Exo2-Medium.ttf", 0, []],
		"exo2_semibold": ["Exo2-SemiBold.ttf", 0, []],
		"exo2_bold": ["Exo2-Bold.ttf", 0, []],
		"russo_one": ["RussoOne-Regular.ttf", 1, ["Exo2-Bold.ttf"]],
		"russo_one_wide": ["RussoOne-Regular.ttf", 4, ["Exo2-Bold.ttf"]],
	}
	for key: String in specs:
		var spec: Array = specs[key]
		var fv := FontVariation.new()
		fv.base_font = load(FONT_DIR + String(spec[0])) as FontFile
		fv.spacing_glyph = int(spec[1])
		var fallbacks: Array[Font] = []
		for fb: String in spec[2]:
			fallbacks.append(load(FONT_DIR + fb) as Font)
		fv.fallbacks = fallbacks
		var path := FONT_DIR + key + ".tres"
		ResourceSaver.save(fv, path)
		_fonts[key] = load(path)
		print("font saved: ", path)


func _font(key: String) -> Font:
	return _fonts[key] as Font


func _icon(icon_name: String) -> Texture2D:
	return load(ICON_DIR + icon_name + ".svg") as Texture2D


# --------------------------------------------------------------------------- style helpers
## Chamfered StyleBoxFlat (corner_detail = 1 gives 45 degree cuts).
func _box(bg: Color, border: Color = Color.TRANSPARENT, border_w: int = 0, chamfer: int = CHAMFER,
		margins: Vector4 = Vector4(18, 10, 18, 10)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.corner_detail = 1
	sb.corner_radius_top_left = chamfer
	sb.corner_radius_bottom_right = chamfer
	sb.corner_radius_top_right = 0
	sb.corner_radius_bottom_left = 0
	sb.anti_aliasing = true
	sb.anti_aliasing_size = 0.8
	sb.content_margin_left = margins.x
	sb.content_margin_top = margins.y
	sb.content_margin_right = margins.z
	sb.content_margin_bottom = margins.w
	return sb


func _glow(sb: StyleBoxFlat, color: Color, size: int) -> StyleBoxFlat:
	sb.shadow_color = color
	sb.shadow_size = size
	return sb


func _empty(margins: Vector4 = Vector4.ZERO) -> StyleBoxEmpty:
	var sb := StyleBoxEmpty.new()
	sb.content_margin_left = margins.x
	sb.content_margin_top = margins.y
	sb.content_margin_right = margins.z
	sb.content_margin_bottom = margins.w
	return sb


func _with_alpha(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, a)


# --------------------------------------------------------------------------- theme
func _build_theme() -> Theme:
	var t := Theme.new()
	t.default_font = _font("exo2_medium")
	t.default_font_size = 22

	_button_styles(t, "Button", CYAN)
	_button_styles(t, "PrimaryButton", ORANGE)
	_button_styles(t, "DangerButton", RED)
	t.set_type_variation("PrimaryButton", "Button")
	t.set_type_variation("DangerButton", "Button")
	for v in ["PrimaryButton", "DangerButton"]:
		t.set_font("font", v, _font("russo_one"))
		t.set_font_size("font_size", v, 24)

	t.set_font("font", "Button", _font("russo_one"))
	t.set_font_size("font_size", "Button", 22)
	t.set_constant("h_separation", "Button", 14)
	t.set_constant("icon_max_width", "Button", 30)
	t.set_constant("outline_size", "Button", 0)

	# Big main-menu buttons (left aligned, icon, ~76 px tall).
	t.set_type_variation("BigMenuButton", "Button")
	_button_styles(t, "BigMenuButton", CYAN, Vector4(30, 16, 30, 16))
	t.set_font("font", "BigMenuButton", _font("russo_one_wide"))
	t.set_font_size("font_size", "BigMenuButton", 28)
	t.set_constant("icon_max_width", "BigMenuButton", 34)
	t.set_constant("h_separation", "BigMenuButton", 20)
	t.set_type_variation("BigMenuButtonPrimary", "Button")
	_button_styles(t, "BigMenuButtonPrimary", ORANGE, Vector4(30, 16, 30, 16))
	t.set_font("font", "BigMenuButtonPrimary", _font("russo_one_wide"))
	t.set_font_size("font_size", "BigMenuButtonPrimary", 28)
	t.set_constant("icon_max_width", "BigMenuButtonPrimary", 34)
	t.set_constant("h_separation", "BigMenuButtonPrimary", 20)

	# Flat / ghost button (headers, close buttons).
	t.set_type_variation("FlatButton", "Button")
	var flat_n := _box(Color(0, 0, 0, 0), Color.TRANSPARENT, 0, 8, Vector4(10, 6, 10, 6))
	var flat_h := _box(_with_alpha(CYAN, 0.12), _with_alpha(CYAN, 0.5), 1, 8, Vector4(10, 6, 10, 6))
	var flat_p := _box(_with_alpha(CYAN, 0.3), CYAN, 1, 8, Vector4(10, 6, 10, 6))
	t.set_stylebox("normal", "FlatButton", flat_n)
	t.set_stylebox("hover", "FlatButton", flat_h)
	t.set_stylebox("pressed", "FlatButton", flat_p)
	t.set_stylebox("hover_pressed", "FlatButton", flat_p)
	t.set_stylebox("disabled", "FlatButton", flat_n)
	t.set_stylebox("focus", "FlatButton", _focus_box(8))
	t.set_color("font_color", "FlatButton", TEXT_DIM)
	t.set_color("font_hover_color", "FlatButton", TEXT)
	t.set_color("font_pressed_color", "FlatButton", Color.WHITE)
	t.set_color("icon_normal_color", "FlatButton", TEXT_DIM)
	t.set_color("icon_hover_color", "FlatButton", CYAN)
	t.set_color("icon_pressed_color", "FlatButton", Color.WHITE)
	t.set_font("font", "FlatButton", _font("exo2_semibold"))
	t.set_font_size("font_size", "FlatButton", 18)

	# Segmented toggle buttons (quality / FPS selectors).
	t.set_type_variation("SegmentButton", "Button")
	var seg_m := Vector4(14, 8, 14, 8)
	t.set_stylebox("normal", "SegmentButton", _box(BTN_BG, _with_alpha(CYAN, 0.28), 1, 8, seg_m))
	t.set_stylebox("hover", "SegmentButton", _box(Color(0.05, 0.16, 0.24, 0.9), _with_alpha(CYAN, 0.7), 1, 8, seg_m))
	t.set_stylebox("pressed", "SegmentButton", _glow(_box(_with_alpha(CYAN, 0.86), CYAN, 1, 8, seg_m), _with_alpha(CYAN, 0.3), 6))
	t.set_stylebox("hover_pressed", "SegmentButton", _glow(_box(CYAN.lightened(0.1), Color.WHITE, 1, 8, seg_m), _with_alpha(CYAN, 0.4), 8))
	t.set_stylebox("disabled", "SegmentButton", _box(Color(0.02, 0.05, 0.08, 0.5), _with_alpha(TEXT_DISABLED, 0.4), 1, 8, seg_m))
	t.set_stylebox("focus", "SegmentButton", _focus_box(8))
	t.set_font("font", "SegmentButton", _font("exo2_semibold"))
	t.set_font_size("font_size", "SegmentButton", 19)
	t.set_color("font_color", "SegmentButton", TEXT_DIM)
	t.set_color("font_hover_color", "SegmentButton", TEXT)
	t.set_color("font_pressed_color", "SegmentButton", INK)
	t.set_color("font_hover_pressed_color", "SegmentButton", INK)
	t.set_color("font_focus_color", "SegmentButton", TEXT)

	_labels(t)
	_panels(t)
	_check_buttons(t)
	_slider(t)
	_option_button(t)
	_tabs(t)
	_scroll(t)
	_progress(t)
	_misc(t)
	return t


func _focus_box(chamfer: int = CHAMFER) -> StyleBoxFlat:
	var f := _box(Color(0, 0, 0, 0), _with_alpha(ORANGE, 0.95), 2, chamfer, Vector4.ZERO)
	f.draw_center = false
	f.expand_margin_left = 3
	f.expand_margin_right = 3
	f.expand_margin_top = 3
	f.expand_margin_bottom = 3
	return f


func _button_styles(t: Theme, type: String, accent: Color, m: Vector4 = Vector4(24, 10, 24, 10)) -> void:
	var normal := _box(BTN_BG, _with_alpha(accent, 0.5), 2, CHAMFER, m)
	var hover := _glow(_box(Color(accent.r * 0.18, accent.g * 0.18 + 0.03, accent.b * 0.18 + 0.05, 0.92), accent, 2, CHAMFER, m), _with_alpha(accent, 0.35), 10)
	var pressed := _glow(_box(_with_alpha(accent, 0.9), Color.WHITE, 2, CHAMFER, m), _with_alpha(accent, 0.55), 14)
	var disabled := _box(Color(0.02, 0.05, 0.08, 0.55), _with_alpha(TEXT_DISABLED, 0.35), 2, CHAMFER, m)
	t.set_stylebox("normal", type, normal)
	t.set_stylebox("hover", type, hover)
	t.set_stylebox("pressed", type, pressed)
	t.set_stylebox("hover_pressed", type, pressed)
	t.set_stylebox("disabled", type, disabled)
	t.set_stylebox("focus", type, _focus_box())
	t.set_color("font_color", type, TEXT)
	t.set_color("font_hover_color", type, Color.WHITE)
	t.set_color("font_pressed_color", type, INK)
	t.set_color("font_hover_pressed_color", type, INK)
	t.set_color("font_focus_color", type, Color.WHITE)
	t.set_color("font_disabled_color", type, TEXT_DISABLED)
	t.set_color("icon_normal_color", type, accent)
	t.set_color("icon_hover_color", type, Color.WHITE)
	t.set_color("icon_pressed_color", type, INK)
	t.set_color("icon_hover_pressed_color", type, INK)
	t.set_color("icon_focus_color", type, Color.WHITE)
	t.set_color("icon_disabled_color", type, TEXT_DISABLED)


func _labels(t: Theme) -> void:
	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0))
	t.set_color("font_outline_color", "Label", Color(0, 0, 0, 0.7))
	t.set_font("font", "Label", _font("exo2_medium"))
	t.set_font_size("font_size", "Label", 22)
	t.set_constant("line_spacing", "Label", 2)

	_label_var(t, "TitleLabel", "russo_one_wide", 64, TEXT)
	t.set_color("font_shadow_color", "TitleLabel", _with_alpha(CYAN, 0.55))
	t.set_constant("shadow_outline_size", "TitleLabel", 14)
	t.set_constant("shadow_offset_x", "TitleLabel", 0)
	t.set_constant("shadow_offset_y", "TitleLabel", 0)

	_label_var(t, "HeaderLabel", "russo_one_wide", 30, CYAN)
	t.set_color("font_shadow_color", "HeaderLabel", _with_alpha(CYAN, 0.3))
	t.set_constant("shadow_outline_size", "HeaderLabel", 8)
	t.set_constant("shadow_offset_x", "HeaderLabel", 0)
	t.set_constant("shadow_offset_y", "HeaderLabel", 0)

	_label_var(t, "SubHeaderLabel", "russo_one", 22, TEXT)
	_label_var(t, "BodyLabel", "exo2_regular", 21, TEXT)
	t.set_constant("line_spacing", "BodyLabel", 4)
	_label_var(t, "SmallLabel", "exo2_medium", 16, TEXT_DIM)
	_label_var(t, "AccentLabel", "exo2_semibold", 20, ORANGE)
	_label_var(t, "DangerLabel", "exo2_semibold", 20, RED)
	_label_var(t, "SuccessLabel", "exo2_semibold", 20, GREEN)

	# HUD text: readable over any 3D background (thin dark outline).
	_label_var(t, "HudLabel", "exo2_semibold", 18, TEXT)
	t.set_constant("outline_size", "HudLabel", 5)
	t.set_color("font_outline_color", "HudLabel", Color(0, 0.02, 0.05, 0.75))
	_label_var(t, "HudValue", "russo_one", 18, TEXT)
	t.set_constant("outline_size", "HudValue", 5)
	t.set_color("font_outline_color", "HudValue", Color(0, 0.02, 0.05, 0.75))
	_label_var(t, "HudTitle", "russo_one_wide", 34, TEXT)
	t.set_constant("outline_size", "HudTitle", 6)
	t.set_color("font_outline_color", "HudTitle", Color(0, 0.02, 0.05, 0.6))
	t.set_color("font_shadow_color", "HudTitle", _with_alpha(CYAN, 0.45))
	t.set_constant("shadow_outline_size", "HudTitle", 12)
	t.set_constant("shadow_offset_x", "HudTitle", 0)
	t.set_constant("shadow_offset_y", "HudTitle", 0)


func _label_var(t: Theme, type: String, font_key: String, size: int, color: Color) -> void:
	t.set_type_variation(type, "Label")
	t.set_font("font", type, _font(font_key))
	t.set_font_size("font_size", type, size)
	t.set_color("font_color", type, color)


func _panels(t: Theme) -> void:
	var panel := _box(PANEL_BG, _with_alpha(CYAN, 0.42), 2, 18, Vector4(24, 20, 24, 20))
	t.set_stylebox("panel", "Panel", panel)
	t.set_stylebox("panel", "PanelContainer", panel)

	t.set_type_variation("DialogPanel", "PanelContainer")
	var dialog := _glow(_box(Color(0.012, 0.035, 0.065, 0.94), _with_alpha(CYAN, 0.65), 2, 22, Vector4(34, 28, 34, 28)), Color(0, 0, 0, 0.55), 24)
	t.set_stylebox("panel", "DialogPanel", dialog)

	t.set_type_variation("HudPanel", "PanelContainer")
	var hud := _box(Color(0.01, 0.035, 0.065, 0.55), _with_alpha(CYAN, 0.22), 1, 12, Vector4(14, 10, 14, 10))
	t.set_stylebox("panel", "HudPanel", hud)

	t.set_type_variation("CardPanel", "PanelContainer")
	t.set_stylebox("panel", "CardPanel", _box(Color(0.03, 0.08, 0.13, 0.7), _with_alpha(CYAN, 0.18), 1, 10, Vector4(18, 14, 18, 14)))

	t.set_type_variation("DangerPanel", "PanelContainer")
	t.set_stylebox("panel", "DangerPanel", _glow(_box(Color(0.09, 0.01, 0.02, 0.9), _with_alpha(RED, 0.7), 2, 22, Vector4(34, 28, 34, 28)), _with_alpha(RED, 0.25), 20))


func _check_buttons(t: Theme) -> void:
	for type in ["CheckButton", "CheckBox"]:
		var n := _box(Color(0, 0, 0, 0), Color.TRANSPARENT, 0, 8, Vector4(8, 6, 8, 6))
		var h := _box(_with_alpha(CYAN, 0.08), _with_alpha(CYAN, 0.25), 1, 8, Vector4(8, 6, 8, 6))
		t.set_stylebox("normal", type, n)
		t.set_stylebox("pressed", type, n)
		t.set_stylebox("hover", type, h)
		t.set_stylebox("hover_pressed", type, h)
		t.set_stylebox("disabled", type, n)
		t.set_stylebox("focus", type, _focus_box(8))
		t.set_color("font_color", type, TEXT)
		t.set_color("font_hover_color", type, Color.WHITE)
		t.set_color("font_pressed_color", type, TEXT)
		t.set_color("font_hover_pressed_color", type, Color.WHITE)
		t.set_color("font_focus_color", type, Color.WHITE)
		t.set_color("font_disabled_color", type, TEXT_DISABLED)
		t.set_font("font", type, _font("exo2_medium"))
		t.set_font_size("font_size", type, 21)
		t.set_constant("h_separation", type, 14)
	t.set_icon("checked", "CheckButton", _icon("toggle_on"))
	t.set_icon("unchecked", "CheckButton", _icon("toggle_off"))
	t.set_icon("checked_disabled", "CheckButton", _icon("toggle_on_disabled"))
	t.set_icon("unchecked_disabled", "CheckButton", _icon("toggle_off_disabled"))
	t.set_icon("checked_mirrored", "CheckButton", _icon("toggle_on"))
	t.set_icon("unchecked_mirrored", "CheckButton", _icon("toggle_off"))
	t.set_icon("checked", "CheckBox", _icon("check_on"))
	t.set_icon("unchecked", "CheckBox", _icon("check_off"))
	t.set_icon("radio_checked", "CheckBox", _icon("radio_on"))
	t.set_icon("radio_unchecked", "CheckBox", _icon("radio_off"))


func _slider(t: Theme) -> void:
	var track := _box(Color(0.02, 0.06, 0.1, 0.95), _with_alpha(CYAN, 0.3), 1, 4, Vector4(0, 5, 0, 5))
	var fill := _box(_with_alpha(CYAN, 0.75), Color.TRANSPARENT, 0, 4, Vector4(0, 5, 0, 5))
	var fill_h := _glow(_box(CYAN, Color.TRANSPARENT, 0, 4, Vector4(0, 5, 0, 5)), _with_alpha(CYAN, 0.35), 6)
	for type in ["HSlider", "VSlider"]:
		t.set_stylebox("slider", type, track)
		t.set_stylebox("grabber_area", type, fill)
		t.set_stylebox("grabber_area_highlight", type, fill_h)
		t.set_icon("grabber", type, _icon("slider_grabber"))
		t.set_icon("grabber_highlight", type, _icon("slider_grabber_highlight"))
		t.set_icon("grabber_disabled", type, _icon("slider_grabber_disabled"))
		t.set_constant("center_grabber", type, 0)
		t.set_constant("grabber_offset", type, 0)


func _option_button(t: Theme) -> void:
	_button_styles(t, "OptionButton", CYAN, Vector4(18, 8, 44, 8))
	t.set_font("font", "OptionButton", _font("exo2_semibold"))
	t.set_font_size("font_size", "OptionButton", 20)
	t.set_icon("arrow", "OptionButton", _icon("option_arrow"))
	t.set_constant("arrow_margin", "OptionButton", 14)
	t.set_constant("modulate_arrow", "OptionButton", 0)

	var popup := _glow(_box(Color(0.012, 0.035, 0.065, 0.97), _with_alpha(CYAN, 0.6), 2, 10, Vector4(8, 8, 8, 8)), Color(0, 0, 0, 0.5), 12)
	t.set_stylebox("panel", "PopupMenu", popup)
	t.set_stylebox("hover", "PopupMenu", _box(_with_alpha(CYAN, 0.25), _with_alpha(CYAN, 0.6), 1, 6, Vector4(8, 4, 8, 4)))
	var sep := StyleBoxLine.new()
	sep.color = _with_alpha(CYAN, 0.25)
	sep.thickness = 1
	t.set_stylebox("separator", "PopupMenu", sep)
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	t.set_color("font_disabled_color", "PopupMenu", TEXT_DISABLED)
	t.set_font("font", "PopupMenu", _font("exo2_medium"))
	t.set_font_size("font_size", "PopupMenu", 20)
	t.set_constant("v_separation", "PopupMenu", 14)
	t.set_constant("h_separation", "PopupMenu", 12)
	t.set_icon("radio_checked", "PopupMenu", _icon("radio_on"))
	t.set_icon("radio_unchecked", "PopupMenu", _icon("radio_off"))
	t.set_icon("checked", "PopupMenu", _icon("check_on"))
	t.set_icon("unchecked", "PopupMenu", _icon("check_off"))


func _tabs(t: Theme) -> void:
	var m := Vector4(22, 10, 22, 10)
	var unsel := _box(Color(0.02, 0.05, 0.09, 0.6), _with_alpha(CYAN, 0.18), 0, 10, m)
	unsel.border_width_bottom = 2
	var hov := _box(_with_alpha(CYAN, 0.1), _with_alpha(CYAN, 0.5), 0, 10, m)
	hov.border_width_bottom = 2
	var sel := _glow(_box(_with_alpha(CYAN, 0.2), CYAN, 0, 10, m), _with_alpha(CYAN, 0.18), 6)
	sel.border_width_bottom = 3
	var dis := _box(Color(0.02, 0.04, 0.06, 0.4), _with_alpha(TEXT_DISABLED, 0.3), 0, 10, m)
	dis.border_width_bottom = 2
	for type in ["TabContainer", "TabBar"]:
		t.set_stylebox("tab_unselected", type, unsel)
		t.set_stylebox("tab_hovered", type, hov)
		t.set_stylebox("tab_selected", type, sel)
		t.set_stylebox("tab_disabled", type, dis)
		t.set_stylebox("tab_focus", type, _focus_box(10))
		t.set_color("font_unselected_color", type, TEXT_DIM)
		t.set_color("font_hovered_color", type, TEXT)
		t.set_color("font_selected_color", type, Color.WHITE)
		t.set_color("font_disabled_color", type, TEXT_DISABLED)
		t.set_font("font", type, _font("russo_one"))
		t.set_font_size("font_size", type, 20)
		t.set_constant("h_separation", type, 10)
		t.set_constant("icon_max_width", type, 26)
	t.set_constant("side_margin", "TabContainer", 0)
	var tc_panel := _box(Color(0.01, 0.03, 0.055, 0.55), _with_alpha(CYAN, 0.2), 1, 0, Vector4(20, 16, 20, 16))
	tc_panel.corner_radius_bottom_right = 16
	t.set_stylebox("panel", "TabContainer", tc_panel)
	t.set_stylebox("tabbar_background", "TabContainer", _empty())


func _scroll(t: Theme) -> void:
	t.set_stylebox("panel", "ScrollContainer", _empty())
	var track := _box(Color(0.02, 0.06, 0.1, 0.6), Color.TRANSPARENT, 0, 3, Vector4(5, 5, 5, 5))
	var grab := _box(_with_alpha(CYAN, 0.45), Color.TRANSPARENT, 0, 3, Vector4(5, 5, 5, 5))
	var grab_h := _box(_with_alpha(CYAN, 0.75), Color.TRANSPARENT, 0, 3, Vector4(5, 5, 5, 5))
	var grab_p := _box(CYAN, Color.TRANSPARENT, 0, 3, Vector4(5, 5, 5, 5))
	for type in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", type, track)
		t.set_stylebox("scroll_focus", type, track)
		t.set_stylebox("grabber", type, grab)
		t.set_stylebox("grabber_highlight", type, grab_h)
		t.set_stylebox("grabber_pressed", type, grab_p)


func _progress(t: Theme) -> void:
	var bg := _box(Color(0.02, 0.05, 0.09, 0.85), _with_alpha(CYAN, 0.35), 1, 6, Vector4(2, 2, 2, 2))
	var fill := _glow(_box(CYAN, Color.TRANSPARENT, 0, 6, Vector4.ZERO), _with_alpha(CYAN, 0.35), 6)
	t.set_stylebox("background", "ProgressBar", bg)
	t.set_stylebox("fill", "ProgressBar", fill)
	t.set_color("font_color", "ProgressBar", TEXT)
	t.set_color("font_outline_color", "ProgressBar", Color(0, 0, 0, 0.8))
	t.set_constant("outline_size", "ProgressBar", 4)
	t.set_font("font", "ProgressBar", _font("exo2_bold"))
	t.set_font_size("font_size", "ProgressBar", 16)


func _misc(t: Theme) -> void:
	var sep := StyleBoxLine.new()
	sep.color = _with_alpha(CYAN, 0.3)
	sep.thickness = 2
	t.set_stylebox("separator", "HSeparator", sep)
	t.set_constant("separation", "HSeparator", 12)
	var vsep := StyleBoxLine.new()
	vsep.color = _with_alpha(CYAN, 0.3)
	vsep.thickness = 2
	vsep.vertical = true
	t.set_stylebox("separator", "VSeparator", vsep)

	t.set_stylebox("panel", "TooltipPanel", _box(Color(0.01, 0.03, 0.06, 0.95), _with_alpha(CYAN, 0.6), 1, 6, Vector4(10, 6, 10, 6)))
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_font("font", "TooltipLabel", _font("exo2_medium"))
	t.set_font_size("font_size", "TooltipLabel", 16)

	var le := _box(Color(0.02, 0.05, 0.09, 0.9), _with_alpha(CYAN, 0.4), 1, 8, Vector4(12, 8, 12, 8))
	t.set_stylebox("normal", "LineEdit", le)
	t.set_stylebox("focus", "LineEdit", _focus_box(8))
	t.set_stylebox("read_only", "LineEdit", le)
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("caret_color", "LineEdit", CYAN)
	t.set_color("selection_color", "LineEdit", _with_alpha(CYAN, 0.35))

	t.set_color("default_color", "RichTextLabel", TEXT)
	t.set_font("normal_font", "RichTextLabel", _font("exo2_regular"))
	t.set_font("bold_font", "RichTextLabel", _font("exo2_bold"))
	t.set_font("italics_font", "RichTextLabel", _font("exo2_regular"))
	t.set_font_size("normal_font_size", "RichTextLabel", 20)
	t.set_font_size("bold_font_size", "RichTextLabel", 20)
	t.set_constant("line_separation", "RichTextLabel", 4)
	t.set_stylebox("normal", "RichTextLabel", _empty())
	t.set_stylebox("focus", "RichTextLabel", _empty())

	t.set_constant("separation", "BoxContainer", 10)
	t.set_constant("separation", "VBoxContainer", 10)
	t.set_constant("separation", "HBoxContainer", 10)
