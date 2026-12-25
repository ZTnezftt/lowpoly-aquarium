extends RefCounted
class_name UITheme

# Cohesive translucent-glass visual language for the entire aquarium studio.
# Generous spacing, soft radii, and zero raw default gray Godot widgets.

const BG_PANEL := Color(0.055, 0.095, 0.135, 0.84)
const BG_PANEL_SOLID := Color(0.065, 0.115, 0.160, 0.94)
const BG_CARD := Color(0.095, 0.165, 0.220, 0.86)
const BG_CARD_HOVER := Color(0.135, 0.225, 0.295, 0.92)
const BG_CARD_ACTIVE := Color(0.115, 0.285, 0.315, 0.95)
const BG_CTRL := Color(0.110, 0.190, 0.250, 0.88)
const BG_CTRL_HOVER := Color(0.160, 0.265, 0.340, 0.95)
const BG_CTRL_DISABLED := Color(0.080, 0.130, 0.175, 0.55)
const BG_INPUT := Color(0.075, 0.135, 0.185, 0.92)
const BG_DANGER := Color(0.320, 0.145, 0.185, 0.90)
const BG_DANGER_HOVER := Color(0.420, 0.195, 0.245, 0.96)

const BORDER_GLASS := Color(0.52, 0.84, 0.92, 0.20)
const BORDER_CARD := Color(0.52, 0.84, 0.92, 0.16)
const BORDER_ACTIVE := Color(0.44, 0.91, 0.81, 0.78)

const ACCENT := Color(0.42, 0.91, 0.81, 1.0)
const ACCENT_HOVER := Color(0.56, 0.95, 0.87, 1.0)
const ACCENT_INK := Color(0.04, 0.14, 0.17, 1.0)

const INK := Color(0.92, 0.97, 0.99, 1.0)
const INK_SOFT := Color(0.68, 0.83, 0.89, 1.0)
const INK_MUTED := Color(0.48, 0.64, 0.72, 1.0)
const INK_DANGER := Color(0.98, 0.80, 0.83, 1.0)

const PAD_PANEL := 18
const PAD_CARD := 14
const GAP_SECTION := 16
const GAP_ITEM := 10
const RADIUS_PANEL := 18
const RADIUS_CARD := 12
const RADIUS_PILL := 18


static func box(
	bg: Color,
	radius: int = RADIUS_CARD,
	pad_x: int = 14,
	pad_y: int = 8,
	border: Color = Color(0, 0, 0, 0),
	border_w: int = 0,
	shadow: int = 0
) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad_x
	s.content_margin_right = pad_x
	s.content_margin_top = pad_y
	s.content_margin_bottom = pad_y
	if border_w > 0 and border.a > 0.0:
		s.border_color = border
		s.set_border_width_all(border_w)
	if shadow > 0:
		s.shadow_color = Color(0.01, 0.03, 0.06, 0.36)
		s.shadow_size = shadow
		s.shadow_offset = Vector2(0, 4)
	return s


static func glass_panel(pad_x: int = PAD_PANEL, pad_y: int = 14, radius: int = RADIUS_PANEL) -> StyleBoxFlat:
	return box(BG_PANEL, radius, pad_x, pad_y, BORDER_GLASS, 1, 14)


static func build_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 14

	# PanelContainer
	t.set_stylebox("panel", "PanelContainer", glass_panel())

	# Button
	t.set_stylebox("normal", "Button", box(BG_CTRL, 10, 14, 8, BORDER_CARD, 1))
	t.set_stylebox("hover", "Button", box(BG_CTRL_HOVER, 10, 14, 8, BORDER_GLASS, 1))
	t.set_stylebox("pressed", "Button", box(ACCENT, 10, 14, 8))
	t.set_stylebox("hover_pressed", "Button", box(ACCENT_HOVER, 10, 14, 8))
	t.set_stylebox("disabled", "Button", box(BG_CTRL_DISABLED, 10, 14, 8))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", INK)
	t.set_color("font_hover_color", "Button", INK)
	t.set_color("font_pressed_color", "Button", ACCENT_INK)
	t.set_color("font_hover_pressed_color", "Button", ACCENT_INK)
	t.set_color("font_disabled_color", "Button", INK_MUTED)
	t.set_font_size("font_size", "Button", 14)

	# Label
	t.set_color("font_color", "Label", INK)
	t.set_font_size("font_size", "Label", 14)

	# LineEdit
	t.set_stylebox("normal", "LineEdit", box(BG_INPUT, RADIUS_PILL, 16, 8, BORDER_CARD, 1))
	t.set_stylebox("focus", "LineEdit", box(BG_INPUT, RADIUS_PILL, 16, 8, BORDER_ACTIVE, 1))
	t.set_color("font_color", "LineEdit", INK)
	t.set_color("font_placeholder_color", "LineEdit", INK_MUTED)
	t.set_color("caret_color", "LineEdit", ACCENT)

	# CheckBox / CheckButton
	for cls in ["CheckBox", "CheckButton"]:
		t.set_stylebox("normal", cls, StyleBoxEmpty.new())
		t.set_stylebox("hover", cls, StyleBoxEmpty.new())
		t.set_stylebox("pressed", cls, StyleBoxEmpty.new())
		t.set_stylebox("hover_pressed", cls, StyleBoxEmpty.new())
		t.set_stylebox("focus", cls, StyleBoxEmpty.new())
		t.set_color("font_color", cls, INK_SOFT)
		t.set_color("font_hover_color", cls, INK)
		t.set_color("font_pressed_color", cls, INK)
		t.set_color("font_hover_pressed_color", cls, INK)

	# HSlider
	t.set_stylebox("slider", "HSlider", box(Color(0.14, 0.24, 0.31, 0.9), 4, 0, 3))
	t.set_stylebox("grabber_area", "HSlider", box(ACCENT, 4, 0, 3))
	t.set_stylebox("grabber_area_highlight", "HSlider", box(ACCENT_HOVER, 4, 0, 3))

	# Slim scrollbars
	for sb_cls in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", sb_cls, box(Color(0.06, 0.11, 0.15, 0.35), 4, 2, 2))
		t.set_stylebox("grabber", sb_cls, box(Color(0.42, 0.72, 0.80, 0.38), 4, 2, 2))
		t.set_stylebox("grabber_highlight", sb_cls, box(Color(0.44, 0.91, 0.81, 0.65), 4, 2, 2))
		t.set_stylebox("grabber_pressed", sb_cls, box(ACCENT, 4, 2, 2))

	# Tooltip
	t.set_stylebox("panel", "TooltipPanel", box(BG_PANEL_SOLID, 10, 12, 8, BORDER_GLASS, 1, 8))
	t.set_color("font_color", "TooltipLabel", INK)
	t.set_font_size("font_size", "TooltipLabel", 13)

	return t


static func style_button(b: Button, kind: String = "default", radius: int = 12, pad_x: int = 16, pad_y: int = 9) -> Button:
	b.focus_mode = Control.FOCUS_NONE
	if kind == "primary":
		b.add_theme_stylebox_override("normal", box(ACCENT, radius, pad_x, pad_y))
		b.add_theme_stylebox_override("hover", box(ACCENT_HOVER, radius, pad_x, pad_y))
		b.add_theme_stylebox_override("pressed", box(ACCENT.darkened(0.08), radius, pad_x, pad_y))
		b.add_theme_stylebox_override("hover_pressed", box(ACCENT_HOVER, radius, pad_x, pad_y))
		b.add_theme_stylebox_override("disabled", box(BG_CTRL_DISABLED, radius, pad_x, pad_y))
		for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
			b.add_theme_color_override(c, ACCENT_INK)
		b.add_theme_color_override("font_disabled_color", INK_MUTED)
	elif kind == "pill":
		b.add_theme_stylebox_override("normal", box(BG_CTRL, RADIUS_PILL, pad_x, pad_y, BORDER_CARD, 1))
		b.add_theme_stylebox_override("hover", box(BG_CTRL_HOVER, RADIUS_PILL, pad_x, pad_y, BORDER_GLASS, 1))
		b.add_theme_stylebox_override("pressed", box(ACCENT, RADIUS_PILL, pad_x, pad_y))
		b.add_theme_stylebox_override("hover_pressed", box(ACCENT_HOVER, RADIUS_PILL, pad_x, pad_y))
		b.add_theme_stylebox_override("disabled", box(BG_CTRL_DISABLED, RADIUS_PILL, pad_x, pad_y))
		b.add_theme_color_override("font_color", INK)
		b.add_theme_color_override("font_hover_color", INK)
		b.add_theme_color_override("font_pressed_color", ACCENT_INK)
		b.add_theme_color_override("font_hover_pressed_color", ACCENT_INK)
		b.add_theme_color_override("font_disabled_color", INK_MUTED)
	elif kind == "chip":
		b.add_theme_stylebox_override("normal", box(Color(0.09, 0.16, 0.21, 0.72), RADIUS_PILL, 14, 7, BORDER_CARD, 1))
		b.add_theme_stylebox_override("hover", box(BG_CTRL_HOVER, RADIUS_PILL, 14, 7, BORDER_GLASS, 1))
		b.add_theme_stylebox_override("pressed", box(BG_CARD_ACTIVE, RADIUS_PILL, 14, 7, BORDER_ACTIVE, 1))
		b.add_theme_stylebox_override("hover_pressed", box(BG_CARD_ACTIVE.lightened(0.06), RADIUS_PILL, 14, 7, BORDER_ACTIVE, 1))
		b.add_theme_stylebox_override("disabled", box(BG_CTRL_DISABLED, RADIUS_PILL, 14, 7))
		b.add_theme_color_override("font_color", INK_SOFT)
		b.add_theme_color_override("font_hover_color", INK)
		b.add_theme_color_override("font_pressed_color", ACCENT)
		b.add_theme_color_override("font_hover_pressed_color", ACCENT)
	elif kind == "ghost":
		b.add_theme_stylebox_override("normal", box(Color(0, 0, 0, 0), radius, pad_x, pad_y))
		b.add_theme_stylebox_override("hover", box(Color(0.14, 0.23, 0.30, 0.65), radius, pad_x, pad_y))
		b.add_theme_stylebox_override("pressed", box(BG_CARD_ACTIVE, radius, pad_x, pad_y, BORDER_ACTIVE, 1))
		b.add_theme_stylebox_override("hover_pressed", box(BG_CARD_ACTIVE, radius, pad_x, pad_y, BORDER_ACTIVE, 1))
		b.add_theme_color_override("font_color", INK_SOFT)
		b.add_theme_color_override("font_hover_color", INK)
		b.add_theme_color_override("font_pressed_color", ACCENT)
		b.add_theme_color_override("font_hover_pressed_color", ACCENT)
	elif kind == "danger":
		b.add_theme_stylebox_override("normal", box(BG_DANGER, radius, pad_x, pad_y))
		b.add_theme_stylebox_override("hover", box(BG_DANGER_HOVER, radius, pad_x, pad_y))
		b.add_theme_stylebox_override("pressed", box(BG_DANGER_HOVER, radius, pad_x, pad_y))
		b.add_theme_stylebox_override("disabled", box(BG_CTRL_DISABLED, radius, pad_x, pad_y))
		for c in ["font_color", "font_hover_color", "font_pressed_color"]:
			b.add_theme_color_override(c, INK_DANGER)
		b.add_theme_color_override("font_disabled_color", INK_MUTED)
	else:
		b.add_theme_stylebox_override("normal", box(BG_CTRL, radius, pad_x, pad_y, BORDER_CARD, 1))
		b.add_theme_stylebox_override("hover", box(BG_CTRL_HOVER, radius, pad_x, pad_y, BORDER_GLASS, 1))
		b.add_theme_stylebox_override("pressed", box(ACCENT, radius, pad_x, pad_y))
		b.add_theme_stylebox_override("hover_pressed", box(ACCENT_HOVER, radius, pad_x, pad_y))
		b.add_theme_stylebox_override("disabled", box(BG_CTRL_DISABLED, radius, pad_x, pad_y))
		b.add_theme_color_override("font_color", INK)
		b.add_theme_color_override("font_hover_color", INK)
		b.add_theme_color_override("font_pressed_color", ACCENT_INK)
		b.add_theme_color_override("font_hover_pressed_color", ACCENT_INK)
		b.add_theme_color_override("font_disabled_color", INK_MUTED)
	return b


static func make_button(parent: Control, text: String, callback: Callable, kind: String = "default", font_size: int = 14) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", font_size)
	style_button(b, kind)
	if callback.is_valid():
		b.pressed.connect(callback)
	parent.add_child(b)
	return b


static func make_label(parent: Control, text: String, font_size: int = 14, color: Color = INK) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l


static func make_card(active: bool = false) -> StyleBoxFlat:
	if active:
		return box(BG_CARD_ACTIVE, RADIUS_CARD, PAD_CARD, 12, BORDER_ACTIVE, 1, 6)
	return box(BG_CARD, RADIUS_CARD, PAD_CARD, 12, BORDER_CARD, 1, 4)
