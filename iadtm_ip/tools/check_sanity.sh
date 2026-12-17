#!/usr/bin/env bash
# Author: Kyle D. Gilsdorf
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$repo_root"

fail=0

echo "[sanity] Checking executable shell scripts in iadtm_ip root/tools"
mapfile -t scripts < <(find iadtm_ip -maxdepth 2 -type f -name '*.sh' | sort)
for s in "${scripts[@]}"; do
    if [[ ! -x "$s" ]]; then
        echo "[FAIL] Script is not executable: $s"
        fail=1
    fi
done

echo "[sanity] Checking LF line endings in critical scripts and workflows"
mapfile -t lf_targets < <(
    {
        find iadtm_ip -maxdepth 2 -type f -name '*.sh';
        find .github/workflows -maxdepth 1 -type f -name '*.yml' 2>/dev/null || true;
        echo "iadtm_ip/Makefile";
    } | awk 'NF' | sort -u
)
for f in "${lf_targets[@]}"; do
    [[ -f "$f" ]] || continue
    if grep -qU $'\r' "$f"; then
        echo "[FAIL] CRLF detected: $f"
        fail=1
    fi
done

echo "[sanity] Checking for new empty source files in iadtm_ip/units"
allowlist="iadtm_ip/tools/known_empty_sources.txt"
if [[ ! -f "$allowlist" ]]; then
    echo "[FAIL] Missing allowlist: $allowlist"
    fail=1
else
    mapfile -t empty_sources < <(
        find iadtm_ip/units -type f \
            \( -name '*.sv' -o -name '*.svh' -o -name '*.v' -o -name '*.vh' \
               -o -name '*.c' -o -name '*.h' -o -name '*.py' \) \
            -size 0 | sed 's#^iadtm_ip/##' | sort
    )

    mapfile -t allowed_empty < <(
        sed -e '/^[[:space:]]*#/d' -e '/^[[:space:]]*$/d' "$allowlist" | sort
    )

    for f in "${empty_sources[@]}"; do
        if ! printf '%s\n' "${allowed_empty[@]}" | grep -Fxq "$f"; then
            echo "[FAIL] New empty source file not allowlisted: iadtm_ip/$f"
            fail=1
        fi
    done

    for f in "${allowed_empty[@]}"; do
        if ! printf '%s\n' "${empty_sources[@]}" | grep -Fxq "$f"; then
            echo "[FAIL] Stale empty-source allowlist entry: iadtm_ip/$f"
            fail=1
        fi
    done
fi

echo "[sanity] Checking unit contract policy"
bash iadtm_ip/tools/check_unit_contract.sh || fail=1

echo "[sanity] Checking repository-local Markdown links"
python3 iadtm_ip/tools/check_markdown_links.py || fail=1

echo "[sanity] Checking APB Verilator lint gate"
bash iadtm_ip/tools/check_apb_verilator_lint.sh || fail=1

if [[ "$fail" -ne 0 ]]; then
    echo "[sanity] FAILED"
    exit 1
fi

echo "[sanity] PASSED"
