#!/bin/bash
# =============================================================================
# Preamble
# =============================================================================
set -euo pipefail
MAIN_DIR="$(dirname "$BASH_SOURCE")"
cd "$MAIN_DIR"
SCRIPTDIR="$(pwd -P)"
if [ ! -e "$SCRIPTDIR"/.venv ]; then
    python -m venv .venv
    source ./.venv/bin/activate
    python -m pip install --upgrade pip
    pip install uv
else
    source ./.venv/bin/activate
fi
cd - >/dev/null
# =============================================================================

uv pip install -U huggingface_hub
hf auth whoami >/dev/null 2>&1 || hf auth login          # needed for gated repos (FLUX.2-dev, possibly Gemma)

# =============================================================================
# some constants
# =============================================================================
COMFY_ROOT="$SCRIPTDIR"
MODELS_ROOT=/models/models

COMFY_MODELS="$MODELS_ROOT/ComfyUI/models"
COMFY_NODES="$COMFY_ROOT/custom_nodes"
COMFY_WORKFLOW="$COMFY_ROOT/data/user/default/workflows"

# =============================================================================
# some functions
# =============================================================================
dl() { hf download "$@" || echo "FAILED: $*" >&2; }

workflow() {  # workflow <url> <filename>; downloads if missing
  local f="$COMFY_WORKFLOW/$2"
  if [ ! -e "$f" ]; then
    if curl -fL --retry 3 -o "$f" "$1"; then
      echo "SUCCESS: $2"
    else
      echo "FAILED: $2" >&2
      rm -f "$f"
    fi
  fi
}

node() {  # node <git-url> [commit]; clones only if missing
  local d="$COMFY_NODES/$(basename "$1" .git)"
  if [ ! -d "$d/.git" ]; then
      git clone "$1" "$d" || { echo "FAILED: $1" >&2; return 0; }
      touch "$d"/updated
  fi
  if [ -n "${2:-}" ]; then git -C "$d" checkout -q "$2"; fi
}

# =============================================================================
# prep for the download
# =============================================================================

sudo chown -R jim:jim "$COMFY_ROOT"/data

# =============================================================================
# main model download
# =============================================================================
NOW=(
  # LLMs
  Qwen/Qwen3.8-27B
  openai/gpt-oss-120b
  mistralai/Mistral-Small-4-119B-2603
  google/gemma-4-31B-it
  # Video
  Lightricks/LTX-2.5
  Wan-AI/Wan2.2-TI2V-5B
  Wan-AI/Wan2.2-I2V-A14B
  Wan-AI/Wan2.2-T2V-A14B
  # Image
  black-forest-labs/FLUX.2-dev
  Qwen/Qwen-Image
  Tongyi-MAI/Z-Image-Turbo
  # Audio
  fishaudio/drama-3
  hexgrad/Kokoro-82M
  Qwen/Qwen3-ASR-1.7B
  ACE-Step/acestep-v15-xl-turbo
  ACE-Step/acestep-v15-xl-base
  openbmb/MiniCPM-o-4_5
)

FUTURE=(
  deepseek-ai/DeepSeek-V4.1-Flash-1017
  zai-org/GLM-5.3
  mistralai/Mistral-Large-4-1T-A52B-NVFP4
  # MiniMaxAI/MiniMax-M1-80k     # optional, ~0.9 TB est.
)

for r in "${NOW[@]}" "${FUTURE[@]}"; do
  hf download "$r" --local-dir "$MODELS_ROOT/$r"
done

hf download Comfy-Org/MiniMax-H3 \
  diffusion_models/minimax_h3_fl2va_pruned_int8_convrot.safetensors \
  text_encoders/qwen3vl_32b_minimax_h3_nvfp4_awq.safetensors \
  vae/minimax_h3_video_vae_fp16.safetensors \
  vae/minimax_h3_audio_vae_fp32.safetensors \
  --local-dir "$COMFY_MODELS"

hf download Comfy-Org/gemma-4 \
  --include "*gemma4_e2b_it_int8_convrot.safetensors" \
  --local-dir "$MODELS_ROOT"/Comfy-Org/gemma-4

# H3 reference-to-video: model, template-default VAE, optional turbo LoRA
hf download Comfy-Org/MiniMax-H3 \
  diffusion_models/minimax_h3_ref2va_pruned_int8_convrot.safetensors \
  vae/minimax_h3_video_vae_int8_convrot.safetensors \
  loras/minimax_h3_ref2v_turbo_4step_v0.1_comfyui_bf16.safetensors \
  --local-dir "$COMFY_MODELS"

# LTX-2.5 Ingredients (reference sheet) LoRA
hf download Lightricks/LTX-2.5-22b-IC-LoRA-Ingredients \
   --local-dir "$MODELS_ROOT"/Lightricks/LTX-2.5-22b-IC-LoRA-Ingredients

dl Comfy-Org/MiniMax-H3 \
  --include "diffusion_models/minimax_h3_ref2va_int8_convrot.safetensors" \
            "diffusion_models/minimax_h3_ref2va_bf16.safetensors" \
            "diffusion_models/minimax_h3_fl2va_int8_convrot.safetensors" \
  --local-dir "$COMFY_MODELS"
ls -la "$COMFY_MODELS/diffusion_models/" | grep minimax || true

# =============================================================================
# Image models, ComfyUI-ready builds
# =============================================================================

# --- Qwen-Image 2.1: generate + edit, up to 10 references
dl Comfy-Org/Qwen-Image-2.1 \
  diffusion_models/qwen_image_2.1_int8_convrot.safetensors \
  diffusion_models/qwen_image_2.1_bf16.safetensors \
  text_encoders/qwen3vl_8b_int8_convrot.safetensors \
  text_encoders/qwen3.5_9b_qwen_image_2.1_pe_t2i.int8_convrot.safetensors \
  text_encoders/qwen3.5_9b_qwen_image_2.1_pe_i2i.int8_convrot.safetensors \
  vae/qwen_image_2.1_vae_bf16.safetensors \
  loras/qwen_image_2.1_turbo_lora_avg_rank_178_bf16.safetensors \
  --local-dir "$COMFY_MODELS"

# --- MiniMax H3-Image: generate + edit, up to 16 references
dl Comfy-Org/MiniMax-H3-Image \
  diffusion_models/minimax_h3_image_pruned_int8_convrot.safetensors \
  vae/minimax_h3_image_vae_fp16.safetensors \
  --local-dir "$COMFY_MODELS"
dl Comfy-Org/MiniMax-H3 \
  text_encoders/qwen3vl_32b_minimax_h3_int8_convrot.safetensors \
  --local-dir "$COMFY_MODELS"
dl Comfy-Org/Qwen3.5 \
  text_encoders/qwen3.5_9b_w4a8_gptq.safetensors \
  --local-dir "$COMFY_MODELS"
dl akatz-ai/MiniMax-H3-Image-Character-Swap-LoRA \
  h3_image_character_swap_v1.safetensors \
  --local-dir "$COMFY_MODELS/loras"

# --- Krea 2 Turbo: stylised text-to-image
dl Comfy-Org/Krea-2 \
  diffusion_models/krea2_turbo_fp8_scaled.safetensors \
  diffusion_models/krea2_turbo_int8_convrot.safetensors \
  text_encoders/qwen3vl_4b_fp8_scaled.safetensors \
  vae/qwen_image_vae.safetensors \
  --local-dir "$COMFY_MODELS"

# --- FLUX.2 dev, quantized (repo nests files under split_files/)
dl Comfy-Org/flux2-dev \
  split_files/diffusion_models/flux2_dev_fp8mixed.safetensors \
  split_files/text_encoders/mistral_3_small_flux2_fp8.safetensors \
  split_files/vae/flux2-vae.safetensors \
  --local-dir "$MODELS_ROOT/Comfy-Org/flux2-dev"

# --- Z-Image Turbo: fast drafts (also under split_files/)
dl Comfy-Org/z_image_turbo \
  split_files/diffusion_models/z_image_turbo_bf16.safetensors \
  split_files/text_encoders/qwen_3_4b.safetensors \
  split_files/vae/ae.safetensors \
  --local-dir "$MODELS_ROOT/Comfy-Org/z_image_turbo"

# =============================================================================
# Workflows -> ComfyUI's saved-workflows folder (mounted as data/user)
# =============================================================================
mkdir -p "$COMFY_WORKFLOW"

workflow "https://raw.githubusercontent.com/Lightricks/ComfyUI-LTXVideo/master/example_workflows/2.5/LTX-2.5_ICLoRA_Ingredients_Single_Stage_Distilled.json" \
   ltx25_ingredients.json

# =============================================================================
# Custom node packs -> mounted at /app/ComfyUI/custom_nodes
# =============================================================================
mkdir -p "$COMFY_NODES"

node https://github.com/Lightricks/ComfyUI-LTXVideo.git
