FROM python:3.13-slim
RUN apt-get update && apt-get install -y --no-install-recommends git ffmpeg libgl1 libglib2.0-0 gcc libc6-dev && rm -rf /var/lib/apt/lists/* \
      && python -m pip install --upgrade pip \
      && pip install uv
WORKDIR /app
RUN git clone --depth 1 https://github.com/comfyanonymous/ComfyUI.git
WORKDIR /app/ComfyUI
RUN uv pip install --system --no-cache-dir torch torchvision torchaudio \
      --extra-index-url https://download.pytorch.org/whl/cu130 \
 && uv pip install --system --no-cache-dir -r requirements.txt
EXPOSE 8188
ENTRYPOINT ["bash", "/entrypoint.sh"]
CMD ["python", "main.py", "--listen", "0.0.0.0", "--port", "8188"]
