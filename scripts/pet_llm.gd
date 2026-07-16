extends Node
## Autoload: OpenAI-compatible chat client + persisted config.

signal reply_received(text: String)
signal request_failed(message: String)
signal config_changed

const HISTORY_LIMIT := 8

var config := LLMConfig.new()
var history: Array[Dictionary] = []

var _http: HTTPRequest
var _busy := false
var _busy_since_ms := 0


func _ready() -> void:
	config.load_from_disk()
	_http = HTTPRequest.new()
	_http.name = "LLMHTTPRequest"
	_http.timeout = config.timeout_sec
	add_child(_http)
	_http.request_completed.connect(_on_request_completed)


func is_busy() -> bool:
	return _busy


func busy_seconds() -> float:
	return (Time.get_ticks_msec() - _busy_since_ms) * 0.001 if _busy else 0.0


func cancel_pending() -> void:
	if not _busy:
		return
	_http.cancel_request()
	_busy = false
	_drop_last_user_if_needed()


func is_ready_to_chat() -> bool:
	return config.enabled and not config.model.is_empty() and not config.base_url.is_empty()


func reload_config() -> void:
	config.load_from_disk()
	_http.timeout = config.timeout_sec
	config_changed.emit()


func save_config() -> Error:
	var err := config.save_to_disk()
	_http.timeout = config.timeout_sec
	config_changed.emit()
	return err


func clear_history() -> void:
	history.clear()


func chat(user_text: String) -> bool:
	var text := user_text.strip_edges()
	if text.is_empty():
		request_failed.emit("请输入内容")
		return false
	if not config.enabled:
		request_failed.emit("LLM 未启用，请先在设置里打开")
		return false
	if _busy:
		request_failed.emit("上一条还在等回复（已 %d 秒，首次加载大模型可能要 1-2 分钟）" % int(busy_seconds()))
		return false
	if config.model.is_empty() or config.base_url.is_empty():
		request_failed.emit("请先配置 Base URL 和模型名")
		return false

	history.append({"role": "user", "content": text})
	_trim_history()

	var messages: Array = []
	if not config.system_prompt.is_empty():
		messages.append({"role": "system", "content": config.system_prompt})
	for item in history:
		messages.append(item)

	var body := {
		"model": config.model,
		"messages": messages,
		"temperature": config.temperature,
		"max_tokens": config.max_tokens,
		"stream": false,
	}

	var headers := PackedStringArray([
		"Content-Type: application/json",
	])
	if not config.api_key.is_empty():
		headers.append("Authorization: Bearer %s" % config.api_key)

	_busy = true
	_busy_since_ms = Time.get_ticks_msec()
	_http.timeout = config.timeout_sec
	var err := _http.request(
		config.chat_completions_url(),
		headers,
		HTTPClient.METHOD_POST,
		JSON.stringify(body)
	)
	if err != OK:
		_busy = false
		history.pop_back()
		request_failed.emit("发起请求失败（错误码 %s）" % err)
		return false
	return true


func test_connection() -> bool:
	## Lightweight non-history ping used by the settings panel.
	## Interrupts any in-flight request — the user explicitly asked to re-test.
	cancel_pending()
	if config.model.is_empty() or config.base_url.is_empty():
		request_failed.emit("请先配置 Base URL 和模型名")
		return false

	var body := {
		"model": config.model,
		"messages": [
			{"role": "system", "content": "Reply with exactly: ok"},
			{"role": "user", "content": "ping"},
		],
		"temperature": 0.0,
		# Reasoning models consume budget on hidden thinking before the reply.
		"max_tokens": 512,
		"stream": false,
	}
	var headers := PackedStringArray(["Content-Type: application/json"])
	if not config.api_key.is_empty():
		headers.append("Authorization: Bearer %s" % config.api_key)

	_busy = true
	_busy_since_ms = Time.get_ticks_msec()
	# Full timeout: first request may need to load the model into VRAM (1-2 min for 30B).
	_http.timeout = config.timeout_sec
	var err := _http.request(
		config.chat_completions_url(),
		headers,
		HTTPClient.METHOD_POST,
		JSON.stringify(body)
	)
	if err != OK:
		_busy = false
		request_failed.emit("发起测试失败（错误码 %s）" % err)
		return false
	return true


func _trim_history() -> void:
	while history.size() > HISTORY_LIMIT:
		history.pop_front()


func _on_request_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_busy = false
	_http.timeout = config.timeout_sec

	if result != HTTPRequest.RESULT_SUCCESS:
		_drop_last_user_if_needed()
		request_failed.emit("网络错误：%s" % _result_label(result))
		return

	var text := body.get_string_from_utf8()
	if response_code < 200 or response_code >= 300:
		_drop_last_user_if_needed()
		request_failed.emit("HTTP %s：%s" % [response_code, text.left(180)])
		return

	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		_drop_last_user_if_needed()
		request_failed.emit("响应不是 JSON")
		return

	var data: Dictionary = parsed
	var reply := _extract_assistant_text(data)
	if reply.is_empty():
		_drop_last_user_if_needed()
		request_failed.emit("响应里没有 assistant 内容")
		return

	# Only keep successful turns in history (test pings also land here; ignore if last user wasn't stored for test).
	if not history.is_empty() and history.back().get("role", "") == "user":
		history.append({"role": "assistant", "content": reply})
		_trim_history()

	reply_received.emit(reply.strip_edges())


func _drop_last_user_if_needed() -> void:
	if not history.is_empty() and history.back().get("role", "") == "user":
		history.pop_back()


func _extract_assistant_text(data: Dictionary) -> String:
	var choices: Variant = data.get("choices", null)
	if typeof(choices) != TYPE_ARRAY or choices.is_empty():
		# Some local servers return { "message": { "content": "..." } }
		var message: Variant = data.get("message", null)
		if typeof(message) == TYPE_DICTIONARY:
			return _text_from_message(message)
		return String(data.get("response", "")).strip_edges()

	var first: Variant = choices[0]
	if typeof(first) != TYPE_DICTIONARY:
		return ""
	var msg: Variant = first.get("message", {})
	if typeof(msg) == TYPE_DICTIONARY:
		return _text_from_message(msg)
	return String(first.get("text", "")).strip_edges()


func _text_from_message(msg: Dictionary) -> String:
	var content := String(msg.get("content", "")).strip_edges()
	if not content.is_empty():
		return content
	# Reasoning models may exhaust max_tokens inside the hidden thinking phase,
	# leaving content empty. Surface the tail of the reasoning instead of failing.
	for key in ["reasoning", "reasoning_content"]:
		var reasoning := String(msg.get(key, "")).strip_edges()
		if not reasoning.is_empty():
			return reasoning.right(200)
	return ""


func _result_label(result: int) -> String:
	match result:
		HTTPRequest.RESULT_CHUNKED_BODY_SIZE_MISMATCH:
			return "分块长度不匹配"
		HTTPRequest.RESULT_CANT_CONNECT:
			return "无法连接（检查服务是否启动、地址端口）"
		HTTPRequest.RESULT_CANT_RESOLVE:
			return "无法解析主机名"
		HTTPRequest.RESULT_CONNECTION_ERROR:
			return "连接错误"
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			return "TLS 握手失败"
		HTTPRequest.RESULT_NO_RESPONSE:
			return "无响应"
		HTTPRequest.RESULT_BODY_SIZE_LIMIT_EXCEEDED:
			return "响应过大"
		HTTPRequest.RESULT_BODY_DECOMPRESS_FAILED:
			return "解压失败"
		HTTPRequest.RESULT_REQUEST_FAILED:
			return "请求失败"
		HTTPRequest.RESULT_DOWNLOAD_FILE_CANT_OPEN, HTTPRequest.RESULT_DOWNLOAD_FILE_WRITE_ERROR:
			return "写文件失败"
		HTTPRequest.RESULT_REDIRECT_LIMIT_REACHED:
			return "重定向过多"
		HTTPRequest.RESULT_TIMEOUT:
			return "超时"
		_:
			return "未知错误 %s" % result
