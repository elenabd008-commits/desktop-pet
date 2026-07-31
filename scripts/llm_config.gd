class_name LLMConfig
extends RefCounted
## Persisted LLM connection settings (OpenAI-compatible chat API).

## user:// survives export (res:// is read-only inside the packed .pck)
## and keeps the API key out of the repository directory.
const CONFIG_PATH := "user://llm_config.cfg"
const LEGACY_CONFIG_PATH := "res://llm_config.cfg"
const SECTION := "llm"

const DEFAULTS := {
	"enabled": true,
	"base_url": "http://127.0.0.1:11434/v1",
	"api_key": "",
	"model": "gemma4:31b",
	"temperature": 0.7,
	# Reasoning models (gemma4 etc.) spend budget on hidden thinking first;
	# too-small values yield an empty visible reply.
	"max_tokens": 1024,
	# First request after Ollama loads a 30B model can take 1-2 minutes.
	"timeout_sec": 180.0,
	"system_prompt": "你是桌面上的陪伴宠物小骑士，性格活泼、简短、友好。用一两句中文回答，不要列表，不要说自己是 AI。",
}

var enabled: bool = DEFAULTS["enabled"]
var base_url: String = DEFAULTS["base_url"]
var api_key: String = DEFAULTS["api_key"]
var model: String = DEFAULTS["model"]
var temperature: float = DEFAULTS["temperature"]
var max_tokens: int = DEFAULTS["max_tokens"]
var timeout_sec: float = DEFAULTS["timeout_sec"]
var system_prompt: String = DEFAULTS["system_prompt"]


func load_from_disk() -> void:
	var cfg := ConfigFile.new()
	var migrated := false
	if cfg.load(CONFIG_PATH) != OK:
		# One-time migration from the old in-repo location.
		if cfg.load(LEGACY_CONFIG_PATH) != OK:
			_apply_defaults()
			return
		migrated = true
	enabled = bool(cfg.get_value(SECTION, "enabled", DEFAULTS["enabled"]))
	base_url = String(cfg.get_value(SECTION, "base_url", DEFAULTS["base_url"]))
	api_key = String(cfg.get_value(SECTION, "api_key", DEFAULTS["api_key"]))
	model = String(cfg.get_value(SECTION, "model", DEFAULTS["model"]))
	temperature = float(cfg.get_value(SECTION, "temperature", DEFAULTS["temperature"]))
	max_tokens = int(cfg.get_value(SECTION, "max_tokens", DEFAULTS["max_tokens"]))
	timeout_sec = float(cfg.get_value(SECTION, "timeout_sec", DEFAULTS["timeout_sec"]))
	system_prompt = String(cfg.get_value(SECTION, "system_prompt", DEFAULTS["system_prompt"]))
	normalize()
	if migrated:
		save_to_disk()


func save_to_disk() -> Error:
	normalize()
	var cfg := ConfigFile.new()
	cfg.set_value(SECTION, "enabled", enabled)
	cfg.set_value(SECTION, "base_url", base_url)
	cfg.set_value(SECTION, "api_key", api_key)
	cfg.set_value(SECTION, "model", model)
	cfg.set_value(SECTION, "temperature", temperature)
	cfg.set_value(SECTION, "max_tokens", max_tokens)
	cfg.set_value(SECTION, "timeout_sec", timeout_sec)
	cfg.set_value(SECTION, "system_prompt", system_prompt)
	return cfg.save(CONFIG_PATH)


func normalize() -> void:
	base_url = base_url.strip_edges().trim_suffix("/")
	model = model.strip_edges()
	api_key = api_key.strip_edges()
	system_prompt = system_prompt.strip_edges()
	temperature = clampf(temperature, 0.0, 2.0)
	max_tokens = clampi(max_tokens, 16, 8192)
	timeout_sec = clampf(timeout_sec, 5.0, 600.0)


func chat_completions_url() -> String:
	normalize()
	if base_url.ends_with("/chat/completions"):
		return base_url
	return base_url + "/chat/completions"


func apply_preset(preset: String) -> void:
	match preset:
		"ollama":
			base_url = "http://127.0.0.1:11434/v1"
			if model.is_empty():
				model = "gemma4:31b"
			api_key = ""
		"lmstudio":
			base_url = "http://127.0.0.1:1234/v1"
			if model.is_empty():
				model = "local-model"
			api_key = ""
		"openai":
			base_url = "https://api.openai.com/v1"
			if model.is_empty() or model == "gemma4:31b" or model == "local-model":
				model = "gpt-4o-mini"
		_:
			pass


func _apply_defaults() -> void:
	enabled = DEFAULTS["enabled"]
	base_url = DEFAULTS["base_url"]
	api_key = DEFAULTS["api_key"]
	model = DEFAULTS["model"]
	temperature = DEFAULTS["temperature"]
	max_tokens = DEFAULTS["max_tokens"]
	timeout_sec = DEFAULTS["timeout_sec"]
	system_prompt = DEFAULTS["system_prompt"]
