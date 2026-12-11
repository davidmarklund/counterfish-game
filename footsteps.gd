extends RefCounted
## Fotsteg som i CS 1.6 (PM_UpdateStepSound / PM_PlayStepSound):
##
## - Under 150 u/s hörs inga steg. Den som smyger (Shift, ca 115 u/s) eller
##   duckar (ca 74 u/s) är alltså tyst. Står man på en stege hörs det ändå.
## - 150-210 u/s: ett steg var 400:e ms, svagt (0,2).
## - Över 210 u/s (springer): ett steg var 300:e ms (0,5).
## - Stege: var 350:e ms (0,35).
## - Ett hopp och en hård landning ger ett steg på full volym.
##
## Ljudet beror på vad man står på: blockets meta "material" (samma som för
## genomslag), annars betong. Ljuden räknas fram här, fyra varianter per
## underlag, som i spelet.

const U := 0.0254
const SILENT_SPEED := 150.0          # u/s, långsammare än så är tyst
const RUN_SPEED := 210.0
const BASE_DB := -9.0                 # volym 1,0 (hopp) i dB

static var _streams := {}


## Underlaget under en punkt: "concrete", "wood", "metal" ...
static func surface_at(space: PhysicsDirectSpaceState3D, feet: Vector3, exclude: Array = []) -> String:
	var q := PhysicsRayQueryParameters3D.create(feet + Vector3(0, 0.05, 0), feet + Vector3(0, -0.35, 0))
	q.collision_mask = 1
	var ex := exclude.duplicate()
	for k in 4:
		q.exclude = ex
		var hit := space.intersect_ray(q)
		if hit.is_empty() or hit["collider"] == null:
			return "concrete"
		var col: Object = hit["collider"]
		if col.has_meta("hitgroup"):      # någons träffzon (benen): titta förbi den
			ex.append(hit["rid"])
			continue
		return col.get_meta("material", "concrete")
	return "concrete"


## [ms till nästa steg, volym] för en fart i u/s, eller volym 0 om det är tyst.
static func step_rule(speed: float, ladder: bool) -> Array:
	if ladder:
		return [350.0, 0.35]
	if speed <= SILENT_SPEED:
		return [0.0, 0.0]
	if speed < RUN_SPEED:
		return [400.0, 0.2]
	return [300.0, 0.5]


## Räkna fram alla ljud direkt vid start, så att första steget på ett nytt
## underlag inte hackar (på webben tar det en stund).
static func prepare() -> void:
	for s in ["concrete", "wood", "metal", "ladder"]:
		stream(s)


## Ett slumpat steg för underlaget. Finns sounds/step_<underlag>_1..5 (.ogg
## eller .wav) används de, annars ljuden som räknas fram här.
static func stream(surface: String) -> AudioStream:
	var kind := surface if surface in ["wood", "metal", "ladder"] else "concrete"
	if not _streams.has(kind):
		var list := []
		for k in range(1, 6):
			for ext in ["ogg", "wav"]:
				var path := "res://sounds/step_%s_%d.%s" % [kind, k, ext]
				if ResourceLoader.exists(path):
					list.append(load(path))
					break
		if list.is_empty():
			for v in 4:
				list.append(_make(kind, v))
		_streams[kind] = list
	var l: Array = _streams[kind]
	return l[randi() % l.size()]


static func volume_db(vol: float) -> float:
	return BASE_DB + linear_to_db(maxf(vol, 0.001))


static func _make(kind: String, variant: int) -> AudioStreamWAV:
	var rate := 22050
	var length := 0.32 if kind == "metal" else 0.2
	var n := int(rate * length)
	var data := PackedByteArray()
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(kind) + variant * 101
	var j := rng.randf_range(0.92, 1.08)          # varje variant lite olika
	var toe := rng.randf_range(0.028, 0.045)       # häl först, sedan tå
	var lp := 0.0
	var lp2 := 0.0
	var prev := 0.0
	for i in n:
		var t := float(i) / rate
		var noise := rng.randf_range(-1.0, 1.0)
		var t2 := t - toe
		var e1 := exp(-t * 70.0)
		var e2 := exp(-t2 * 80.0) * 0.6 if t2 > 0.0 else 0.0
		var s := 0.0
		if kind == "wood":
			# ihåligt: dov ton i plankan och en mjuk knack
			lp = lerp(lp, noise, 0.25)
			s = lp * (e1 + e2) * 0.9 \
				+ sin(TAU * 150.0 * j * t) * exp(-t * 22.0) * 0.6 \
				+ sin(TAU * 390.0 * j * t) * exp(-t * 35.0) * 0.25 \
				+ (sin(TAU * 170.0 * j * t2) * exp(-t2 * 28.0) * 0.35 if t2 > 0.0 else 0.0)
		elif kind == "metal" or kind == "ladder":
			# plåt: klonk och toner som klingar ut
			lp = lerp(lp, noise, 0.5)
			var ring := exp(-t * (14.0 if kind == "metal" else 22.0))
			s = lp * (e1 + e2) * 0.55 \
				+ (sin(TAU * 520.0 * j * t) * 0.22 + sin(TAU * 1310.0 * j * t) * 0.14 \
				+ sin(TAU * 2470.0 * j * t) * 0.08) * ring \
				+ sin(TAU * 110.0 * j * t) * exp(-t * 40.0) * 0.4
		else:
			# betong: kort duns och lite grus (högpassat brus)
			lp = lerp(lp, noise, 0.3)
			lp2 = lerp(lp2, noise, 0.85)
			var grit := lp2 - prev
			prev = lp2
			s = lp * (e1 + e2) * 1.0 \
				+ sin(TAU * 85.0 * j * t) * exp(-t * 45.0) * 0.5 \
				+ grit * (exp(-t * 110.0) + (exp(-t2 * 120.0) * 0.6 if t2 > 0.0 else 0.0)) * 0.5
		var fade := clampf((length - t) / 0.02, 0.0, 1.0)
		data.encode_s16(i * 2, int(clampf(s * fade, -1.0, 1.0) * 28000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	return w
