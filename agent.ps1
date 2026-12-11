param(
    [ValidateSet("phi4-mini", "qwen2.5-coder:3b", "qwen2.5-coder:1.5b", "qwen3:14b", "dsh")] $model
)

$env:OLLAMA_NUM_PARALLEL = "1"
$env:OLLAMA_MAX_LOADED_MODELS = "1"
$env:CUDA_VISIBLE_DEVICES = "2"  # Remplacez 0 par l'ID de votre GPU
ollama run $model
