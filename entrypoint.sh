#!/usr/bin/env bash
set -euo pipefail
shopt -s nullglob
for r in custom_nodes/*/requirements.txt; do
  echo "[entrypoint] installing $r"
  SECONDS=0
  uv pip install --system -r "$r"
  echo "[entrypoint] done in ${SECONDS}s"
done
# Hide LTX-2.3 templates: prune them from the installed template index (unsupported hack)
python - <<'EOF' || echo "entrypoint: template prune failed (layout changed?)" >&2
import glob, json, site
PAT = "ltx2_3"
n = files = 0
for sp in site.getsitepackages():
    for f in glob.glob(f"{sp}/comfyui_workflow_templates_json/templates/index*.json"):
        with open(f, encoding="utf-8") as fh:
            cats = json.load(fh)
        if not isinstance(cats, list):
            continue
        hit = 0
        for c in cats:
            if isinstance(c, dict) and isinstance(c.get("templates"), list):
                keep = [t for t in c["templates"]
                        if not (isinstance(t, dict) and PAT in str(t.get("name", "")))]
                hit += len(c["templates"]) - len(keep)
                c["templates"] = keep
        if hit:
            with open(f, "w", encoding="utf-8") as fh:
                json.dump(cats, fh, ensure_ascii=False)
            n += hit; files += 1
print(f"entrypoint: pruned {n} {PAT} template entries in {files} index files")
EOF
echo "[entrypoint] starting: $*"
exec "$@"
