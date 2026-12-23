extends Node
## Fire-and-forget playtest log upload. Failures never block play or restart.

const PORT := 3001
const PATH := "/v1/logs"
const RETRIES := 3
const RETRY_DELAY := 1.5

var enabled := true
var _queue: Array = []
var _busy := false
var _attempt := 0
var _waiting := false
var _http: HTTPRequest
var _retry: Timer


func _ready() -> void:
	_http = HTTPRequest.new()
	_http.timeout = 8.0
	add_child(_http)
	_http.request_completed.connect(_on_completed)
	_retry = Timer.new()
	_retry.one_shot = true
	add_child(_retry)
	_retry.timeout.connect(_send_next)


func submit(payload: Dictionary) -> void:
	if not enabled or payload.is_empty() or str(payload.get("game_id", "")).is_empty():
		return
	_queue.append(payload.duplicate(true))
	if not _busy and _retry.is_stopped():
		_send_next()


func endpoint() -> String:
	return "http://%s:%d%s" % [_host(), PORT, PATH]


func _host() -> String:
	if OS.has_feature("web"):
		var host := str(JavaScriptBridge.eval("window.location.hostname", true))
		if not host.is_empty():
			return host
	return "127.0.0.1"


func _send_next() -> void:
	if _busy or _queue.is_empty():
		return
	_busy = true
	_waiting = true
	_attempt += 1
	var body := JSON.stringify(_queue[0])
	var error := _http.request(endpoint(), ["Content-Type: application/json"], HTTPClient.METHOD_POST, body)
	if error != OK:
		_waiting = false
		_finish_attempt(false)


func _on_completed(_result: int, code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	if not _waiting:
		return
	_waiting = false
	_finish_attempt(code >= 200 and code < 300)


func _finish_attempt(ok: bool) -> void:
	if ok:
		_queue.pop_front()
		_attempt = 0
		_busy = false
		_send_next()
		return
	if _attempt < RETRIES:
		_busy = false
		_retry.start(RETRY_DELAY)
		return
	_queue.pop_front()
	_attempt = 0
	_busy = false
	_send_next()
