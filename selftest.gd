extends Node
## Utvecklarverktyg: kör spelet med en bot och skriver ut mätvärden.
## Start: godot --headless --path . -- --selftest

const U := 0.0254
var main
var shot_only := false
var p
var fails := 0


func _ready() -> void:
	p = main.player
	p.bot = true
	_run.call_deferred()


func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _place(pos: Vector3, yaw: float) -> void:
	p.cmd_forward = 0.0
	p.cmd_side = 0.0
	p.cmd_jump = false
	p.cmd_duck = false
	p.cmd_fire = false
	await _ticks(3)
	p.global_position = pos
	p.reset_state()
	p.yaw = yaw
	p.pitch = 0.0
	await _ticks(30)


func _check(name: String, value: float, lo: float, hi: float) -> void:
	var ok := value >= lo and value <= hi
	if not ok:
		fails += 1
	print("%s %-38s %8.3f   (väntat %s–%s)" % ["OK  " if ok else "FEL ", name, value, str(lo), str(hi)])


func _jump_once() -> void:
	p.cmd_jump = true
	await _ticks(1)
	p.cmd_jump = false


## Uppdateringarnas signatur (update.gd): en rätt signatur går igenom, allt
## som ändras efteråt stoppas, och zipen måste ligga bredvid version.json.
func _update_tests() -> void:
	var upd := preload("res://update.gd")
	var key := Crypto.new().generate_rsa(2048)
	var pub := key.save_to_string(true)
	var data := {"version": "9.9.9", "url": "https://x.r2.dev/counterfish.zip", "size": 1234,
		"sha256": "ab".repeat(32), "notes": "Nytt."}
	data["sig"] = Marshalls.raw_to_base64(Crypto.new().sign(HashingContext.HASH_SHA256,
		upd.signed_message(data).sha256_buffer(), key))
	_check("uppdatering: rätt signatur (1=ja)", 1.0 if upd.verify(data, pub) else 0.0, 1.0, 1.0)
	_check("uppdatering: annan nyckel stoppas (0=ja)", 1.0 if upd.verify(data) else 0.0, 0.0, 0.0)
	var stopped := 0
	for change in [["version", "9.9.10"], ["url", "https://x.r2.dev/annan.zip"], ["size", 1235],
			["sha256", "cd".repeat(32)], ["notes", "Ladda ner härifrån i stället."], ["sig", "AAAA"]]:
		var d: Dictionary = data.duplicate()
		d[change[0]] = change[1]
		if not upd.verify(d, pub):
			stopped += 1
	_check("uppdatering: ändrat fält stoppas (av 6)", stopped, 6.0, 6.0)
	var bare: Dictionary = data.duplicate()
	bare.erase("sig")
	_check("uppdatering: utan signatur stoppas (0=ja)", 1.0 if upd.verify(bare, pub) else 0.0, 0.0, 0.0)
	var builtin := CryptoKey.new()
	_check("uppdatering: inbyggd nyckel läses (1=ja)",
		1.0 if builtin.load_from_string(upd.UPDATE_PUBLIC_KEY, true) == OK else 0.0, 1.0, 1.0)
	var v := "https://pub-x.r2.dev/version.json"
	_check("uppdatering: zip bredvid version.json (1=ja)",
		1.0 if upd.url_allowed("https://pub-x.r2.dev/counterfish.zip", v) else 0.0, 1.0, 1.0)
	var refused := 0
	for u in ["http://pub-x.r2.dev/counterfish.zip", "https://pub-x.r2.dev.evil.com/counterfish.zip",
			"https://evil.com/counterfish.zip", "https://pub-x.r2.dev/"]:
		if not upd.url_allowed(u, v):
			refused += 1
	_check("uppdatering: andra adresser stoppas (av 4)", refused, 4.0, 4.0)


func _run() -> void:
	if shot_only:
		await _shots()
		get_tree().quit()
		return
	await _ticks(20)

	# 1. toppfart, stopp
	await _place(Vector3(-11, 0.02, 8), -90.0)
	p.cmd_forward = 1.0
	await _ticks(200)
	_check("toppfart (u/s)", p.speed_units(), 220.0, 222.0)
	p.cmd_forward = 0.0
	var n := 0
	while p.speed_units() > 0.5 and n < 300:
		await _ticks(1)
		n += 1
	_check("stopptid (ms)", n * 10.0, 200.0, 600.0)

	# 2. hopphöjd
	await _place(Vector3(-11, 0.02, 8), -90.0)
	await _jump_once()
	var top := 0.0
	for i in 120:
		await _ticks(1)
		top = max(top, p.global_position.y)
	_check("hopphöjd (u)", top / U, 44.0, 46.0)

	# 3. trappa
	await _place(Vector3(10.5, 0.02, 1.0), 0.0)
	p.cmd_forward = 1.0
	await _ticks(130)
	_check("trappa: höjd efter 1,3 s (m)", p.global_position.y, 2.65, 2.75)
	_check("trappa: fart på toppen (u/s)", p.speed_units(), 150.0, 222.0)

	# 4. ramp
	await _place(Vector3(-2, 0.02, -8), -90.0)
	p.cmd_forward = 1.0
	await _ticks(90)
	_check("ramp: fart i backen (u/s)", p.speed_units(), 190.0, 222.0)
	await _ticks(110)
	_check("ramp: höjd uppe (m)", p.global_position.y, 2.65, 2.75)

	# 5. air-strafe ska ge fart
	p.jump_fatigue_enabled = false
	p.bhop_cap_enabled = false
	await _place(Vector3(-11, 0.02, 4.5), -90.0)
	p.cmd_forward = 1.0
	await _ticks(150)
	var before: float = p.speed_units()
	await _jump_once()
	p.cmd_forward = 0.0
	p.cmd_side = 1.0
	var air := 0
	while not p.on_ground or air < 3:
		p.yaw -= 0.45
		await _ticks(1)
		air += 1
		if air > 200:
			break
	_check("air-strafe: fartvinst (u/s)", p.speed_units() - before, 15.0, 120.0)
	_check("lufttid (ms)", air * 10.0, 600.0, 720.0)
	p.jump_fatigue_enabled = true
	p.bhop_cap_enabled = true

	# 6. ducktunnel
	await _place(Vector3(-6, 0.02, -3.2), 0.0)
	p.cmd_forward = 1.0
	await _ticks(150)
	_check("tunnel stående: stoppad vid z", p.global_position.z, -4.5, -4.2)
	p.cmd_duck = true
	await _ticks(450)
	_check("tunnel duckad: kom igenom till z", p.global_position.z, -9.0, -7.6)
	_check("duckfart (u/s) [vid vägg = 0]", p.speed_units(), 0.0, 75.0)
	p.cmd_duck = false
	p.cmd_forward = 0.0
	await _ticks(10)
	_check("reser sig efter tunneln (1=ja)", 0.0 if p.ducked else 1.0, 1.0, 1.0)

	# 7. lådor
	for spec in [[-4.5, 32.0, false, true], [-2.6, 44.0, false, true], [-0.6, 56.0, false, false], [-0.6, 56.0, true, true], [1.6, 64.0, true, false]]:
		var x: float = spec[0]
		var units: float = spec[1]
		await _place(Vector3(x, 0.02, 1.2), 0.0)
		p.cmd_forward = 1.0
		while p.global_position.z > -0.25:
			await _ticks(1)
		await _jump_once()
		if spec[2]:
			p.cmd_duck = true
		await _ticks(40)
		p.cmd_duck = false
		await _ticks(60)
		p.cmd_forward = 0.0
		await _ticks(40)
		var on_top: bool = abs(p.global_position.y - units * U) < 0.03
		var label := "låda %du %s: uppe (1=ja)" % [int(units), "duck-jump" if spec[2] else "hopp"]
		var want := 1.0 if spec[3] else 0.0
		_check(label, 1.0 if on_top else 0.0, want, want)

	# 7b. högsta punkt i ett duck-jump mot en vägg (ska vara 63 u)
	await _place(Vector3(-11.3, 0.02, -2), 90.0)
	p.cmd_forward = 1.0
	await _ticks(60)
	await _jump_once()
	p.cmd_duck = true
	var top2 := 0.0
	for i in 60:
		await _ticks(1)
		top2 = max(top2, p.global_position.y)
	p.cmd_duck = false
	p.cmd_forward = 0.0
	_check("duck-jump: fothöjd (u)", top2 / U, 62.5, 63.5)

	# 8. skott
	# den patrullerande tavlan kan stå i skottlinjen: flytta undan den
	var pt = main.targets[1]
	var saved_patrol: Vector3 = pt.patrol
	pt.patrol = Vector3.ZERO
	pt.position = Vector3(3.5, 0, 1.0)
	await _place(Vector3(0, 0.02, 6.5), -90.0)
	var t = main.targets[0]
	# ögat sitter på 53 u (CS), så sikta upp mot huvudet (1,62 m)
	p.pitch = rad_to_deg(atan2(1.62 - p.eye_position().y, 8.0 - 0.1))
	p.cmd_fire = true
	await _ticks(1)
	p.cmd_fire = false
	await _ticks(5)
	_check("huvudskott 8 m: skada", t.total_damage, 135.0, 144.0)
	pt.patrol = saved_patrol
	_check("rekyl efter 1 skott (grader)", p.punch.length(), 0.5, 1.2)
	await _place(Vector3(0, 0.02, 8), 180.0)
	p.cmd_fire = true
	await _ticks(100)
	_check("salva 1 s: skott kvar i magasinet", p.weapon.clip, 19.0, 19.0)
	_check("rekyl upp under salva (grader)", p.punch.x, 4.5, 5.75)
	_check("spridning stående, full salva", p.weapon.current_spread(), 0.034, 0.035)
	await _ticks(250)
	_check("magasin tomt -> omladdning pågår", p.weapon.reload_left, 0.01, 2.5)
	p.cmd_fire = false
	await _ticks(300)
	_check("efter omladdning: magasin", p.weapon.clip, 30.0, 30.0)
	_check("efter omladdning: reserv", p.weapon.reserve, 60.0, 60.0)

	await _movement_tests()
	_update_tests()
	print("KLART, fel: %d" % fails)
	get_tree().quit(1 if fails > 0 else 0)


func _movement_tests() -> void:
	# 9. duckning tar 0,4 s på marken
	await _place(Vector3(-20, 0.02, -2), 0.0)
	p.cmd_duck = true
	var n := 0
	while not p.ducked and n < 100:
		await _ticks(1)
		n += 1
	_check("duck: tid till helt duckad (ms)", n * 10.0, 390.0, 410.0)
	p.cmd_duck = false
	await _ticks(20)

	# 10. ducktap: släpp duck innan den är klar -> lyfts 18 u
	await _place(Vector3(-20, 0.02, -2), 0.0)
	p.cmd_duck = true
	await _ticks(2)
	p.cmd_duck = false
	var top := 0.0
	for i in 40:
		await _ticks(1)
		top = max(top, p.global_position.y)
	_check("ducktap: höjd (u)", top / U, 17.0, 19.0)

	# 11. kantfriktion: dubbel friktion när framkanten är över ett stup
	await _place(Vector3(8.0, 2.72, -6.0), 0.0)
	p.velocity = Vector3(0, 0, 100.0 * U)
	await _ticks(1)
	_check("friktion mitt på plattformen (u/s)", p.speed_units(), 95.5, 96.5)
	await _place(Vector3(8.0, 2.72, -3.98), 0.0)
	p.velocity = Vector3(0, 0, 100.0 * U)
	await _ticks(1)
	_check("friktion vid kanten (u/s)", p.speed_units(), 91.5, 92.5)

	# 12. surf: 55 grader är för brant att stå på; farten längs rampen behålls
	await _place(Vector3(-34.3, 3.3, -7.0), 180.0)
	p.velocity = Vector3(0, 0, 300.0 * U)
	var grounded := 0
	for i in 30:
		await _ticks(1)
		if p.on_ground:
			grounded += 1
	_check("surf: ticks på marken", grounded, 0.0, 0.0)
	_check("surf: fart längs rampen (u/s)", p.velocity.z / U, 295.0, 301.0)
	_check("surf: glider nedför (m)", p.global_position.x + 34.3, 0.05, 1.5)

	# 13. stege
	await _place(Vector3(-26.5, 0.02, -5.5), 0.0)
	p.cmd_forward = 1.0
	await _ticks(50)
	_check("stege: klätterfart (u/s)", p.velocity.y / U, 195.0, 205.0)
	await _ticks(250)
	p.cmd_forward = 0.0
	await _ticks(30)
	_check("stege: uppe på tornet (m)", p.global_position.y, 3.95, 4.05)

	# 14. fallskada
	for spec in [[3.0, 0.0, 0.5], [8.0, 38.0, 49.0], [15.0, 90.0, 105.0]]:
		await _place(Vector3(-30, spec[0], 5), 0.0)
		p.last_damage = 0.0
		await _ticks(250)
		_check("fall %d m: skada" % int(spec[0]), p.last_damage, spec[1], spec[2])
	var deaths: int = p.deaths
	await _place(Vector3(-30, 22.0, 5), 0.0)
	await _ticks(300)
	_check("fall 22 m: dödlig (1=ja)", 1.0 if p.deaths > deaths else 0.0, 1.0, 1.0)

	# 15. spetsigt hörn: man ska stå still, inte skaka eller gå igenom
	# Skrovet (32 u) kilas fast där väggarna är 32 u isär: mitten vid z 5,50.
	await _place(Vector3(-22, 0.02, 3.0), 180.0)
	p.cmd_forward = 1.0
	await _ticks(150)
	var pos0: Vector3 = p.global_position
	await _ticks(20)
	_check("hörn: rörelse sista 0,2 s (mm)", p.global_position.distance_to(pos0) * 1000.0, 0.0, 2.0)
	_check("hörn: kilad i spetsen, inte igenom (z)", p.global_position.z, 5.4, 5.55)
	p.cmd_forward = 0.0

	# 16. genomslag: tunn träskiva släpper igenom, tjock betong gör det inte
	for spec in [[0.0, main.wood_target, 15.0, 22.0, "trä 10 cm"], [4.0, main.wall_target, 0.0, 0.0, "betong 50 cm"]]:
		await _place(Vector3(-15, 0.02, spec[0]), 90.0)
		var t = spec[1]
		t.total_damage = 0.0
		p.pitch = rad_to_deg(atan2(1.3 - p.eye_position().y, 6.0 - 0.135))
		p.cmd_fire = true
		await _ticks(1)
		p.cmd_fire = false
		await _ticks(5)
		_check("genomslag %s: skada" % spec[4], t.total_damage, spec[2], spec[3])

	# aim-banan: trappan upp på hörnavsatsen (32 u), att man inte kommer
	# vidare upp därifrån, trappan i andra hörnet upp på bakre avsatsen
	# (main.AIM_LEDGE_H), och att den inte går att hoppa upp på från golvet
	await _place(main.AIM + Vector3(10.2, 0.02, 3.0), 180.0)
	p.cmd_forward = 1.0
	await _ticks(120)
	p.cmd_forward = 0.0
	await _ticks(20)
	_check("aim: uppe på hörnavsatsen via trappan (u)", p.global_position.y / U, 31.5, 32.5)
	await _place(main.AIM + Vector3(9.0, 32.0 * U + 0.02, 7.0), 180.0)
	p.cmd_forward = 1.0
	p.cmd_jump = true
	await _ticks(90)
	p.cmd_forward = 0.0
	p.cmd_jump = false
	await _ticks(40)
	_check("aim: hörnavsatsen leder inte upp (u)", p.global_position.y / U, 31.5, 32.5)
	await _place(main.AIM + Vector3(-11.0, 0.02, 5.0), 180.0)
	p.cmd_forward = 1.0
	await _ticks(120)
	p.cmd_forward = 0.0
	await _ticks(20)
	_check("aim: uppe på bakre avsatsen (u)", p.global_position.y / U, main.AIM_LEDGE_H - 0.5, main.AIM_LEDGE_H + 0.5)
	_check("aim: bakre avsatsen, z", p.global_position.z - main.AIM.z, 9.3, 12.1)
	await _place(main.AIM + Vector3(-3.0, 0.02, 8.6), 180.0)
	p.cmd_forward = 1.0
	p.cmd_jump = true
	await _ticks(60)
	p.cmd_forward = 0.0
	p.cmd_jump = false
	await _ticks(40)
	_check("aim: kommer inte upp på avsatsen med hopp (u)", p.global_position.y / U, -0.5, 0.5)
	# startplatserna: fem per lag bakom de låga lådorna, fria att stå på
	for team in [1, 2]:
		var spots: Array = main.aim_spawns(team)
		_check("aim: startplatser för lag %d (st)" % team, spots.size(), 5.0, 5.0)
		var worst_y: float = main.AIM_LEDGE_H
		var worst_slide := 0.0
		for s: Array in spots:
			await _place(s[0], s[1])
			worst_slide = maxf(worst_slide, Vector2(p.global_position.x - s[0].x, p.global_position.z - s[0].z).length())
			if absf(p.global_position.y / U - main.AIM_LEDGE_H) > absf(worst_y - main.AIM_LEDGE_H):
				worst_y = p.global_position.y / U
		_check("aim: lag %d spawnar uppe på avsatsen (u)" % team, worst_y, main.AIM_LEDGE_H - 0.5, main.AIM_LEDGE_H + 0.5)
		_check("aim: lag %d står kvar på startplatsen (m)" % team, worst_slide, 0.0, 0.01)
		_check("aim: lag %d på rätt sida (z)" % team, (p.global_position.z - main.AIM.z) * (1.0 if team == 1 else -1.0), 10.8, 11.7)
	# varje omstart slumpar en ny plats: efter 60 har alla fem använts
	var seen := {}
	for i in 60:
		p._respawn()
		seen[p.global_position] = true
	_check("aim: olika startplatser på 60 omstarter (st)", seen.size(), 5.0, 5.0)

	# fotsteg: springer man hörs det, smyger (Shift) eller duckar man är det tyst
	for spec in [["springer", false, false, 4, 8], ["smyger", true, false, 0, 0], ["duckar", false, true, 0, 0]]:
		await _place(main.AIM + Vector3(-10.0, 0.02, 0.0), -90.0)
		p.cmd_walk = spec[1]
		p.cmd_duck = spec[2]
		var s0: int = p.steps_played
		p.cmd_forward = 1.0
		await _ticks(200)
		p.cmd_forward = 0.0
		p.cmd_walk = false
		_check("fotsteg på 2 s, %s (st)" % spec[0], p.steps_played - s0, spec[3], spec[4])
	var fs = preload("res://footsteps.gd")
	var space: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	_check("fotsteg: golvet är betong (1=ja)", float(fs.surface_at(space, main.AIM + Vector3(0, 0, 0)) == "concrete"), 1.0, 1.0)
	_check("fotsteg: avsatsen är trä (1=ja)", float(fs.surface_at(space, main.AIM + Vector3(-3.0, main.AIM_LEDGE_H * U, 11.25)) == "wood"), 1.0, 1.0)
	_check("fotsteg: containern är plåt (1=ja)", float(fs.surface_at(space, main.AIM + Vector3(-8.54, 128.0 * U, 5.71)) == "metal"), 1.0, 1.0)
	var w0 = p.weapon
	var n0: int = main.ground_guns.size()
	await _place(main.AIM + Vector3(-3.0, main.AIM_LEDGE_H * U + 0.03, 11.25), 0.0)
	p.cmd_drop = true
	await _ticks(2)
	p.cmd_drop = false
	await _ticks(30)
	await _ticks(120)
	_check("släng (G): inget vapen kvar (0=nej)", 1.0 if w0.has_gun else 0.0, 0.0, 0.0)
	_check("släng (G): vapnet ligger på marken (st)", main.ground_guns.size() - n0, 1.0, 1.0)
	await _place(main.AIM + Vector3(-3.5, 0.02, 8.75), 0.0)
	_check("plocka upp: vapen i handen (1=ja)", 1.0 if w0.has_gun else 0.0, 1.0, 1.0)
	_check("plocka upp: fullt magasin (skott)", w0.clip, 30.0, 30.0)

	# 16b. Glock (2) och kniv (3)
	_reset_weapon(w0)
	p.cmd_slot = 2
	await _ticks(2)
	p.cmd_slot = 0
	_check("byt till Glock (2): magasin", w0.clip, 20.0, 20.0)
	await _ticks(80)            # dragningen
	await _place(Vector3(0, 0.02, 8), 180.0)
	p.cmd_fire = true
	await _ticks(100)           # håller in avtryckaren i 1 s
	p.cmd_fire = false
	_check("Glock: ett skott per tryck", 20 - w0.clip, 1.0, 1.0)
	await _ticks(5)
	for i in 3:
		p.cmd_fire = true
		await _ticks(2)
		p.cmd_fire = false
		await _ticks(25)
	_check("Glock: tre tryck till = tre skott", 20 - w0.clip, 4.0, 4.0)
	_check("Glock: träffsäkerhet inom 0,6–0,9", w0.accuracy, 0.6, 0.9)
	p.cmd_slot = 3
	await _ticks(2)
	p.cmd_slot = 0
	await _place(Vector3(-11, 0.02, 8), -90.0)
	p.cmd_forward = 1.0
	await _ticks(200)
	p.cmd_forward = 0.0
	_check("kniv: toppfart (u/s)", p.speed_units(), 249.0, 251.0)
	p.cmd_slot = 1
	await _ticks(2)
	p.cmd_slot = 0
	_check("tillbaka till AK (1): magasin", w0.clip, 30.0, 30.0)
	_reset_weapon(w0)

	# 17. träffsäkerheten går i steg (heltalsdivision): skott 2–6 har 0,35
	var w = p.weapon
	await _place(Vector3(0, 0.02, 8), 180.0)
	_reset_weapon(w)
	p.cmd_fire = true
	await _ticks(25)             # 3 skott
	p.cmd_fire = false
	_check("spridning efter 3 skott (0,0275*0,35)", w.current_spread(), 0.0096, 0.0097)

	# 18. sittande salva ger mindre rekyl än stående (samma antal skott)
	var kicks: Array[float] = []
	for duck: bool in [false, true]:
		await _place(Vector3(0, 0.02, 8), 180.0)
		_reset_weapon(w)
		p.cmd_duck = duck
		await _ticks(50)
		p.cmd_fire = true
		await _ticks(55)         # 6 skott
		kicks.append(p.punch.x)
		p.cmd_fire = false
		p.cmd_duck = false
		await _ticks(60)
	_check("rekyl upp, stående 6 skott (grader)", kicks[0], 3.5, 5.75)
	_check("rekyl upp, duckad 6 skott (grader)", kicks[1], 2.5, 5.5)
	_check("duckad minus stående (grader)", kicks[1] - kicks[0], -3.0, -0.4)

	# 19. CT:s vapen: M4A1 och USP, ljuddämparen och skadan mot 1.6
	w.reset_loadout(2, true)
	await _ticks(80)             # vapnet tas fram (0,75 s)
	_check("CT: M4A1 i handen (4)", w.slot, 4.0, 4.0)
	_check("CT: USP på plats 2 (5)", w.kind_in_slot(2), 5.0, 5.0)
	_check("CT: ingen AK (0=nej)", 1.0 if w.owned[1] else 0.0, 0.0, 0.0)
	var pt2 = main.targets[1]
	var saved2: Vector3 = pt2.patrol
	pt2.patrol = Vector3.ZERO
	pt2.position = Vector3(3.5, 0, 1.0)
	var tg = main.targets[0]
	# huvudskott 8 m: 32 * 0,97^(315/500) = 31,4 och med dämpare
	# 33 * 0,95^(315/500) = 31,9; båda avrundas nedåt till 31 -> 124
	for sil: bool in [false, true]:
		await _place(Vector3(0, 0.02, 6.5), -90.0)
		p.pitch = rad_to_deg(atan2(1.62 - p.eye_position().y, 8.0 - 0.1))
		if sil:
			p.cmd_fire2 = true
			await _ticks(2)
			p.cmd_fire2 = false
			_check("M4A1: ljuddämpare på (1=ja)", 1.0 if w.silenced[4] else 0.0, 1.0, 1.0)
			_check("M4A1: skruvas i 2 s", w._sil_left, 1.9, 2.0)
			await _ticks(210)
		w.shots_fired = 0
		w.accuracy = 0.2
		p.punch = Vector2.ZERO
		tg.total_damage = 0
		p.cmd_fire = true
		await _ticks(1)
		p.cmd_fire = false
		await _ticks(5)
		_check("M4A1%s: huvudskott 8 m" % (" dämpad" if sil else ""), tg.total_damage, 123.0, 125.0)
	p.cmd_slot = 2
	await _ticks(2)
	p.cmd_slot = 0
	await _ticks(80)
	_check("USP: magasin", w.clip, 12.0, 12.0)
	await _place(Vector3(0, 0.02, 6.5), -90.0)
	await _ticks(250)            # tavlan föll av M4-skottet och reser sig efter 2,3 s
	p.punch = Vector2.ZERO
	tg.total_damage = 0
	p.pitch = rad_to_deg(atan2(1.62 - p.eye_position().y, 8.0 - 0.1))
	p.cmd_fire = true
	await _ticks(30)
	p.cmd_fire = false
	await _ticks(5)
	_check("USP: ett skott per tryck", 12 - w.clip, 1.0, 1.0)
	# 34 * 0,79^(315/500) = 29 -> 116
	_check("USP: huvudskott 8 m", tg.total_damage, 115.0, 117.0)
	pt2.patrol = saved2
	w.reset_loadout(1, true)
	await _ticks(80)


func _reset_weapon(w) -> void:
	w.equip(30, 90, false)
	w.clip = 30
	w.reserve = 90
	w.reload_left = 0.0
	w.shots_fired = 0
	w.accuracy = 0.2
	p.punch = Vector2.ZERO


func _shots() -> void:
	var out := OS.get_user_data_dir()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	var views := [
		[Vector3(-9, 0.02, 6), -60.0, -2.0],
		[Vector3(2, 0.02, 0.5), -135.0, 6.0],
		[Vector3(11, 2.72, -5), 55.0, -18.0],
		[Vector3(5, 0.02, 6.6), -90.0, 0.0],
		[main.aim_spawns(1)[2][0], 0.0, -3.0],
		[main.AIM + Vector3(0, 16.0, 17.0), 0.0, -48.0],
	]
	var i := 0
	for v in views:
		p.global_position = v[0]
		p.velocity = Vector3.ZERO
		p.yaw = v[1]
		p.pitch = v[2]
		for k in 12:
			await get_tree().process_frame
		if i == 3:
			p.cmd_fire = true
			await _ticks(4)
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/shot%d.png" % [out, i])
		p.cmd_fire = false
		i += 1
	# Esc-menyn
	main._open_pause()
	for k in 6:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/pause.png" % out)
	main.pause.hide()
