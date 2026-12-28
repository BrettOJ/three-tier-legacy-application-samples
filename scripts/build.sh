#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
stack=${1:-}
tier=${2:-both}
case "$stack" in dotnet|java|python) ;; *) echo "Usage: $0 dotnet|java|python [web|app]" >&2; exit 2 ;; esac
case "$tier" in web|app) tiers=("$tier") ;; both) tiers=(app web) ;; *) exit 2 ;; esac

for tier in "${tiers[@]}"; do
  (
    cd "$stack/$tier"
    case "$stack" in
      dotnet) dotnet publish -c Release --no-self-contained /p:UseAppHost=false -o bin/published ;;
      java) mvn --batch-mode --no-transfer-progress clean verify ;;
      python)
        python3 -m venv .venv
        .venv/bin/python -m pip install --disable-pip-version-check -r requirements.txt
        .venv/bin/python -m pip check
        ;;
    esac
  )
done
