let base_url : Protocol.model_brand -> string = function
  | Brand_openai -> "https://api.openai.com/v1"
  | Brand_openrouter -> "https://openrouter.ai/api/v1"
  | Brand_qwen -> "https://dashscope-intl.aliyuncs.com/compatible-mode/v1"
  | Brand_deepseek -> "https://api.deepseek.com/v1"
  | Brand_gemini -> "https://generativelanguage.googleapis.com/v1beta/openai"

let variable : Protocol.model_brand -> string = function
  | Brand_openai -> "OPENAI_API_KEY"
  | Brand_openrouter -> "OPENROUTER_API_KEY"
  | Brand_qwen -> "DASHSCOPE_API_KEY"
  | Brand_deepseek -> "DEEPSEEK_API_KEY"
  | Brand_gemini -> "GEMINI_API_KEY"
