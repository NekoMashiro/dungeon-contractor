extends SceneTree
## Headless GameSession host for the MCP server. Speaks newline-delimited JSON on localhost.
const Copy = preload("res://copy.gd")

const Session = preload("res://app/session.gd")
const JsonUtil = preload("res://mcp/json_util.gd")
const Catalog = preload("res://mcp/catalog.gd")
const Observe = preload("res://mcp/observe.gd")

const DEFAULT_PORT := 3010

var _rules: Dictionary
var _session
var _server := TCPServer.new()
var _clients: Array = []
var _port := DEFAULT_PORT
var _allow_debug := true


func _initialize() -> void:
	var data = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	if not data is Dictionary:
		push_error("Run tools/export_rules.py before starting the MCP host")
		quit(1)
		return
	_rules = data
	_port = _read_port()
	_allow_debug = not OS.get_cmdline_user_args().has("--no-debug")
	var err := _server.listen(_port, "127.0.0.1")
	if err != OK:
		push_error("MCP host failed to listen on 127.0.0.1:%d" % _port)
		quit(1)
		return
	_session = Session.new(_rules)
	printerr("MCP_HOST_READY port=%d" % _port)


func _process(_dt: float) -> bool:
	if _server.is_connection_available():
		var peer := _server.take_connection()
		peer.set_no_delay(true)
		_clients.append({"peer": peer, "buf": ""})
	var kept: Array = []
	for client in _clients:
		var peer: StreamPeerTCP = client.peer
		peer.poll()
		var status := peer.get_status()
		if status == StreamPeerTCP.STATUS_NONE or status == StreamPeerTCP.STATUS_ERROR:
			continue
		if status != StreamPeerTCP.STATUS_CONNECTED:
			kept.append(client)
			continue
		var available := peer.get_available_bytes()
		if available > 0:
			var chunk: PackedByteArray = peer.get_data(available)[1]
			client.buf += chunk.get_string_from_utf8()
			while true:
				var nl: int = str(client.buf).find("\n")
				if nl < 0:
					break
				var line := str(client.buf).substr(0, nl).strip_edges()
				client.buf = str(client.buf).substr(nl + 1)
				if not line.is_empty():
					_reply(peer, line)
		kept.append(client)
	_clients = kept
	return false


func _read_port() -> int:
	for arg in OS.get_cmdline_user_args():
		if str(arg).begins_with("--port="):
			return int(str(arg).substr(7))
		if str(arg) == "--port":
			continue
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if str(args[i]) == "--port" and i + 1 < args.size():
			return int(args[i + 1])
	return DEFAULT_PORT


func _reply(peer: StreamPeerTCP, line: String) -> void:
	var parsed = JSON.parse_string(line)
	var response := {"id": null, "ok": false, "error": Copy.t(Copy.HOST_NEED_JSON_OBJECT)}
	if parsed is Dictionary:
		response.id = parsed.get("id", null)
		response = _handle(parsed)
	var payload := JSON.stringify(response) + "\n"
	peer.put_data(payload.to_utf8_buffer())


func _handle(req: Dictionary) -> Dictionary:
	var method := str(req.get("method", ""))
	var params: Dictionary = req.get("params", {}) if req.get("params") is Dictionary else {}
	match method:
		"ping":
			return _ok(req, {"pong": true, "phase": _session.view().phase, "revision": _session.view().revision})
		"new_game":
			var seed_value := -1
			if params.has("seed") and params.seed != null:
				seed_value = JsonUtil.as_int(params.seed, -1)
			_session = Session.new(_rules, seed_value)
			return _ok(req, Observe.build(_session, _rules))
		"observe":
			return _ok(req, Observe.build(_session, _rules))
		"inspect":
			return _ok(req, Observe.inspect(_session, _rules, params))
		"catalog":
			return _ok(req, Catalog.section(_rules, str(params.get("section", "guide"))))
		"help":
			return _ok(req, Catalog.play_guide())
		"preview":
			return _command(req, params, false)
		"dispatch", "act":
			return _command(req, params, true)
		"predict":
			return _predict(req, params)
		_:
			return {"id": req.get("id", null), "ok": false, "error": Copy.t(Copy.HOST_UNKNOWN_METHOD) % method}


func _command(req: Dictionary, params: Dictionary, commit: bool) -> Dictionary:
	var raw: Dictionary = params.get("command", params)
	if not raw is Dictionary or str(raw.get("op", "")).is_empty():
		return {"id": req.get("id", null), "ok": false, "error": Copy.t(Copy.HOST_MISSING_OP)}
	if str(raw.op).begins_with("debug_") and not _allow_debug:
		return {"id": req.get("id", null), "ok": false, "error": Copy.t(Copy.HOST_DEBUG_DISABLED)}
	var cmd := JsonUtil.coerce_command(raw)
	if not cmd.has("revision"):
		cmd.revision = int(_session.view().revision)
	var result: Dictionary = _session.dispatch(cmd) if commit else _session.preview(cmd)
	var payload := {
		"ok": bool(result.get("ok", false)),
		"reason": str(result.get("reason", "")),
		"result": JsonUtil.to_json(result),
		"observation": Observe.build(_session, _rules),
	}
	return _ok(req, payload)


func _predict(req: Dictionary, params: Dictionary) -> Dictionary:
	var site_id := str(params.get("site_id", ""))
	var opts := {"detail": bool(params.get("detail", false))}
	var pred: Dictionary
	if site_id.is_empty():
		pred = _session.predict(opts)
	else:
		pred = _session.predict_camp(site_id, opts)
	return _ok(req, JsonUtil.to_json(pred))


func _ok(req: Dictionary, result: Variant) -> Dictionary:
	return {"id": req.get("id", null), "ok": true, "result": result}
