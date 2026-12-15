class_name OliverPrompt
extends Resource
## Farmer Oliver's personality and fallback lines (Slice 6.5).
## The system prompt is the canonical voice/knowledge rules; the service
## falls back to built-in defaults if this resource is missing or empty.

@export var system_prompt: String = ""
@export var fallback_lines: Array[String] = []
