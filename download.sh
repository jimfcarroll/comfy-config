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
# run a command as root: directly if already root, otherwise via sudo
SUDO() { if [ "$(id -u)" -eq 0 ]; then "$@"; else sudo "$@"; fi; }

# owner for files we create: the invoking user (the real user if run via sudo)
RUN_USER="${SUDO_USER:-$(id -un)}"
RUN_GROUP="$(id -gn "$RUN_USER")"

source "$SCRIPTDIR"/.env
COMFY_ROOT="$SCRIPTDIR"
COMFY_MODELS="$MODELS_ROOT/ComfyUI/models"
COMFY_NODES="$COMFY_ROOT/custom_nodes"
COMFY_WORKFLOW="$COMFY_ROOT/data/user/default/workflows"
SRC="$MODELS_ROOT/src"

# =============================================================================
# some functions
# =============================================================================
dl() { hf download "$@"; }

workflow() {  # workflow <url> <filename>; downloads if missing
  local f="$COMFY_WORKFLOW/$2"
  if [ ! -e "$f" ]; then
    if curl -fL --retry 3 -o "$f" "$1"; then
      echo "SUCCESS: $2"
    else
      echo "FAILED: $2" >&2
      rm -f "$f"
      return 1
    fi
  fi
}

node() {  # node <git-url> [commit]; clones only if missing
  local d="$COMFY_NODES/$(basename "$1" .git)"
  if [ ! -d "$d/.git" ]; then
      git clone "$1" "$d"
      touch "$d"/updated
  fi
  if [ -n "${2:-}" ]; then git -C "$d" checkout -q "$2"; fi
}

gguf() {  # gguf <repo> <pattern>...
  local repo="$1"; shift
  local inc=(); for p in "$@"; do inc+=(--include "$p"); done
  dl "$repo" "${inc[@]}" --local-dir "$MODELS_ROOT/$repo"
  if [ -z "$(find "$MODELS_ROOT/$repo" -name '*.gguf' -print -quit)" ]; then
    echo "NO FILES MATCHED: $repo $*" >&2
    return 1
  fi
}

repo() {  # repo <git-url>; clones only if missing
  local d="$SRC/$(basename "$1" .git)"
  [ -d "$d/.git" ] || git clone "$1" "$d"
}

# =============================================================================
# prep for the download
# =============================================================================

SUDO chown -R $RUN_USER:$RUN_GROUP "$COMFY_ROOT"/data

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

dl lightx2v/Minimax-h3-Turbo minimax_h3_fl2v_turbo_8step_v1.0_comfyui_bf16.safetensors --local-dir "$COMFY_MODELS/loras"

# --- Video upscalers ---
# SeedVR2: native ComfyUI nodes, no node pack needed
dl Comfy-Org/SeedVR2 \
  diffusion_models/seedvr2_3b_int8_convrot.safetensors \
  diffusion_models/seedvr2_7b_int8_convrot.safetensors \
  vae/seedvr2_ema_vae_fp16.safetensors \
  --local-dir "$COMFY_MODELS"

# optional larger variants, same repo and folder:
dl Comfy-Org/SeedVR2 diffusion_models/seedvr2_7b_fp16.safetensors diffusion_models/seedvr2_7b_sharp_fp16.safetensors --local-dir "$COMFY_MODELS"

# FlashVSR v1.1 weights (whole repo)
dl JunhaoZhuang/FlashVSR-v1.1 --local-dir "$COMFY_MODELS/FlashVSR-v1.1"

# --- MiniMax H3 Image: larger variants ---
# full-precision diffusion model (40.2 GB)
dl Comfy-Org/MiniMax-H3-Image \
  diffusion_models/minimax_h3_image_pruned_bf16.safetensors \
  --local-dir "$COMFY_MODELS"

# optional: full-precision text encoder, shared with H3 video
dl Comfy-Org/MiniMax-H3 text_encoders/qwen3vl_32b_minimax_h3_bf16.safetensors --local-dir "$COMFY_MODELS"

# optional: official 27B prompt enhancer (17.3 GB), only used when enable_PE is on
dl Comfy-Org/MiniMax-H3-Image text_encoders/qwen3.8_27b_minimax_h3_image_pe_w4a8_gptq.safetensors --local-dir "$COMFY_MODELS"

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
node https://github.com/lihaoyun6/ComfyUI-FlashVSR_Ultra_Fast.git
node https://github.com/Comfy-Org/ComfyUI_Nvidia_VFX_Nodes.git

# =============================================================================
# LLMs for llama.cpp (GGUF) and retrieval
# =============================================================================
# --- Chat / general
gguf unsloth/Qwen3.8-27B-GGUF          "*UD-Q6_K_XL*" "*UD-Q4_K_M*" "mmproj*"
gguf unsloth/Qwen3.6-35B-A3B-GGUF      "*Q4_K_M*" "mmproj*"
gguf unsloth/gemma-4-31b-it-GGUF       "*Q5_K_M*" "mmproj*"
gguf unsloth/gpt-oss-120b-GGUF         "gpt-oss-120b-F16.gguf"

# --- Coding
gguf unsloth/Qwen3-Coder-30B-A3B-Instruct-GGUF        "*Q5_K_M*"
gguf unsloth/Devstral-Small-2-24B-Instruct-2512-GGUF  "*Q6_K*"

# --- Small / fast
gguf unsloth/gpt-oss-20b-GGUF          "*F16*"
gguf unsloth/gemma-4-12b-it-GGUF       "*Q6_K*" "mmproj*"

# --- Embeddings and rerankers (small; whole repos)
for r in Qwen/Qwen3-Embedding-0.6B Qwen/Qwen3-Embedding-4B \
         Qwen/Qwen3-Reranker-0.6B  Qwen/Qwen3-Reranker-4B \
         BAAI/bge-m3 BAAI/bge-reranker-v2-m3; do
  dl "$r" --local-dir "$MODELS_ROOT/$r"
done

# --- Documents / OCR, speech baseline
dl zai-org/GLM-OCR                 --local-dir "$MODELS_ROOT/zai-org/GLM-OCR"
dl openai/whisper-large-v3-turbo   --local-dir "$MODELS_ROOT/openai/whisper-large-v3-turbo"

# --- Embeddings as GGUF, for llama.cpp's server
gguf Qwen/Qwen3-Embedding-0.6B-GGUF  "*Q8_0*"
gguf Qwen/Qwen3-Embedding-4B-GGUF    "*Q8_0*"

# =============================================================================
# Runtimes (source)
# =============================================================================
mkdir -p "$SRC"

repo https://github.com/ggml-org/llama.cpp.git
repo https://github.com/ikawrakow/ik_llama.cpp.git
