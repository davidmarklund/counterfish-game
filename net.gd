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

signal connected                     # klient: vi är med på servern
signal connect_failed(reason: String)
signal disconnected(reason: String)
signal player_joined(id: int, pname: String, team: int)
signal player_left(id: int)
signal player_state(id: int, pos: Vector3, yaw: float, pitch: float, ducked: bool)
signal server_found(address: String, players: int)
signal server_missing(reason: String)
signal hurt(attacker: int, dmg: int, group: String)   # någon träffade oss
signal score_changed
signal team_changed(id: int, team: int)   # någon (kanske vi själva) bytte lag
signal remote_shot(id: int, kind: int)

var is_server := false
var my_team := 1
var my_slot := 0
var players := {}                    # server: id -> {name, team, slot, k, d}
var roster := {}                     # klient: id -> {name, team, k, d}, vi själva också
var _send_acc := 0.0
var _joining := false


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
	return OK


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
func send_state(dt: float, pos: Vector3, yaw: float, pitch: float, ducked: bool) -> void:
	if not online():
		return
	_send_acc += dt
	if _send_acc < 1.0 / SEND_RATE:
		return
	_send_acc = 0.0
	_state.rpc_id(1, pos, yaw, pitch, ducked)


## Vi träffade en annan spelare (dmg är redan räknad med träffzonen).
func send_hit(victim: int, dmg: int, group: String) -> void:
	if online():
		_hit.rpc_id(1, victim, dmg, group)


## Vi dog. attacker är 0 om vi dog av fallet.
func send_death(attacker: int, head: bool) -> void:
	if online():
		_died.rpc_id(1, attacker, head)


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
	score_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _left(id: int) -> void:
	roster.erase(id)
	player_left.emit(id)
	score_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _hurt(attacker: int, dmg: int, group: String) -> void:
	print("NÄT: träffad av %d, %d skada (%s)" % [attacker, dmg, group])
	hurt.emit(attacker, dmg, group)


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
func _remote_state(id: int, pos: Vector3, yaw: float, pitch: float, ducked: bool) -> void:
	player_state.emit(id, pos, yaw, pitch, ducked)


# --- server ---

func _on_peer_connected(id: int) -> void:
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
	players[id] = {"name": pname, "team": team, "slot": slot, "k": 0, "d": 0}
	print("SERVER: %s gick med i lag %d (id %d)" % [pname, team, id])
	_welcome.rpc_id(id, team, slot, others)
	for oid in players:
		if oid != id:
			_joined.rpc_id(oid, id, pname, team)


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
	print("SERVER: %s bytte till lag %d" % [players[id].name, team])
	_team_changed.rpc(id, team, players[id].slot)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _state(pos: Vector3, yaw: float, pitch: float, ducked: bool) -> void:
	if not is_server:
		return
	var id := multiplayer.get_remote_sender_id()
	if not players.has(id):
		return
	for oid in players:
		if oid != id:
			_remote_state.rpc_id(oid, id, pos, yaw, pitch, ducked)


@rpc("any_peer", "call_remote", "reliable")
func _hit(victim: int, dmg: int, group: String) -> void:
	if not is_server:
		return
	var id := multiplayer.get_remote_sender_id()
	if id == victim or not players.has(id) or not players.has(victim):
		return
	if players[id].team == players[victim].team:
		return                       # ingen lagskada
	_hurt.rpc_id(victim, id, clampi(dmg, 0, 500), group)


@rpc("any_peer", "call_remote", "reliable")
func _died(attacker: int, head: bool) -> void:
	if not is_server:
		return
	var id := multiplayer.get_remote_sender_id()
	if not players.has(id):
		return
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
