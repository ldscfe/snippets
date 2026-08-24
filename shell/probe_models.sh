#!/usr/bin/env bash
HELP='==============================================================================
Script Name: probe_models.sh
Description: Auto-discover and test connectivity of non-skipped LLM backends.
Author:      Adam Lee (ldscfe@gmail.com)
Date:        2026-08-24
Version:     1.2.0
Compatibility: macOS (BSD), Linux (GNU)

Usage:
    probe_models.sh [8082]
    probe_models.sh -h | --help

Features:
    1. Auto Discovery : Fetches model list from local router/gateway.
    2. Smart Filtering: Blacklists small models (<70B), embedding, vision,
                        safety guard, translation, and infrastructure tags.
    3. Quick Check    : Fires an Anthropic-spec (v1/messages) "hi" ping to
                        each matched model and reports latency (bc).

Requirements:
    - jq (JSON processing)
=============================================================================='
set -euo pipefail

# --- Colors Dynamic Loading ---
LIB="$HOME/bin/common.sh"; [ -f "$LIB" ] && source "$LIB"

# --- Argument Parsing ---
PORT=8082
API_KEY="ldscf"

if [[ "$#" -gt 0 ]]; then

    # --- Help Interception ---
    if [[ "$1" == "-h" || "$1" == "--help" ]]; then
        echo -e "${YELLOW}$HELP${NC}"
        exit 0
    fi
    
    # $1 (1-65535)
    if [[ "$1" =~ ^[0-9]+$ ]] && [ "$1" -ge 1 ] && [ "$1" -le 65535 ]; then
        PORT="$1"
    fi
fi

if [[ "$#" -gt 1 ]]; then
    API_KEY=$2
fi

# --- Configuration ---
API_HOST="http://127.0.0.1:${PORT}"
MODEL_ENDPOINT="/v1/models"
CHAT_ENDPOINT="/v1/messages"

# =========================
# Skip rules
# =========================
SKIP_PATTERNS=(
    "1b" "2b" "3b" "4b" "7b" "8b" "15b" "36b" "70b"
    "dbrx" "yi-large" "jamba" "phi" "mistral"
    "embed" "embedding" "bge" "clip" "nvclip"
    "vision" "kosmos" "deplot" "diffusiongemma" "vila"
    "guard" "safety" "content-safety" "topic-control"
    "translate" "riva" "parse" "detector" "reward"
    "test" "debug"
    "claude"
)

should_skip_model() {
    local n
    n="$(echo "$1" | tr '[:upper:]' '[:lower:]')"
    for p in "${SKIP_PATTERNS[@]}"; do
        [[ "$n" == *"$p"* ]] && return 0
    done
    return 1
}

# =========================
# Fetch models
# =========================
fetch_models() {
    curl -fsS --max-time 10 \
        -H "Authorization: Bearer $API_KEY" \
        "$API_HOST$MODEL_ENDPOINT"
}

list_models() {
    jq -r '.data[].id' | while read -r m; do
        if [[ -n "$m" ]]; then
            # Fix previous short-circuit bug by using a strict negated if structure
            if ! should_skip_model "$m"; then
                echo "$m"
            fi
        fi
    done
}

# =========================
# SAFE STREAM CHECK
# =========================
is_success_response() {
    local body="$1"
    # 1. JSON mode success
    if echo "$body" | jq -e . >/dev/null 2>&1; then
        echo "$body" | jq -e '
            (.content and (.content|length>0))
            or (.choices and (.choices|length>0))
            or (.output? != null)
        ' >/dev/null 2>&1 && return 0
    fi
    # 2. streaming mode success (ONLY check stop signal)
    echo "$body" | grep -q "message_stop" && return 0
    return 1
}

# =========================
# TEST MODEL (FIXED LOGIC)
# =========================
test_model() {
    local model="$1"
    local tmp http start end latency body
    tmp="$(mktemp)"
    
    # Cross-platform compatibility for high-precision timestamps (prevents macOS %N errors from causing circuit break)
    if date +%s%N 2>/dev/null | grep -qv "%N"; then
        start="$(date +%s%N)"
    else
        start="$(date +%s)000000000" # Downgrade to seconds and pad trailing zeros
    fi

    http=$(curl -sS --max-time 30 \
        -o "$tmp" \
        -w "%{http_code}" \
        -N \
        -X POST "$API_HOST$CHAT_ENDPOINT" \
        -H "Content-Type: application/json" \
        -H "Authorization: Bearer $API_KEY" \
        -H "anthropic-version: 2023-06-01" \
        -d "{
            \"model\": \"$model\",
            \"messages\": [{\"role\": \"user\", \"content\": \"hi\"}],
            \"max_tokens\": 10,
            \"stream\": true
        }") || http="000"

    if date +%s%N 2>/dev/null | grep -qv "%N"; then
        end="$(date +%s%N)"
    else
        end="$(date +%s)000000000"
    fi

    # Convert nanosecond difference to integer ms
    latency=$(( (end - start) / 1000000 ))
    [[ "$latency" -lt 0 ]] && latency=0

    body="$(cat "$tmp")"
    rm -f "$tmp"

    # =========================
    # FINAL DECISION LOGIC (Inject color output)
    # =========================
    if [[ "$http" == "200" ]] && is_success_response "$body"; then
        printf "${GREEN}[OK ]${NC} %-60s ${YELLOW}%4dms${NC}\n" "$model" "$latency"
    else
        printf "${RED}[FAIL]${NC} %-60s ${YELLOW}%4dms${NC}\n" "$model" "$latency"
        # Parse and print the first line error snapshot on failure
        local err_snap
        err_snap=$(echo "$body" | tr -d '\n' | cut -c 1-80)
        echo -e "    ${DARK_GRAY}-> HTTP $http | Resp: ${err_snap}...${NC}"
    fi
}

# =========================
# MAIN
# =========================
echo -e "${BLUE}[INFO] fetching models...${NC}"
if ! MODEL_JSON="$(fetch_models)"; then
    echo -e "${RED}[ERROR] Failed to fetch models from API router.${NC}"
    exit 1
fi

echo -e "${BLUE}[INFO] filtering models...${NC}"
MODELS="$(echo "$MODEL_JSON" | list_models)"

# Handle cases where the filtering result is empty
if [[ -z "${MODELS//[[:space:]]/}" ]]; then
    echo -e "${YELLOW}[WARNING] No models left after applying SKIP_PATTERNS.${NC}"
    exit 0
fi

COUNT="$(echo "$MODELS" | wc -l | tr -d ' ')"
echo -e "${GREEN}[INFO] filtered models: $COUNT${NC}"

# =========================
# explicit confirmation step
# =========================
echo ""
echo -e "${YELLOW}Available Models to Test:${NC}"
echo -e "${DARK_GRAY}------------------------------------------------------------${NC}"
echo "$MODELS" | sed 's/^/  /'
echo -e "${DARK_GRAY}------------------------------------------------------------${NC}"
echo ""

read -p "[CONFIRM] run connectivity tests? (Y/n): " ans
if [[ "$ans" != "Y" && "$ans" != "y" && -n "$ans" ]]; then
    echo -e "${YELLOW}aborted.${NC}"
    exit 0
fi

echo -e "${BLUE}[INFO] running tests...${NC}"
echo -e "${DARK_GRAY}------------------------------------------------------------${NC}"

# Use process substitution to prevent the while loop from losing context in a subshell
while read -r m; do
    [[ -z "$m" ]] && continue
    test_model "$m"
done <<< "$MODELS"

echo -e "${DARK_GRAY}------------------------------------------------------------${NC}"
echo -e "${GREEN}[INFO] done${NC}"
