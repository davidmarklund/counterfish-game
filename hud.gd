extends CanvasLayer
## HUD i samma stil som 1.6: bärnstensgula siffror i nederkanten och ett
## grönt hårkors som vidgas med spridningen. F1 visar/döljer hjälprutan.

var cross_color := Color(0.2, 1.0, 0.2)   # väljs i profilen (cl_crosshair_color)
var player_name := "Spelare"


var player
var main
var _xh_dist := 4.0
var _xh_alpha := 255.0
var _xh_last_shots := 0
var _xh_acc := 0.0

# poängtavlan i startskärmens stil (samma färger som menu.gd)
const SB_BG := Color("#272727")
const SB_LIME := Color("#D2E36E")
const SB_TEXT := Color("#EFEEEA")
const SB_DIM := Color("#A7A7A4")
const SB_LINE := Color("#3C3C3A")
const SB_RED := Color("#FF6B5E")
var _f_reg: Font
var _f_bold: Font
var _f_spaced: Font
var _fish: PackedVector2Array
var force_scoreboard := false   # för skärmbilder
var _c: Control
var _font: Font


func setup(p, m) -> void:
	player = p
	main = m
	_font = ThemeDB.fallback_font
	_c = Control.new()
	_c.set_anchors_preset(Control.PRESET_FULL_RECT)
	_c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_c)
	_c.draw.connect(_draw_hud)


func _xh_base() -> float:
	# Grundavstånd per vapen (AK 4, Glock 8, kniv 7). I luften x2, annars i
	# fart (>= 140 u/s) x1,5.
	# Duckning påverkar inte hårkorset.
	var d: float = player.weapon.def().xhair[0]
	if not player.on_ground:
		d *= 2.0
	elif player.velocity.length() / 0.0254 >= 140.0:
		d *= 1.5
	return d


func _process(dt: float) -> void:
	# Originalet räknar per bildruta; här låses det till 100 steg/s så att
	# det beter sig som i 1.6 med fps_max 100.
	_xh_acc += dt
	while _xh_acc >= 0.01:
		_xh_acc -= 0.01
		var shots: int = player.weapon.shots_total
		if shots > _xh_last_shots:
			_xh_dist = minf(_xh_dist + player.weapon.def().xhair[1], 15.0)
			_xh_alpha = maxf(_xh_alpha - 40.0, 120.0)
			_xh_last_shots = shots
		else:
			_xh_dist -= _xh_dist * 0.013 + 0.1
			_xh_alpha = minf(_xh_alpha + 2.0, 255.0)
		_xh_dist = maxf(_xh_dist, _xh_base())
	_c.queue_redraw()



func _draw_hud() -> void:
	var vs := _c.size
	if vs.y < 10.0:          # utan fönster (självtestet) finns inget att rita
		return
	var s := vs.y / 900.0
	var w = player.weapon

	# Samma stil som startskärmen: mörka pills med tunn kant, lime ikoner
	# och vita siffror. Rött när hälsan eller magasinet börjar ta slut.
	if _f_reg == null:
		_sb_fonts()
	var ph := 60.0 * s                       # pillens höjd
	# med pekskärm ligger pillerna uppe, så att nederkanten är fri för tummarna (touch.gd)
	var top: bool = main.touch_active()
	var py := 26.0 * s if top else vs.y - 26.0 * s - ph
	var num := 30.0 * s
	var ny := py + ph * 0.5 + num * 0.36     # baslinje för siffrorna

	# --- hälsa ---
	var low_hp: bool = player.health <= 25
	var hp_col := SB_RED if low_hp else SB_LIME
	var hr := Rect2(26.0 * s, py, 150.0 * s, ph)
	_sb_box(hr, Color(SB_BG, 0.82), Color(SB_RED, 0.8) if low_hp else SB_LINE, ph * 0.5, maxi(1, int(1.5 * s)))
	var cc := Vector2(hr.position.x + 34.0 * s, hr.get_center().y)
	var arm := 9.0 * s
	var thick := 6.0 * s
	_sb_box(Rect2(cc.x - thick * 0.5, cc.y - arm, thick, arm * 2.0), hp_col, hp_col, thick * 0.5, 0)
	_sb_box(Rect2(cc.x - arm, cc.y - thick * 0.5, arm * 2.0, thick), hp_col, hp_col, thick * 0.5, 0)
	_sb_text(_f_bold, str(player.health), Vector2(hr.position.x + 58.0 * s, ny), num, SB_RED if low_hp else SB_TEXT)

	# --- skyddsväst (ingen ännu, så den är nedtonad) ---
	var ar := Rect2(hr.end.x + 12.0 * s, py, 130.0 * s, ph)
	_sb_box(ar, Color(SB_BG, 0.82), SB_LINE, ph * 0.5, maxi(1, int(1.5 * s)))
	var sc := Vector2(ar.position.x + 34.0 * s, ar.get_center().y)
	var shield := PackedVector2Array([
		sc + Vector2(-9, -10) * s, sc + Vector2(9, -10) * s, sc + Vector2(9, 1) * s,
		sc + Vector2(0, 11) * s, sc + Vector2(-9, 1) * s, sc + Vector2(-9, -10) * s])
	_c.draw_polyline(shield, SB_DIM, maxf(1.5, 2.0 * s), true)
	_sb_text(_f_bold, "0", Vector2(ar.position.x + 58.0 * s, ny), num, SB_DIM)

	var mid := vs * 0.5
	_weapon_slots(vs, s, py + ph + 8.0 + maxf(11.0 * s, 9.0) if top else py - 14.0 * s)
	if not w.is_gun():
		_knife_pill(vs, s, py, ph)
	else:
		# --- ammunition: magasin stort, reserv mindre ---
		var low_ammo: bool = w.clip <= 5
		var reserve_txt := "/ %d" % w.reserve
		var rs := 18.0 * s
		var clip_w := _f_bold.get_string_size(str(w.clip), HORIZONTAL_ALIGNMENT_LEFT, -1, int(num)).x
		var res_w := _f_bold.get_string_size(reserve_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, int(rs)).x
		var aw := maxf(170.0 * s, 64.0 * s + clip_w + 10.0 * s + res_w + 26.0 * s)
		var amr := Rect2(vs.x - 26.0 * s - aw, py, aw, ph)
		_sb_box(amr, Color(SB_BG, 0.82), Color(SB_RED, 0.8) if low_ammo else SB_LINE, ph * 0.5, maxi(1, int(1.5 * s)))
		# patron
		var bc := Vector2(amr.position.x + 32.0 * s, amr.get_center().y)
		var bcol := SB_RED if low_ammo else SB_LIME
		_sb_box(Rect2(bc.x - 4.0 * s, bc.y - 4.0 * s, 8.0 * s, 15.0 * s), bcol, bcol, 1.5 * s, 0)
		_c.draw_colored_polygon(PackedVector2Array([
			bc + Vector2(-4, -5) * s, bc + Vector2(4, -5) * s, bc + Vector2(0, -13) * s]), bcol)
		var tx := amr.position.x + 56.0 * s
		_sb_text(_f_bold, str(w.clip), Vector2(tx, ny), num, SB_RED if low_ammo else SB_TEXT)
		_sb_text(_f_bold, reserve_txt, Vector2(tx + clip_w + 10.0 * s, ny), rs, SB_DIM)
		# omladdning: en tunn lime linje längs pillens underkant
		if w.reload_left > 0.0:
			var k: float = 1.0 - w.reload_left / w.reload_time()
			var inset := ph * 0.5
			var lw := (amr.size.x - inset * 2.0) * k
			_sb_box(Rect2(amr.position.x + inset, amr.end.y - 7.0 * s, lw, 3.0 * s), SB_LIME, SB_LIME, 1.5 * s, 0)

	# --- hårkors: samma logik som CHudAmmo::DrawCrosshair, värden per vapen ---
	var xs := vs.x / (640.0 if vs.x < 800.0 else (800.0 if vs.x < 1024.0 else 1024.0))
	var gap := _xh_dist * xs
	var ln := ((_xh_dist - _xh_base()) * 0.5 + 5.0) * xs
	var th: float = maxf(1.0, floorf(xs))
	var xc := Color(cross_color, 0.9 * _xh_alpha / 255.0)
	_c.draw_rect(Rect2(mid.x - gap - ln, mid.y - th * 0.5, ln, th), xc)
	_c.draw_rect(Rect2(mid.x + gap, mid.y - th * 0.5, ln, th), xc)
	_c.draw_rect(Rect2(mid.x - th * 0.5, mid.y - gap - ln, th, ln), xc)
	_c.draw_rect(Rect2(mid.x - th * 0.5, mid.y + gap, th, ln), xc)

	# --- fps och grafiknivå (F3), diskret uppe till höger ---
	var fps := "%d FPS  ·  %s" % [Engine.get_frames_per_second(), main.quality_name().to_upper()]
	if top:      # under paus- och poängknapparna i mitten (touch.gd)
		_sb_text(_f_spaced, fps, Vector2(mid.x, 82.0), 9.0, Color(SB_DIM, 0.8), 1)
	else:
		_sb_text(_f_spaced, fps, Vector2(vs.x - 26.0 * s, 34.0 * s), 11.0 * s, Color(SB_DIM, 0.8), 2)


	if force_scoreboard or (player.input_enabled and Input.is_physical_key_pressed(KEY_TAB)) \
			or (top and main.touch.scores):
		_scoreboard(vs, s)


func _knife_pill(vs: Vector2, s: float, py: float, ph: float) -> void:
	# kniven har ingen ammunition: bara namnet i samma pill
	var r := Rect2(vs.x - 26.0 * s - 150.0 * s, py, 150.0 * s, ph)
	_sb_box(r, Color(SB_BG, 0.82), SB_LINE, ph * 0.5, maxi(1, int(1.5 * s)))
	_sb_text(_f_spaced, "KNIV", Vector2(r.get_center().x, r.get_center().y + 6.0 * s), 15.0 * s, SB_TEXT, 1)


func _weapon_slots(vs: Vector2, s: float, y: float) -> void:
	# 1 AK-47/M4A1 · 2 GLOCK/USP · 3 KNIV ovanför ammunitionen (under den med pekskärm), med
	# baslinjen y; det som är framme är lime
	var w = player.weapon
	var x := vs.x - 26.0 * s - 12.0 * s
	var fs := maxf(11.0 * s, 9.0)        # läsbar även på en liten mobil
	for n: int in [3, 2, 1]:
		var k: int = w.kind_in_slot(n)
		var label := "%d  %s" % [n, String(w.DEFS[k].name).to_upper()]
		var col := SB_LIME if w.slot == k else (Color(SB_DIM, 0.9) if w.owned[k] else Color(SB_DIM, 0.3))
		_sb_text(_f_spaced, label, Vector2(x, y), fs, col, 2)
		x -= _f_spaced.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(1, int(fs))).x + 22.0 * s


func _sb_fonts() -> void:
	# samma typsnitt som startskärmen (menu.gd)
	var names := PackedStringArray(["Segoe UI", "Roboto", "Helvetica Neue", "Arial", "sans-serif"])
	_f_reg = SystemFont.new()
	_f_reg.font_names = names
	var bold := SystemFont.new()
	bold.font_names = names
	bold.font_weight = 700
	_f_bold = bold
	var spaced := FontVariation.new()
	spaced.base_font = bold
	spaced.spacing_glyph = 2
	_f_spaced = spaced
	_fish = preload("res://menu.gd").FishLogo.new(SB_LIME).pts


func _sb_box(r: Rect2, fill: Color, border: Color, radius: float, width := 1) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = border
	sb.set_border_width_all(width)
	sb.set_corner_radius_all(int(radius))
	sb.anti_aliasing = true
	_c.draw_style_box(sb, r)


func _sb_text(font: Font, text: String, pos: Vector2, size: float, col: Color, align := 0) -> void:
	# align: 0 vänster, 1 mitten, 2 höger
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(1, int(size))).x
	var x := pos.x - (w * 0.5 if align == 1 else (w if align == 2 else 0.0))
	_c.draw_string(font, Vector2(x, pos.y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(1, int(size)), col)


func _scoreboard(vs: Vector2, s: float) -> void:
	# Poängtavlan (håll Tab) i startskärmens stil: mörk panel, lime och
	# versaler med luft och pill-formade rader. Uppställd som i 1.6 med lag
	# och kolumner. Online: alla spelare på servern, K = frags, D = dödsfall.
	# Utan server (självtestet): bara vi, K = nedskjutna tavlor.
	if _f_reg == null:
		_sb_fonts()
	var teams := {1: [], 2: []}           # lag -> [[namn, K, D, vi själva]]
	var net = main.net
	if net.online():
		var me: int = net.my_id()
		for id in net.roster:
			var p: Dictionary = net.roster[id]
			teams[p.team].append([p.name, p.k, p.d, id == me])
		for t in teams:
			teams[t].sort_custom(func(a: Array, b: Array) -> bool: return a[1] > b[1] or (a[1] == b[1] and a[2] < b[2]))
	else:
		var T = preload("res://target.gd")
		teams[1].append([player_name, T.kills, player.deaths, true])

	var row_h := 44.0 * s
	var row_gap := 8.0 * s
	var pad := 32.0 * s
	var bw := 640.0 * s
	# samma steg som raderna nedan: rubrik, rader, luft mellan lagen
	var bh := pad + 14.0 * s - 36.0 * s + pad * 0.6
	for t in [1, 2]:
		bh += 14.0 * s + maxi(teams[t].size(), 1) * (row_h + row_gap) + 36.0 * s
	var o := Vector2((vs.x - bw) * 0.5, (vs.y - bh) * 0.45)
	_sb_box(Rect2(o, Vector2(bw, bh)), Color(SB_BG, 0.96), SB_LINE, 22.0 * s)

	var c_score := o.x + bw - pad - 150.0 * s
	var c_deaths := o.x + bw - pad - 50.0 * s
	var lab := 12.0 * s
	var big := 17.0 * s
	var y := o.y + pad + 14.0 * s
	for t in [1, 2]:
		var mine := false
		for r: Array in teams[t]:
			mine = mine or r[3]
		_sb_text(_f_spaced, "TERRORISTER" if t == 1 else "ANTITERRORISTER", Vector2(o.x + pad, y), lab, SB_LIME if mine else SB_DIM)
		_sb_text(_f_spaced, "K", Vector2(c_score, y), lab, SB_DIM, 1)
		_sb_text(_f_spaced, "D", Vector2(c_deaths, y), lab, SB_DIM, 1)
		y += 14.0 * s
		if teams[t].is_empty():
			var row := Rect2(o.x + pad - 8.0 * s, y, bw - pad * 2.0 + 16.0 * s, row_h)
			_sb_box(row, Color(0, 0, 0, 0), SB_LINE, 22.0 * s, maxi(1, int(2.0 * s)))
			_sb_text(_f_reg, "Inga spelare än", Vector2(o.x + pad + 12.0 * s, y + 29.0 * s), 15.0 * s, SB_DIM)
			y += row_h + row_gap
		for r: Array in teams[t]:
			var row := Rect2(o.x + pad - 8.0 * s, y, bw - pad * 2.0 + 16.0 * s, row_h)
			_sb_box(row, Color(0, 0, 0, 0), SB_LIME if r[3] else SB_LINE, 22.0 * s, maxi(1, int(2.0 * s)))
			var ty := y + 29.0 * s
			_sb_text(_f_bold, str(r[0]), Vector2(o.x + pad + 12.0 * s, ty), big, SB_TEXT)
			_sb_text(_f_bold, str(r[1]), Vector2(c_score, ty), big, SB_TEXT, 1)
			_sb_text(_f_bold, str(r[2]), Vector2(c_deaths, ty), big, SB_TEXT, 1)
			y += row_h + row_gap
		y += 36.0 * s
