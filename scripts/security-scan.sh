#!/usr/bin/env bash
# Repo security & leaks scan (parity with u880-mainline):
#   1. gitleaks (git history + working tree)
#   2. bandit -ll (medium/high Python security checks on tablet-rootfs/ & tools/)
#   3. shellcheck -S warning (shell scripts in tablet-rootfs/usr/local/bin & scripts/)
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"

run_scan() {
  echo "=== 1. gitleaks (git history) ==="
  gitleaks git --no-banner --redact --config "$ROOT/.gitleaks.toml" .

  echo "=== 2. gitleaks (working tree) ==="
  gitleaks dir --no-banner --redact --config "$ROOT/.gitleaks.toml" .

  echo "=== 3. bandit -ll (Python scripts) ==="
  mapfile -t py_files < <(
    find tablet-rootfs tools -type f \( -name '*.py' -o -executable \) 2>/dev/null \
      | while read -r f; do
          case "$f" in
            *.py) echo "$f" ;;
            *) head -n1 "$f" 2>/dev/null | grep -qE '^#!.*python' && echo "$f" || true ;;
          esac
        done
  )
  if [ "${#py_files[@]}" -gt 0 ]; then
    bandit -ll -q "${py_files[@]}"
    echo "bandit: ${#py_files[@]} files clean (0 medium/high)"
  else
    echo "bandit: no Python files found"
  fi

  echo "=== 4. shellcheck -S warning (shell scripts) ==="
  mapfile -t sh_files < <(
    find tablet-rootfs/usr/local/bin scripts -maxdepth 2 -type f 2>/dev/null \
      | while read -r f; do
          head -n1 "$f" 2>/dev/null | grep -qE '^#!.*(ba)?sh' && echo "$f" || true
        done
  )
  if [ "${#sh_files[@]}" -gt 0 ]; then
    shellcheck -S warning "${sh_files[@]}"
    echo "shellcheck: ${#sh_files[@]} files clean (0 warnings)"
  else
    echo "shellcheck: no shell scripts found"
  fi

  echo "SECURITY_SCAN_OK"
}

if command -v gitleaks >/dev/null 2>&1 && command -v bandit >/dev/null 2>&1 && command -v shellcheck >/dev/null 2>&1; then
  run_scan
elif command -v nix-shell >/dev/null 2>&1; then
  export ROOT
  exec nix-shell -p gitleaks python3Packages.bandit shellcheck --run "bash '$0'"
else
  echo "ERROR: install gitleaks, bandit, and shellcheck (or run on NixOS with nix-shell)" >&2
  exit 1
fi
