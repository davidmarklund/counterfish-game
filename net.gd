extends Node
## Nätverket: en server som alla ansluter till över WebSocket, så att både
## exe- och webbversionen kan vara med. Samma skript körs på servern och hos
## klienterna, under samma nodsökväg (/root/Main/Net), så att RPC-anropen
## hittar rätt.
##
## Varje klient skickar sin egen position och blickriktning ungefär 30 gånger
## i sekunden, servern skickar vidare till de andra, och de andra visar
## figuren en bit bakåt i tiden så att den glider mjukt.
##
## Skott: den som skjuter avgör själv om den träffade någon (så som det såg
## ut på dess skärm) och skickar skadan via servern till den träffade. Den
## träffade drar av hälsan och säger till servern om den dog. Servern räknar
## frags och dödsfall och skickar poängen till alla.

const DEFAULT_PORT := 27015          # samma port som i CS
const SEND_RATE := 30.0              # uppdateringar per sekund från klienten
# Workern som vet var servern finns (worker/src/index.js). Det finns bara en server.
const LOOKUP_URL := "https://counterfish.marklund-david.workers.dev/server"
const REPORT_EVERY := 60.0           # sekunder mellan serverns rapporter till workern
const ALIVE_EVERY := 20.0            # sekunder mellan serverns livstecken till klienterna

signal connected                     # klient: vi är med på servern
signal connect_failed(reason: String)
signal disconnected(reason: String)
signal player_joined(id: int, pname: String, team: int)
signal player_left(id: int)
signal player_state(id: int, pos: Vector3, yaw: float, pitch: float, ducked: bool, kind: int)
signal server_found(address: String, players: int)
signal server_missing(reason: String)
signal hurt(attacker: int, dmg: int, group: String, hp: int)   # någon träffade oss; hp = hälsan enligt servern
signal score_changed
signal team_changed(id: int, team: int)   # någon (kanske vi själva) bytte lag
signal remote_shot(id: int, kind: int)
signal chat(id: int, pname: String, team: int, text: String)   # någon skrev i chatten
signal notice(text: String)          # händelse att visa i chatten, som att någon gick med

var is_server := false
var my_team := 1
var my_slot := 0
var players := {}                    # server: id -> {name, team, slot, k, d}
var roster := {}                     # klient: id -> {name, team, k, d}, vi själva också
var _send_acc := 0.0
var _joining := false
var max_peers := 32                  # server: högst så många samtidiga anslutningar (--max-peers=)


func host(port: int) -> Error:
	var peer := WebSocketMultiplayerPeer.new()
	var err := peer.create_server(port)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	is_server = true
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	print("SERVER: lyssnar på port %d" % port)
	_port = port
	_start_reporting()
	# Livstecken: Cloudflare-tunneln stänger en websocket där inget skickats
	# på ungefär 100 s. Det händer när man är ensam och spelet står still,
	# t.ex. när webbfliken ligger i bakgrunden (då kör inte Godot alls). Ett
	# litet meddelande från servern håller anslutningen vid liv.
	var alive := Timer.new()
	alive.wait_time = ALIVE_EVERY
	alive.autostart = true
	alive.timeout.connect(func() -> void: _alive.rpc())
	add_child(alive)
	return OK


@rpc("authority", "call_remote", "unreliable")
func _alive() -> void:
	pass


# --- servern talar om var den finns ---

var _port := DEFAULT_PORT
var _report_key := ""
var _report_address := ""


func _start_reporting() -> void:
	# Nyckeln kommer från miljövariabeln COUNTERFISH_KEY (server.env bredvid
	# docker-compose.yml). Utan den syns servern inte för spelarna, men går
	# fortfarande att nå med --join=adress.
	_report_key = OS.get_environment("COUNTERFISH_KEY")
	_report_address = OS.get_environment("COUNTERFISH_ADDRESS")
	if _report_key == "":
		print("SERVER: ingen COUNTERFISH_KEY, servern rapporterar inte var den finns")
		return
	var timer := Timer.new()
	timer.wait_time = REPORT_EVERY
	timer.autostart = true
	timer.timeout.connect(_report)
	add_child(timer)
	_report()


func _report() -> void:
	var req := HTTPRequest.new()
	add_child(req)
	req.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
		if result != HTTPRequest.RESULT_SUCCESS or code != 200:
			print("SERVER: kunde inte rapportera till workern (%d, %d) %s" % [result, code, body.get_string_from_utf8()])
		req.queue_free())
	var body := {"port": _port, "players": players.size()}
	if _report_address != "":
		body.address = _report_address
	req.request(LOOKUP_URL, ["Content-Type: application/json", "X-Server-Key: " + _report_key],
		HTTPClient.METHOD_POST, JSON.stringify(body))


## Klient: fråga workern var servern finns. Svaret kommer som server_found
## eller server_missing.
func find_server() -> void:
	var req := HTTPRequest.new()
	req.timeout = 8.0
	add_child(req)
	req.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
		req.queue_free()
		if result != HTTPRequest.RESULT_SUCCESS or code != 200:
			server_missing.emit("Kunde inte nå servern")
			return
		var data = JSON.parse_string(body.get_string_from_utf8())
		if data is Dictionary and data.get("online", false):
			server_found.emit(str(data.address), int(data.get("players", 0)))
		else:
			server_missing.emit("Servern är inte igång"))
	if req.request(LOOKUP_URL) != OK:
		req.queue_free()
		server_missing.emit("Kunde inte nå servern")


## Gör en adress av det man skrivit: "1.2.3.4", "dator:27015",
## "https://xyz.trycloudflare.com" eller en hel ws://-adress.
static func normalize(addr: String) -> String:
	var a := addr.strip_edges()
	if a.begins_with("https://"):
		a = "wss://" + a.substr(8)
	elif a.begins_with("http://"):
		a = "ws://" + a.substr(7)
	if not (a.begins_with("ws://") or a.begins_with("wss://")):
		a = "ws://" + a
	var rest := a.substr(a.find("//") + 2)
	var host_part := rest.split("/")[0]
	# ingen port angiven och vanlig ws: använd spelets port
	if a.begins_with("ws://") and not ":" in host_part:
		a = a.replace(host_part, host_part + ":%d" % DEFAULT_PORT)
	return a


func join(addr: String) -> Error:
	leave()
	var url := normalize(addr)
	if OS.has_feature("web") and url.begins_with("ws://") \
			and str(JavaScriptBridge.eval("location.protocol", true)) == "https:" \
			and not ("localhost" in url or "127.0.0.1" in url):
		connect_failed.emit("Webbversionen kräver en säker adress (wss:// eller https://)")
		return ERR_UNAVAILABLE
	var peer := WebSocketMultiplayerPeer.new()
	var err := peer.create_client(url)
	if err != OK:
		connect_failed.emit("Ogiltig adress: " + url)
		return err
	multiplayer.multiplayer_peer = peer
	_joining = true
	if not multiplayer.connected_to_server.is_connected(_on_connected):
		multiplayer.connected_to_server.connect(_on_connected)
		multiplayer.connection_failed.connect(_on_failed)
		multiplayer.server_disconnected.connect(_on_server_gone)
	print("NÄT: ansluter till ", url)
	return OK


func leave() -> void:
	if multiplayer.multiplayer_peer and not is_server:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_joining = false
	roster.clear()


func online() -> bool:
	return not is_server and multiplayer.multiplayer_peer != null \
		and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer) \
		and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


## Klienten anropar detta varje fysiksteg med sitt eget läge.
func send_state(dt: float, pos: Vector3, yaw: float, pitch: float, ducked: bool, kind: int) -> void:
	if not online():
		return
	_send_acc += dt
	if _send_acc < 1.0 / SEND_RATE:
		return
	_send_acc = 0.0
	_state.rpc_id(1, pos, yaw, pitch, ducked, kind)


## Vi träffade en annan spelare (dmg är redan räknad med träffzonen).
func send_hit(victim: int, dmg: int, group: String) -> void:
	if online():
		_hit.rpc_id(1, victim, dmg, group)


## Vi dog. attacker är 0 om vi dog av fallet. Servern räknar hälsan själv
## och bortser från det här om den redan vet att vi är döda.
func send_death(attacker: int, head: bool) -> void:
	if online():
		_died.rpc_id(1, attacker, head)


## Vi tog fallskada (servern håller räkningen på hälsan).
func send_fall(dmg: float) -> void:
	if online():
		_fall.rpc_id(1, int(dmg))


## Vi är uppe igen efter en död.
func send_spawned() -> void:
	if online():
		_spawned.rpc_id(1)


## Ett chattmeddelande till alla. Servern skickar det vidare.
func send_chat(text: String) -> void:
	if online():
		_say.rpc_id(1, text)


@rpc("authority", "call_remote", "reliable")
func _chat(id: int, text: String) -> void:
	var r: Dictionary = roster.get(id, {})
	chat.emit(id, str(r.get("name", "?")), int(r.get("team", 0)), text)


func send_shot(kind: int) -> void:
	if online():
		_shot.rpc_id(1, kind)


## Byt till andra laget (M). Servern bestämmer och meddelar alla.
func change_team() -> void:
	if online():
		_change_team.rpc_id(1)


func my_id() -> int:
	return multiplayer.get_unique_id()


# --- klient ---

var _my_name := "Spelare"


func set_my_name(n: String) -> void:
	_my_name = n


func _on_connected() -> void:
	_joining = false
	_hello.rpc_id(1, _my_name)


func _on_failed() -> void:
	_joining = false
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	connect_failed.emit("Kunde inte ansluta")


func _on_server_gone() -> void:
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	disconnected.emit("Servern stängde anslutningen")


@rpc("authority", "call_remote", "reliable")
func _welcome(team: int, slot: int, others: Array) -> void:
	my_team = team
	my_slot = slot
	print("NÄT: med på servern, lag %d, %d andra spelare" % [team, others.size()])
	roster.clear()
	roster[my_id()] = {"name": _my_name, "team": team, "k": 0, "d": 0}
	for p: Array in others:
		roster[p[0]] = {"name": p[1], "team": p[2], "k": p[3], "d": p[4]}
	connected.emit()
	for p: Array in others:
		player_joined.emit(p[0], p[1], p[2])
	score_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _joined(id: int, pname: String, team: int) -> void:
	roster[id] = {"name": pname, "team": team, "k": 0, "d": 0}
	player_joined.emit(id, pname, team)
	notice.emit("%s gick med" % pname)
	score_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _left(id: int) -> void:
	if roster.has(id):
		notice.emit("%s lämnade" % roster[id].name)
	roster.erase(id)
	player_left.emit(id)
	score_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _hurt(attacker: int, dmg: int, group: String, hp: int) -> void:
	print("NÄT: träffad av %d, %d skada (%s), %d kvar" % [attacker, dmg, group, hp])
	hurt.emit(attacker, dmg, group, hp)


@rpc("authority", "call_remote", "reliable")
func _score(id: int, k: int, d: int) -> void:
	print("NÄT: poäng %d: %d/%d" % [id, k, d])
	if roster.has(id):
		roster[id].k = k
		roster[id].d = d
		score_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _team_changed(id: int, team: int, slot: int) -> void:
	print("NÄT: %d bytte till lag %d" % [id, team])
	if roster.has(id):
		roster[id].team = team
	if id == my_id():
		my_team = team
		my_slot = slot
	team_changed.emit(id, team)
	score_changed.emit()


@rpc("authority", "call_remote", "unreliable_ordered")
func _remote_shot(id: int, kind: int) -> void:
	remote_shot.emit(id, kind)


@rpc("authority", "call_remote", "unreliable_ordered")
func _remote_state(id: int, pos: Vector3, yaw: float, pitch: float, ducked: bool, kind: int) -> void:
	player_state.emit(id, pos, yaw, pitch, ducked, kind)


# --- server ---

func _on_peer_connected(id: int) -> void:
	# Fler samtidiga anslutningar än max_peers stängs direkt, så att ingen kan
	# överbelasta servern genom att öppna hur många som helst.
	if multiplayer.get_peers().size() > max_peers:
		print("SERVER: full (%d anslutningar), stänger %d" % [max_peers, id])
		multiplayer.multiplayer_peer.disconnect_peer(id)
		return
	print("SERVER: ansluten ", id)


func _on_peer_disconnected(id: int) -> void:
	if players.has(id):
		print("SERVER: %s lämnade" % players[id].name)
		players.erase(id)
		_left.rpc(id)


@rpc("any_peer", "call_remote", "reliable")
func _hello(pname: String) -> void:
	if not is_server:
		return
	var id := multiplayer.get_remote_sender_id()
	pname = pname.strip_edges().left(20)
	if pname == "":
		pname = "Spelare"
	# varannan till varje lag, och en egen startplats i laget
	var counts := [0, 0, 0]
	for p in players.values():
		counts[p.team] += 1
	var team := 1 if counts[1] <= counts[2] else 2
	var slot := _free_slot(team)
	var others := []
	for oid in players:
		others.append([oid, players[oid].name, players[oid].team, players[oid].k, players[oid].d])
	players[id] = {"name": pname, "team": team, "slot": slot, "k": 0, "d": 0, "hp": 100, "alive": true}
	print("SERVER: %s gick med i lag %d (id %d)" % [pname, team, id])
	_welcome.rpc_id(id, team, slot, others)
	_send_guns(id)
	for oid in players:
		if oid != id:
			_joined.rpc_id(oid, id, pname, team)


var _said_at := {}    # id -> när spelaren senast skrev, mot spam


@rpc("any_peer", "call_remote", "reliable")
func _say(text: String) -> void:
	if not is_server:
		return
	var id := multiplayer.get_remote_sender_id()
	if not players.has(id):
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_said_at.get(id, -10.0)) < 0.5:
		return
	_said_at[id] = now
	text = text.replace("\n", " ").replace("\r", " ").strip_edges().left(100)
	if text == "":
		return
	print("SERVER: %s: %s" % [players[id].name, text])
	_chat.rpc(id, text)


## Första lediga startplatsen i ett lag
func _free_slot(team: int, skip := 0) -> int:
	var used := {}
	for pid in players:
		if pid != skip and players[pid].team == team:
			used[players[pid].slot] = true
	var slot := 0
	while used.has(slot):
		slot += 1
	return slot


@rpc("any_peer", "call_remote", "reliable")
func _change_team() -> void:
	if not is_server:
		return
	var id := multiplayer.get_remote_sender_id()
	if not players.has(id):
		return
	var team: int = 2 if players[id].team == 1 else 1
	players[id].team = team
	players[id].slot = _free_slot(team, id)
	players[id].hp = 100              # börjar om på andra sidan
	players[id].alive = true
	print("SERVER: %s bytte till lag %d" % [players[id].name, team])
	_team_changed.rpc(id, team, players[id].slot)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _state(pos: Vector3, yaw: float, pitch: float, ducked: bool, kind: int) -> void:
	if not is_server:
		return
	var id := multiplayer.get_remote_sender_id()
	if not players.has(id):
		return
	for oid in players:
		if oid != id:
			_remote_state.rpc_id(oid, id, pos, yaw, pitch, ducked, kind)


@rpc("any_peer", "call_remote", "reliable")
func _hit(victim: int, dmg: int, group: String) -> void:
	if not is_server:
		return
	var id := multiplayer.get_remote_sender_id()
	if id == victim or not players.has(id) or not players.has(victim):
		return
	if players[id].team == players[victim].team:
		return                       # ingen lagskada
	var p: Dictionary = players[victim]
	if not p.alive:
		return
	# Servern räknar hälsan, så att den som blir träffad dör även om dess
	# klient står still (t.ex. en webbläsarflik i bakgrunden).
	dmg = clampi(dmg, 0, 500)
	p.hp = maxi(p.hp - dmg, 0)
	_hurt.rpc_id(victim, id, dmg, group, p.hp)
	if p.hp <= 0:
		_kill(victim, id, group == "head")


@rpc("any_peer", "call_remote", "reliable")
func _died(attacker: int, head: bool) -> void:
	if not is_server:
		return
	var id := multiplayer.get_remote_sender_id()
	if not players.has(id) or not players[id].alive:
		return                       # redan död enligt servern
	_kill(id, attacker, head)


@rpc("any_peer", "call_remote", "reliable")
func _fall(dmg: int) -> void:
	if not is_server:
		return
	var id := multiplayer.get_remote_sender_id()
	if not players.has(id) or not players[id].alive:
		return
	players[id].hp = maxi(players[id].hp - clampi(dmg, 0, 500), 0)
	if players[id].hp <= 0:
		_kill(id, 0, false)


@rpc("any_peer", "call_remote", "reliable")
func _spawned() -> void:
	if not is_server:
		return
	var id := multiplayer.get_remote_sender_id()
	if players.has(id):
		players[id].hp = 100
		players[id].alive = true


## Någon dog (på servern): räkna dödsfall och frags och berätta för alla.
func _kill(id: int, attacker: int, head: bool) -> void:
	players[id].alive = false
	players[id].hp = 0
	players[id].d += 1
	_score.rpc(id, players[id].k, players[id].d)
	if attacker != id and players.has(attacker) and players[attacker].team != players[id].team:
		players[attacker].k += 1
		_score.rpc(attacker, players[attacker].k, players[attacker].d)
		print("SERVER: %s sköt %s%s" % [players[attacker].name, players[id].name, " (huvudskott)" if head else ""])


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _shot(kind: int) -> void:
	if not is_server:
		return
	var id := multiplayer.get_remote_sender_id()
	if not players.has(id):
		return
	for oid in players:
		if oid != id:
			_remote_shot.rpc_id(oid, id, kind)


# --- vapen på marken (servern bestämmer vilka som finns) ---
# Servern håller listan. En klient som kastar ett vapen säger till servern,
# som ger det ett nummer och berättar för alla. Varje klient låter det falla
# med sin egen fysik, och den som kastade säger sedan var det landade. Den som
# går över ett vapen frågar servern; den som hinner först får det.

signal gun_added(id: int, kind: int, pos: Vector3, rot: Quaternion, vel: Vector3, thrower: int)
signal gun_moved(id: int, pos: Vector3, rot: Quaternion)
signal gun_removed(id: int)
signal gun_given(kind: int, clip: int, reserve: int)

const SPOT_RESPAWN := 20.0           # sekunder innan banans vapen läggs ut igen
const MAX_THROWN := 24               # fler kastade vapen än så: det äldsta försvinner

var guns := {}                       # server: id -> {kind, clip, reserve, pos, rot, spot}
var gun_spots: Array = []            # server: [plats, vridning, sort, magasin, reserv]
var _gun_id := 0
var _spot_empty := {}                # server: platsens nummer -> tid då den blev tom
var _gun_clock := 0.0


## Server: lägg ut banans vapen och börja hålla koll på tomma platser.
func start_guns(spots: Array) -> void:
	gun_spots = spots
	for i in spots.size():
		_spawn_spot(i)
	var t := Timer.new()
	t.wait_time = 1.0
	t.autostart = true
	t.timeout.connect(_check_spots)
	add_child(t)


func _spawn_spot(i: int) -> void:
	var s: Array = gun_spots[i]
	_add_gun(s[2], s[3], s[4], s[0], s[1], Vector3.ZERO, i, 0)
	_spot_empty.erase(i)


func _check_spots() -> void:
	_gun_clock += 1.0
	var taken := {}
	for g in guns.values():
		taken[g.spot] = true
	for i in gun_spots.size():
		if taken.has(i):
			continue
		if not _spot_empty.has(i):
			_spot_empty[i] = _gun_clock
		elif _gun_clock - _spot_empty[i] >= SPOT_RESPAWN:
			_spawn_spot(i)


func _add_gun(kind: int, clip: int, reserve: int, pos: Vector3, rot: Quaternion, vel: Vector3, spot: int, thrower: int) -> void:
	_gun_id += 1
	guns[_gun_id] = {"kind": kind, "clip": clip, "reserve": reserve, "pos": pos, "rot": rot, "spot": spot}
	_gun_add.rpc(_gun_id, kind, pos, rot, vel, thrower)
	var thrown := guns.keys().filter(func(k: int) -> bool: return guns[k].spot < 0)
	if thrown.size() > MAX_THROWN:
		_remove_gun(thrown.min())


func _remove_gun(id: int) -> void:
	guns.erase(id)
	_gun_del.rpc(id)


## Server: en ny spelare får se alla vapen som ligger ute.
func _send_guns(to: int) -> void:
	for id in guns:
		var g: Dictionary = guns[id]
		_gun_add.rpc_id(to, id, g.kind, g.pos, g.rot, Vector3.ZERO, 0)


## Klient: vi släppte ett vapen (G, eller när vi dog).
func drop_gun(kind: int, clip: int, reserve: int, pos: Vector3, rot: Quaternion, vel: Vector3) -> void:
	if online():
		_gun_drop.rpc_id(1, kind, clip, reserve, pos, rot, vel)


## Klient: vårt kastade vapen har landat här.
func gun_landed(id: int, pos: Vector3, rot: Quaternion) -> void:
	if online():
		_gun_rest.rpc_id(1, id, pos, rot)


## Klient: vi vill ta upp vapnet.
func take_gun(id: int) -> void:
	if online():
		_gun_take.rpc_id(1, id)


@rpc("authority", "call_remote", "reliable")
func _gun_add(id: int, kind: int, pos: Vector3, rot: Quaternion, vel: Vector3, thrower: int) -> void:
	gun_added.emit(id, kind, pos, rot, vel, thrower)


@rpc("authority", "call_remote", "reliable")
func _gun_move(id: int, pos: Vector3, rot: Quaternion) -> void:
	gun_moved.emit(id, pos, rot)


@rpc("authority", "call_remote", "reliable")
func _gun_del(id: int) -> void:
	gun_removed.emit(id)


@rpc("authority", "call_remote", "reliable")
func _gun_give(kind: int, clip: int, reserve: int) -> void:
	gun_given.emit(kind, clip, reserve)


@rpc("any_peer", "call_remote", "reliable")
func _gun_drop(kind: int, clip: int, reserve: int, pos: Vector3, rot: Quaternion, vel: Vector3) -> void:
	if not is_server:
		return
	var id := multiplayer.get_remote_sender_id()
	if not players.has(id) or kind < 1 or kind > 5 or kind == 3:
		return
	_add_gun(kind, clampi(clip, 0, 100), clampi(reserve, 0, 200), pos, rot, vel.limit_length(20.0), -1, id)


@rpc("any_peer", "call_remote", "reliable")
func _gun_rest(id: int, pos: Vector3, rot: Quaternion) -> void:
	if not is_server or not guns.has(id):
		return
	var from := multiplayer.get_remote_sender_id()
	guns[id].pos = pos
	guns[id].rot = rot
	for oid in players:
		if oid != from:
			_gun_move.rpc_id(oid, id, pos, rot)


@rpc("any_peer", "call_remote", "reliable")
func _gun_take(id: int) -> void:
	if not is_server:
		return
	var from := multiplayer.get_remote_sender_id()
	if not players.has(from) or not guns.has(id):
		return
	var g: Dictionary = guns[id]
	_remove_gun(id)
	_gun_give.rpc_id(from, g.kind, g.clip, g.reserve)
