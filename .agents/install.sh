#!/usr/bin/env bash
set -euo pipefail

# Persist ~/.local/bin on PATH for both interactive and non-interactive shells.
mkdir -p "$HOME/.local/bin"
if [ -f "$HOME/.bashrc" ]; then
  sed -i '/case \$- in/,/esac/d' "$HOME/.bashrc"
fi
touch "$HOME/.bashrc"
grep -qxF 'export PATH="$HOME/.local/bin:$PATH"' "$HOME/.bashrc" \
  || echo 'export PATH="$HOME/.local/bin:$PATH"' >> "$HOME/.bashrc"
export PATH="$HOME/.local/bin:$PATH"

# Install Linux build dependencies and optional analysis engines from apt.
if command -v apt-get >/dev/null 2>&1; then
  pkgs=(
    libxkbcommon-dev
    libwayland-dev
    libx11-dev
    libxrandr-dev
    libxi-dev
    libgl1-mesa-dev
    libgtk-3-dev
    lldb
    tshark
    binwalk
    rtl-433
    mitmproxy
  )
  missing=()
  for pkg in "${pkgs[@]}"; do
    if ! dpkg -s "$pkg" >/dev/null 2>&1; then
      missing+=("$pkg")
    fi
  done
  if [ "${#missing[@]}" -gt 0 ]; then
    sudo apt-get update -o Dpkg::Use-Pty=0 -o DPkg::Lock::Timeout=60
    sudo apt-get install -y -o Dpkg::Use-Pty=0 -o DPkg::Lock::Timeout=60 \
      --no-install-recommends "${missing[@]}"
  fi
fi

# Build and install craft-anything-cli from this workspace.
if ! command -v craft-anything-cli >/dev/null 2>&1; then
  cargo install --path apps/craft-anything-cli --locked
fi

# Install Frida and Unblob via pipx.
if command -v pipx >/dev/null 2>&1; then
  command -v frida >/dev/null 2>&1 || pipx install frida-tools
  command -v unblob >/dev/null 2>&1 || pipx install unblob
fi

# Install ILSpy CLI (ilspycmd) via dotnet tool.
if command -v dotnet >/dev/null 2>&1 && ! command -v ilspycmd >/dev/null 2>&1; then
  dotnet tool install --global ilspycmd
fi

# Install Rizin static build on Linux x86_64 with SHA-256 verification.
if [ "$(uname -s)" = "Linux" ] && [ "$(uname -m)" = "x86_64" ] && ! command -v rizin >/dev/null 2>&1; then
  rizin_ver="v0.9.1"
  rizin_sha256="9102249a9f0b6319c5334a2e5cf8d9cc3f2035e1d3def027c41f6a90f647e8cf"
  rizin_url="https://github.com/rizinorg/rizin/releases/download/${rizin_ver}/rizin-${rizin_ver}-static-x86_64.tar.xz"
  rizin_dir="$HOME/.local/opt/rizin"
  tmp_dir="$(mktemp -d)"
  trap 'rm -rf "$tmp_dir"' EXIT
  curl -fsSL -o "$tmp_dir/rizin.tar.xz" "$rizin_url"
  echo "${rizin_sha256}  $tmp_dir/rizin.tar.xz" | sha256sum -c -
  rm -rf "$rizin_dir"
  mkdir -p "$rizin_dir"
  tar -xJf "$tmp_dir/rizin.tar.xz" -C "$rizin_dir"
  ln -sf "$rizin_dir/bin/rizin" "$HOME/.local/bin/rizin"
fi

# Install Craft Anything managed engines when not already present (AI backend left unconfigured).
engines_json="$(craft-anything-cli engines-list)"
for engine in ghidra jadx apktool vineflower; do
  if ! printf '%s' "$engines_json" | python3 -c '
import json, sys
target = sys.argv[1]
data = json.load(sys.stdin)
for item in data.get("result", {}).get("engines", []):
    if item.get("id") == target and item.get("found"):
        sys.exit(0)
sys.exit(1)
' "$engine"; then
    craft-anything-cli engines-install --engine "$engine"
  fi
done
