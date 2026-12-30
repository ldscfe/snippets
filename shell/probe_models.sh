#!/usr/bin/env bash
# --------------------------------------------------------------------------
# Model Probe & Connectivity Tester
# --------------------------------------------------------------------------
set -euo pipefail

HELP="$(cat <<'HELP_EOF'
==============================================================================
Script Name: probe_models.sh
Description: Auto-discover, connectivity-test and capability-probe LLM backends.
Author:      Adam Lee (ldscfe@gmail.com)
Date:        2026-08-24
Version:     1.7.0
Compatibility: macOS (BSD bash 3.2+), Linux (GNU)

Usage:
    probe_models.sh [PORT] [API_KEY] [OPTIONS]

Options:
    -p, --param KEY=VALUE   注入请求参数，可重复；支持点号嵌套 (thinking.budget_tokens=2048)
                            值自动识别类型：数字 / true|false / null / [..] / {..} / 字符串
    -j, --json JSON         直接合并一段 JSON 对象到请求体（可重复，后写覆盖先写）
        --params-file FILE  从文件读取 JSON 对象并合并
    -m, --max-tokens N      max_tokens（默认 32；推理模型建议 128+）
    -t, --temperature X     等价于 -p temperature=X
        --prompt TEXT       探测用的用户消息（默认 "hi"）
        --model REGEX       只测匹配的模型名（作用于剥前缀之前的原始 id））
        --strip-regex REGEX 发送前从模型 id 剥掉的前缀（默认 ^anthropic/[^/]+/）
        --no-strip          不剥离任何前缀（覆盖默认与 --strip-regex）
    -H, --header K:V        追加请求头（可重复）
        --host HOST         服务端主机（默认 127.0.0.1，可改用 localhost）
        --base-url URL      直接指定服务源站（不带 /v1），如 https://integrate.api.nvidia.com
        --api MODE          接口协议：openai (默认) 或 anthropic
        --endpoint PATH     直接指定对话接口路径，覆盖 --api
        --no-auth-header    不发送 Authorization 头
        --timeout N         curl 超时秒数（默认 30）
        --no-stream         关闭流式，改用普通 JSON 请求
        --caps              逐项探测每个模型支持的参数（并打印汇总矩阵）
        --caps-params LIST  只探测指定参数，逗号分隔（默认全部）
        --caps-tokens N     探测请求的 max_tokens（默认 8）
        --caps-timeout N    单项探测超时秒数（默认 25
    -y, --yes               跳过确认
        --dry-run           只打印将要发送的请求体，不发起请求
    -h, --help              显示帮助

Result legend:
    OK       gateway accepted the field (not a guarantee it takes effect)
    IGNORED  accepted, but the verifiable effect was not observed
    REJECT   rejected with 4xx (reason shown)
    !        timeout / other HTTP error

Examples:
  # 1. 连通性测试：用默认前缀剥离（^anthropic/[^/]+/），只发 max_tokens=32
  probe_models.sh 18081

  # 2. 同样测试，但推理模型需要更大预算，否则 32 token 全花在 thinking 上
  probe_models.sh 18081 -m 128

  # 3. API key 从环境变量取（不写第二个位置参数）
  API_KEY=ldscf probe_models.sh 18081
  export API_KEY=ldscf && probe_models.sh 18081

  # 4. 不剥任何前缀，原样发送完整模型 id（如 anthropic/nvidia_nim/z-ai/glm-5.3-flash）
  probe_models.sh 18081 --no-strip --model 'glm-5.3-flash'

  # 5. 自定义剥离规则：去掉所有路径，只留最后一段
  probe_models.sh 18081 --strip-regex '^.*/' --model 'glm-5.3-flash'

  # 6. 只测匹配的模型：正则作用于剥前缀之前的原始 id，可匹配多个
  probe_models.sh 18081 --model 'glm|kimi|nemotron-3-ultra'

  # 7. 只做 dry-run：打印每个模型将要发送的完整请求体，不发请求、不花钱
  probe_models.sh 18081 --model 'glm-5.3-flash' --dry-run

  # 8. 能力探测：默认 17 项全测，逐个模型打印 OK/IGNORED/REJECT/ERROR + 汇总矩阵
  probe_models.sh 18081 --caps --model 'glm-5.3-flash' -y

  # 9. 只探测关心的几项，减少请求数和耗时
  probe_models.sh 18081 --caps --caps-params top_k,reasoning_effort,tools -y

  # 10. 只探测思考开关，并验证它真的生效（看 reasoning_content 是否出现/消失）
  probe_models.sh 18081 --caps \
      --caps-params chat_template_kwargs_on,chat_template_kwargs_off \
      --caps-timeout 60 --model 'glm-5.3-flash' -y

  # 11. 放宽单项探测的超时和 token 预算（慢模型 / 推理模型）
  probe_models.sh 18081 --caps --caps-timeout 90 --caps-tokens 512 --model 'kimi' -y

  # 12. 注入请求参数：-p 支持点号嵌套，值自动识别类型（数字/bool/null/数组/对象/字符串）
  probe_models.sh 18081 -p temperature=0.2 -p top_p=0.9 -p seed=42 -m 64
  probe_models.sh 18081 -p chat_template_kwargs.enable_thinking=false -m 64
  probe_models.sh 18081 -p 'stop=["\n","END"]' -p max_completion_tokens=16

  # 13. 直接合并一整段 JSON（-j 可重复，后写覆盖先写；--params-file 从文件读）
  probe_models.sh 18081 -j '{"temperature":0.7,"top_k":40}' --model 'glm' -y
  probe_models.sh 18081 --params-file extra.json --model 'glm' -y

  # 14. 换提示词、关闭流式、调超时
  probe_models.sh 18081 --prompt 'reply with the single word ok' --no-stream --timeout 60

  # 15. 直连 NVIDIA 官方 API：--base-url 传不带 /v1 的源站，端口可随便填
  probe_models.sh 0 "$NVIDIA_API_KEY" \
      --base-url https://integrate.api.nvidia.com \
      --model 'nemotron-3-ultra' --caps \
      --caps-params chat_template_kwargs_on,chat_template_kwargs_off -y

  # 16. 直连 NVIDIA 跑全量能力探测（列表里会带很多小模型，用 --model 收窄）
  probe_models.sh 0 "$NVIDIA_API_KEY" \
      --base-url https://integrate.api.nvidia.com \
      --model 'nemotron-3-ultra|glm-5.3-flash' --caps -y

  # 17. Anthropic 协议接口（/v1/messages），探测项会换成 Anthropic 那一套
  probe_models.sh 8082 --api anthropic --host localhost --caps -y

  # 18. 直接指定对话端点，绕过 --api 推断
  probe_models.sh 18081 --endpoint /v1/chat/completions --model 'glm' -y

  # 19. 自定义请求头 / 完全不带鉴权头（本地无鉴权网关）
  probe_models.sh 18081 -H 'X-Trace-Id: probe-1' --model 'glm' -y
  probe_models.sh 18081 --no-auth-header --model 'glm' -y

  # 20. 跳过交互确认（脚本/CI 里用）
  probe_models.sh 18081 --caps --model 'glm' -y
==============================================================================
HELP_EOF
)"

# --- Colors ---
LIB="$HOME/bin/common.sh"; [ -f "$LIB" ] && source "$LIB"
: "${GREEN:=}"; : "${RED:=}"; : "${YELLOW:=}"; : "${BLUE:=}"; : "${NC:=}"; : "${DARK_GRAY:=}"

# --- Defaults ---
HOST="127.0.0.1"
PORT=8082
API_KEY="${API_KEY:-}"
BASE_URL=""
PROMPT="hi"
MAX_TOKENS=32
TIMEOUT=30
STREAM=true
MODEL_FILTER=""
STRIP_REGEX=""
ASSUME_YES=false
DRY_RUN=false
SEND_AUTH=true
API_MODE="openai"
CHAT_ENDPOINT=""
CAPS=false
CAPS_PARAMS=""
CAPS_TOKENS=8
CAPS_TIMEOUT=25
PARAMS=()
JSON_FRAGS=()
EXTRA_HEADERS=()
POSITIONAL=()
STRIP_REGEX="^anthropic/[^/]+/"
STRIP_REGEX_SET=false

# --- Argument Parsing ---
while [[ "$#" -gt 0 ]]; do
    case "$1" in
        -h|--help)          echo -e "${YELLOW}$HELP${NC}"; exit 0 ;;
        -p|--param)         PARAMS+=("$2"); shift 2 ;;
        -j|--json)          JSON_FRAGS+=("$2"); shift 2 ;;
        --params-file)      JSON_FRAGS+=("$(cat "$2")"); shift 2 ;;
        -m|--max-tokens)    MAX_TOKENS="$2"; shift 2 ;;
        -t|--temperature)   PARAMS+=("temperature=$2"); shift 2 ;;
        --prompt)           PROMPT="$2"; shift 2 ;;
        --model)            MODEL_FILTER="$2"; shift 2 ;;
        --strip-regex)      STRIP_REGEX="$2"; STRIP_REGEX_SET=true; shift 2 ;;
        --no-strip)         STRIP_REGEX=""; STRIP_REGEX_SET=true; shift ;;
        -H|--header)        EXTRA_HEADERS+=("$2"); shift 2 ;;
        --host)             HOST="$2"; shift 2 ;;
        --base-url)         BASE_URL="$2"; shift 2 ;;
        --api)              API_MODE="$2"; shift 2 ;;
        --endpoint)         CHAT_ENDPOINT="$2"; shift 2 ;;
        --no-auth-header)   SEND_AUTH=false; shift ;;
        --timeout)          TIMEOUT="$2"; shift 2 ;;
        --no-stream)        STREAM=false; shift ;;
        --caps)             CAPS=true; shift ;;
        --caps-params)      CAPS_PARAMS="$2"; shift 2 ;;
        --caps-tokens)      CAPS_TOKENS="$2"; shift 2 ;;
        --caps-timeout)     CAPS_TIMEOUT="$2"; shift 2 ;;
        -y|--yes)           ASSUME_YES=true; shift ;;
        --dry-run)          DRY_RUN=true; shift ;;
        --)                 shift; while [[ "$#" -gt 0 ]]; do POSITIONAL+=("$1"); shift; done ;;
        -*)                 echo -e "${RED}[ERROR] unknown option: $1${NC}"; exit 2 ;;
        *)                  POSITIONAL+=("$1"); shift ;;
    esac
done

if [[ "${#POSITIONAL[@]}" -gt 0 ]]; then
    if [[ "${POSITIONAL[0]}" =~ ^[0-9]+$ ]] && [ "${POSITIONAL[0]}" -ge 1 ] && [ "${POSITIONAL[0]}" -le 65535 ]; then
        PORT="${POSITIONAL[0]}"
    else
        echo -e "${RED}[ERROR] invalid port: ${POSITIONAL[0]}${NC}"; exit 2
    fi
fi
[[ "${#POSITIONAL[@]}" -gt 1 ]] && API_KEY="${POSITIONAL[1]}"

for v in MAX_TOKENS TIMEOUT CAPS_TOKENS CAPS_TIMEOUT; do
    if ! [[ "${!v}" =~ ^[0-9]+$ ]]; then
        echo -e "${RED}[ERROR] $v must be an integer.${NC}"; exit 2
    fi
done

case "$API_MODE" in
    openai)    [[ -z "$CHAT_ENDPOINT" ]] && CHAT_ENDPOINT="/v1/chat/completions" ;;
    anthropic) [[ -z "$CHAT_ENDPOINT" ]] && CHAT_ENDPOINT="/v1/messages" ;;
    *)         echo -e "${RED}[ERROR] --api must be openai or anthropic.${NC}"; exit 2 ;;
esac

# --- Configuration ---
API_HOST="http://${HOST}:${PORT}"
[[ -n "$BASE_URL" ]] && API_HOST="${BASE_URL%/}"
MODEL_ENDPOINT="/v1/models"

# =========================
# Skip rules
# =========================
SKIP_PATTERNS=(
    "1b" "2b"
    "agnes" "fastino" "inkling"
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
# Parameter handling
# =========================
json_value() {
    local v="$1"
    if [[ "$v" =~ ^-?[0-9]+$ ]] || [[ "$v" =~ ^-?[0-9]*\.[0-9]+$ ]]; then
        printf '%s' "$v"
    elif [[ "$v" == "true" || "$v" == "false" || "$v" == "null" ]]; then
        printf '%s' "$v"
    elif [[ "$v" == \[*\] || "$v" == \{*\} ]]; then
        printf '%s' "$v"
    else
        jq -Rn --arg s "$v" '$s'
    fi
}

build_extra_json() {
    local extra='{}' frag key val pair j
    for pair in ${PARAMS[@]+"${PARAMS[@]}"}; do
        key="${pair%%=*}"
        val="${pair#*=}"
        if [[ -z "$key" || "$key" == "$pair" ]]; then
            echo -e "${RED}[ERROR] bad --param (expected KEY=VALUE): $pair${NC}" >&2
            exit 2
        fi
        frag="$(jq -n --argjson v "$(json_value "$val")" --arg p "$key" \
                     'setpath($p|split("."); $v)')"
        extra="$(jq -c -n --argjson a "$extra" --argjson b "$frag" '$a * $b')"
    done
    for j in ${JSON_FRAGS[@]+"${JSON_FRAGS[@]}"}; do
        if ! echo "$j" | jq -e 'type == "object"' >/dev/null 2>&1; then
            echo -e "${RED}[ERROR] --json / --params-file must be a JSON object.${NC}" >&2
            exit 2
        fi
        extra="$(jq -c -n --argjson a "$extra" --argjson b "$j" '$a * $b')"
    done
    printf '%s' "$extra"
}

EXTRA_JSON="$(build_extra_json)"

build_body() {
    local model="$1"
    jq -c -n \
        --arg model "$model" \
        --arg prompt "$PROMPT" \
        --argjson max "$MAX_TOKENS" \
        --argjson stream "$STREAM" \
        --argjson extra "$EXTRA_JSON" \
        '{model:$model,
          messages:[{role:"user", content:$prompt}],
          max_tokens:$max,
          stream:$stream} * $extra'
}

build_probe_body() {
    local model="$1" frag="$2"
    jq -c -n --arg model "$model" --argjson max "$CAPS_TOKENS" --argjson frag "$frag" '
        ({model:$model, messages:[{role:"user",content:"hi"}], max_tokens:$max, stream:false} * $frag)
        | with_entries(select(.value != null))
    '
}

# =========================
# Fetch models
# =========================
fetch_models() {
    local -a args=(-fsS --max-time 10)
    [[ "$SEND_AUTH" == true ]] && args+=(-H "Authorization: Bearer $API_KEY")
    curl "${args[@]}" "$API_HOST$MODEL_ENDPOINT"
}

list_models() {
    jq -r '.data[].id' | while read -r m; do
        [[ -z "$m" ]] && continue
        ! should_skip_model "$m" || continue
        if [[ -n "$MODEL_FILTER" ]] && ! echo "$m" | grep -Eq -- "$MODEL_FILTER"; then
            continue
        fi
        if [[ -n "$STRIP_REGEX" ]]; then
            m="$(echo "$m" | sed -E "s|${STRIP_REGEX}||")"
        fi
        [[ -z "$m" ]] && continue
        echo "$m"
    done | awk '!seen[$0]++'
}

# =========================
# High-resolution clock
# =========================
now_ns() {
    local t
    t="$(date +%s%N 2>/dev/null || true)"
    if [[ "$t" =~ ^[0-9]+$ ]]; then
        printf '%s' "$t"
    elif command -v perl >/dev/null 2>&1; then
        perl -MTime::HiRes=time -e 'printf "%d", time()*1e9'
    elif command -v python3 >/dev/null 2>&1; then
        python3 -c 'import time;print(int(time.time()*1e9))'
    else
        printf '%s' "$(( $(date +%s) * 1000000000 ))"
    fi
}

# =========================
# SAFE RESPONSE CHECK
# =========================
is_success_response() {
    local body="$1"
    if echo "$body" | jq -e . >/dev/null 2>&1; then
        echo "$body" | jq -e '
            (.content and (.content|length>0))
            or (.choices and (.choices|length>0))
            or (.output? != null)
        ' >/dev/null 2>&1 && return 0
    fi
    echo "$body" | grep -q "message_stop" && return 0
    echo "$body" | grep -q '"choices"' && return 0
    echo "$body" | grep -q '^data: \[DONE\]' && return 0
    return 1
}

# =========================
# Shared curl invoker
# =========================
post_json() {
    local url="$1" payload="$2" outvar="$3" httpvar="$4" mt="${5:-$TIMEOUT}"
    local tmp code h
    tmp="$(mktemp)"
    local -a args=(
        -sS --max-time "$mt" -o "$tmp" -w "%{http_code}"
        -X POST "$url"
        -H "Content-Type: application/json"
        -d "$payload"
    )
    [[ "$API_MODE" == "anthropic" ]] && args+=(-H "anthropic-version: 2023-06-01")
    [[ "$SEND_AUTH" == true ]] && args+=(-H "Authorization: Bearer $API_KEY")
    for h in ${EXTRA_HEADERS[@]+"${EXTRA_HEADERS[@]}"}; do args+=(-H "$h"); done
    code=$(curl "${args[@]}") || code="000"
    printf -v "$outvar" '%s' "$(cat "$tmp")"
    printf -v "$httpvar" '%s' "$code"
    rm -f "$tmp"
}

# =========================
# TEST MODEL (connectivity)
# =========================
OK_COUNT=0
FAIL_COUNT=0
FAILED_LIST=""

test_model() {
    local model="$1"
    local payload body http start end latency
    payload="$(build_body "$model")"

    if [[ "$DRY_RUN" == true ]]; then
        echo -e "${BLUE}[DRY ]${NC} $model"
        echo "$payload" | jq .
        return 0
    fi

    start="$(now_ns)"
    post_json "$API_HOST$CHAT_ENDPOINT" "$payload" body http "$TIMEOUT"
    end="$(now_ns)"

    latency=$(( (end - start) / 1000000 ))
    [[ "$latency" -lt 0 ]] && latency=0

    if [[ "$http" == "200" ]] && is_success_response "$body"; then
        printf "${GREEN}[OK ]${NC} %-60s ${YELLOW}%4dms${NC}\n" "$model" "$latency"
        OK_COUNT=$((OK_COUNT + 1))
    else
        printf "${RED}[FAIL]${NC} %-60s ${YELLOW}%4dms${NC}\n" "$model" "$latency"
        local err_snap
        err_snap=$(echo "$body" | tr -d '\n' | cut -c 1-80)
        echo -e "    ${DARK_GRAY}-> HTTP $http | Resp: ${err_snap}...${NC}"
        FAIL_COUNT=$((FAIL_COUNT + 1))
        FAILED_LIST="${FAILED_LIST}${model}
"
    fi
}

# =========================
# CAPABILITY PROBES
# Format per line: name@json-fragment@check
# =========================
default_probes() {
    if [[ "$API_MODE" == "anthropic" ]]; then
        cat <<'PROBES_EOF'
temperature@{"temperature":0.2}@
top_p@{"top_p":0.9}@
top_k@{"top_k":40}@
stop_sequences@{"stop_sequences":["\n"]}@
metadata@{"metadata":{"user_id":"probe"}}@
system@{"system":"You are a connectivity test."}@
tools@{"tools":[{"name":"ping","description":"ping","input_schema":{"type":"object","properties":{}}}],"tool_choice":{"type":"auto"}}@
thinking@{"thinking":{"type":"enabled","budget_tokens":1024},"max_tokens":1200}@
PROBES_EOF
    else
        cat <<'PROBES_EOF'
temperature@{"temperature":0.2}@
top_p@{"top_p":0.9}@
top_k@{"top_k":40}@
presence_penalty@{"presence_penalty":0.1}@
frequency_penalty@{"frequency_penalty":0.1}@
stop@{"stop":["\n"]}@
seed@{"seed":42}@
logprobs@{"logprobs":true,"top_logprobs":1}@.choices[0].logprobs != null
n@{"n":2}@(.choices|length) >= 2
response_format@{"response_format":{"type":"json_object"}}@
max_completion_tokens@{"max_completion_tokens":16,"max_tokens":null}@
reasoning_effort@{"reasoning_effort":"low"}@
chat_template_kwargs_on@{"chat_template_kwargs":{"enable_thinking":true},"max_tokens":256}@((.choices[0].message.reasoning_content // .choices[0].message.reasoning // "") | length) > 0
chat_template_kwargs_off@{"chat_template_kwargs":{"enable_thinking":false},"max_tokens":256}@((.choices[0].message.reasoning_content // .choices[0].message.reasoning // "") | length) == 0
tools@{"tools":[{"type":"function","function":{"name":"ping","description":"ping","parameters":{"type":"object","properties":{}}}}],"tool_choice":"auto"}@
stream_options@{"stream":true,"stream_options":{"include_usage":true}}@grep:"usage"
vision@{"messages":[{"role":"user","content":[{"type":"text","text":"describe"},{"type":"image_url","image_url":{"url":"data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="}}]}]}@
PROBES_EOF
    fi
}

filter_probes() {
    default_probes | while IFS='@' read -r name frag check; do
        [[ -z "$name" ]] && continue
        if [[ -n "$CAPS_PARAMS" ]] && ! echo ",${CAPS_PARAMS}," | grep -q ",${name},"; then
            continue
        fi
        printf '%s@%s@%s\n' "$name" "$frag" "$check"
    done
}

# =========================
# DECLARED CAPABILITIES (quiet)
# =========================
DECLARED_CAPS_FILE=""

collect_declared() {
    local meta='["id","object","created","owned_by","created_at","display_name","type","root","parent"]'
    local info

    DECLARED_CAPS_FILE="$(mktemp)"

    echo "$MODEL_JSON" | jq -r --argjson meta "$meta" '
        .data[]
        | (with_entries(select(.key as $k | ($meta | index($k)) | not))) as $extra
        | select(($extra | length) > 0)
        | "\(.id)\t" + ($extra | tojson)' >> "$DECLARED_CAPS_FILE"

    local -a hargs=(-fsS --max-time 5)
    [[ "$SEND_AUTH" == true ]] && hargs+=(-H "Authorization: Bearer $API_KEY")
    info="$(curl "${hargs[@]}" "$API_HOST/model/info" 2>/dev/null || true)"

    if [[ -n "$info" ]] && echo "$info" | jq -e '.data' >/dev/null 2>&1; then
        echo "$info" | jq -r '
            .data[]
            | (.model_name // .model_info.id // "?") as $m
            | ((.model_info // {}) + .)
            | to_entries
            | map(select(.key | test("^supports_|^max_(input|output|tokens)|^max_model_len$|^mode$")))
            | if length > 0 then "\($m)\t" + (map("\(.key)=\(.value)") | join(", ")) else empty end' \
            >> "$DECLARED_CAPS_FILE"
    fi
}

# =========================
# CAPABILITY PROBE
# =========================
caps_probe_one() {
    local model="$1" name="$2" frag="$3" check="$4"
    local payload body http status detail col

    payload="$(build_probe_body "$model" "$frag")"

    if [[ "$DRY_RUN" == true ]]; then
        echo -e "${BLUE}[DRY ]${NC} $model / $name"
        echo "$payload" | jq .
        return 0
    fi

    body=""; http=""
    post_json "$API_HOST$CHAT_ENDPOINT" "$payload" body http "$CAPS_TIMEOUT"

    if [[ "$http" == "000" ]]; then
        status="ERROR"; detail="timeout / no response (${CAPS_TIMEOUT}s)"
    elif [[ "$http" == "200" ]]; then
        if [[ -z "$check" ]]; then
            status="OK"; detail="accepted"
        elif [[ "$check" == grep:* ]]; then
            if printf '%s' "$body" | grep -q -- "${check#grep:}"; then
                status="OK"; detail="verified"
            else
                status="IGNORED"; detail="accepted, effect not seen"
            fi
        else
            if printf '%s' "$body" | jq -e "$check" >/dev/null 2>&1; then
                status="OK"; detail="verified"
            else
                status="IGNORED"; detail="accepted, effect not seen"
            fi
        fi
    elif [[ "$http" == "400" || "$http" == "422" || "$http" == "404" || "$http" == "501" ]]; then
        status="REJECT"
        detail="$(printf '%s' "$body" | jq -r '.error.message // .error // .detail // .message // empty' 2>/dev/null | tr -d '\n' | cut -c 1-70)"
        [[ -z "$detail" ]] && detail="$(printf '%s' "$body" | tr -d '\n' | cut -c 1-70)"
    else
        status="ERROR"
        detail="HTTP $http $(printf '%s' "$body" | tr -d '\n' | cut -c 1-50)"
    fi

    case "$status" in
        OK)      col="$GREEN" ;;
        IGNORED) col="$YELLOW" ;;
        *)       col="$RED" ;;
    esac
    printf "  %-24s ${col}%-8s${NC} %s\n" "$name" "$status" "$detail"

    printf '%s\t%s\t%s\t%s\n' "$model" "$name" "$status" "$detail" >> "$CAPS_RESULT_FILE"
}

caps_matrix() {
    echo ""
    echo -e "${BLUE}[INFO] summary matrix  (+ accepted, ? ignored, - rejected, ! error/timeout)${NC}"
    awk -F'\t' '
    {
        if (!($1 in mseen)) { mseen[$1]=1; morder[++nm]=$1 }
        if (!($2 in pseen)) { pseen[$2]=1; porder[++np]=$2 }
        sym = ($3=="OK") ? "+" : ($3=="IGNORED") ? "?" : ($3=="REJECT") ? "-" : "!"
        cell[$1 SUBSEP $2] = sym
    }
    END {
        printf "%-58s", "model"
        for (j=1;j<=np;j++) printf " %2d", j
        printf "\n"
        for (i=1;i<=nm;i++) {
            printf "%-58s", substr(morder[i],1,58)
            for (j=1;j<=np;j++) {
                k = morder[i] SUBSEP porder[j]
                printf " %2s", (k in cell ? cell[k] : ".")
            }
            printf "\n"
        }
        printf "\n"
        for (j=1;j<=np;j++) printf "  %2d = %s\n", j, porder[j]
    }' "$CAPS_RESULT_FILE"
}

# =========================
# MAIN
# =========================
echo -e "${BLUE}[INFO] target ${API_HOST}${CHAT_ENDPOINT}  api=${API_MODE} max_tokens=${MAX_TOKENS} stream=${STREAM}${NC}"
[[ -n "$STRIP_REGEX" ]] && echo -e "${BLUE}[INFO] strip-regex: ${NC}${STRIP_REGEX}"
if [[ "$EXTRA_JSON" != "{}" ]]; then
    echo -e "${BLUE}[INFO] extra params: ${NC}${EXTRA_JSON}"
fi

PROBES="$(filter_probes)"
PROBE_COUNT="$(printf '%s\n' "$PROBES" | grep -c . || true)"
if [[ "$CAPS" == true && "$PROBE_COUNT" == "0" ]]; then
    echo -e "${RED}[ERROR] no probes selected (check --caps-params).${NC}"; exit 2
fi

echo -e "${BLUE}[INFO] fetching models...${NC}"
if ! MODEL_JSON="$(fetch_models)"; then
    echo -e "${RED}[ERROR] Failed to fetch models from API router.${NC}"
    exit 1
fi

collect_declared

echo -e "${BLUE}[INFO] filtering models...${NC}"
MODELS="$(echo "$MODEL_JSON" | list_models)"

if [[ -z "${MODELS//[[:space:]]/}" ]]; then
    echo -e "${YELLOW}[WARNING] No models left after applying SKIP_PATTERNS.${NC}"
    exit 0
fi

COUNT="$(echo "$MODELS" | wc -l | tr -d ' ')"
echo -e "${GREEN}[INFO] filtered models: $COUNT${NC}"
[[ "$CAPS" == true ]] && echo -e "${BLUE}[INFO] capability probes per model: ${PROBE_COUNT}${NC}"
if [[ -s "$DECLARED_CAPS_FILE" ]]; then
    NCAPS="$(wc -l < "$DECLARED_CAPS_FILE" | tr -d ' ')"
    echo -e "${BLUE}[INFO] models declaring capability fields: ${NC}${NCAPS}${BLUE} (from /v1/models or /model/info)${NC}"
fi

echo ""
echo -e "${YELLOW}Available Models to Test:${NC}"
echo -e "${DARK_GRAY}------------------------------------------------------------${NC}"
echo "$MODELS" | sed 's/^/  /'
echo -e "${DARK_GRAY}------------------------------------------------------------${NC}"
echo ""

if [[ "$ASSUME_YES" != true && "$DRY_RUN" != true ]]; then
    ans=""
    read -r -p "[CONFIRM] run tests? (Y/n): " ans || true
    if [[ -n "${ans:-}" && "$ans" != "Y" && "$ans" != "y" ]]; then
        echo -e "${YELLOW}aborted.${NC}"
        exit 0
    fi
fi

CAPS_RESULT_FILE="$(mktemp)"
trap 'rm -f "$CAPS_RESULT_FILE" "$DECLARED_CAPS_FILE"' EXIT

if [[ "$CAPS" == true ]]; then
    echo -e "${BLUE}[INFO] probing capabilities...${NC}"
    while read -r m; do
        [[ -z "$m" ]] && continue
        echo ""
        echo -e "${YELLOW}== ${m}${NC}"
        while IFS='@' read -r name frag check; do
            [[ -z "$name" ]] && continue
            caps_probe_one "$m" "$name" "$frag" "$check"
        done <<< "$PROBES"
    done <<< "$MODELS"
    if [[ "$DRY_RUN" != true ]]; then
        caps_matrix
    fi
else
    echo -e "${BLUE}[INFO] running tests...${NC}"
    echo -e "${DARK_GRAY}------------------------------------------------------------${NC}"
    while read -r m; do
        [[ -z "$m" ]] && continue
        test_model "$m"
    done <<< "$MODELS"

    echo -e "${DARK_GRAY}------------------------------------------------------------${NC}"
    echo -e "${GREEN}[INFO] done${NC}  ok=${OK_COUNT} fail=${FAIL_COUNT}"
    if [[ -n "$FAILED_LIST" ]]; then
        echo -e "${RED}[FAILED]${NC}"
        printf '%s' "$FAILED_LIST" | sed 's/^/    /'
    fi
fi
