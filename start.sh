#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"

A=/models/models
if [ ! -d "$A/Lightricks/LTX-2.5" ]; then
    echo "Models drive not mounted at /models" >&2
    exit 1
fi

docker compose up -d

# Pre-warm the LTX working set into RAM (background, optional)
L=$A/Lightricks/LTX-2.5
cat "$L"/diffusion_models/*distilled*int8* \
    "$L"/text_encoders/*int8* \
    "$L"/vae/*-vae-bf16* \
    "$L"/latent_upscale_models/*spatial* \
    "$A"/Comfy-Org/gemma-4/text_encoders/* > /dev/null &

echo "ComfyUI: http://localhost:8188  (weights warming in background)"
