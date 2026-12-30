#!/usr/bin/env bash
set -euo pipefail

HELP='==============================================================================
Script Name:  ai-usage.sh
Description:  Queries and displays API usage quotas for AI platforms.
Author:       Adam Lee (ldscfe@gmail.com)
Date:         2026-11-26
Version:      1.4.0
Compatibility: macOS (BSD), Linux (GNU)

Usage:
    ./ai-usage.sh [all | zhipu | deepseek | kimi] [--json]
    ./ai-usage.sh [--all | --zhipu | --deepseek | --kimi] [--json]
    ./ai-usage.sh -h | --help

Options:
    --json, -j     Output pure JSON (disables colors and visual UI).

Supported Providers:
    - Zhipu AI (GLM)
    - DeepSeek
    - Kimi Code

Requirements:
    - curl
    - jq
    - bc

Environment Variables:
    export ZHIPU_API_KEY="your_api_key_here"
    export DEEPSEEK_API_KEY="your_api_key_here"
    export KIMI_CODE_API_KEY="your_kimi_code_api_key_here"

Optional:
    ~/bin/common.sh  (shared terminal UI library)

Examples:
    ./ai-usage.sh
    ./ai-usage.sh all
    ./ai-usage.sh kimi
    ./ai-usage.sh kimi --json
    ./ai-usage.sh all --json
=============================================================================='

#######################################
# Common Library
#######################################

LIB="$HOME/bin/common.sh"

if [[ -f "$LIB" ]]; then
    # shellcheck source=/dev/null
    source "$LIB"
fi

#######################################
# Fallback Colors and UI Functions
#######################################

if [[ -t 1 ]]; then
    : "${RED:=$'\033[0;31m'}"
    : "${GREEN:=$'\033[0;32m'}"
    : "${YELLOW:=$'\033[0;33m'}"
    : "${NC:=$'\033[0m'}"
    : "${DARK_GRAY:=$'\033[0;90m'}"
else
    : "${RED:=}"
    : "${GREEN:=}"
    : "${YELLOW:=}"
    : "${NC:=}"
    : "${DARK_GRAY:=}"
fi

if ! declare -F title >/dev/null 2>&1; then
    title()
    {
        echo
        echo "────────────────────────────────"
        echo " $1"
        echo "────────────────────────────────"
    }
fi

if ! declare -F check_dep >/dev/null 2>&1; then
    check_dep()
    {
        if ! command -v "$1" >/dev/null 2>&1; then
            echo "Error: Missing dependency: $1" >&2
            exit 1
        fi
    }
fi

if ! declare -F progress >/dev/null 2>&1; then
    progress()
    {
        local value="${1:-0}"
        local filled
        local empty
        local i

        filled=$(awk -v p="$value" 'BEGIN {
            n = int(p / 5 + 0.5)
            if (n < 0) n = 0
            if (n > 20) n = 20
            print n
        }')

        empty=$((20 - filled))

        printf "["
        for ((i = 0; i < filled; i++)); do
            printf "#"
        done
        for ((i = 0; i < empty; i++)); do
            printf "-"
        done
        printf "]"
    }
fi

#######################################
# Argument Parsing
#######################################

JSON_MODE=false
ARGS=()

for arg in "$@"; do
    case "$arg" in
        --json|-j)
            JSON_MODE=true
            ;;
        *)
            ARGS+=("$arg")
            ;;
    esac
done

RAW_ACTION="${ARGS[0]:-all}"
ACTION=$(echo "$RAW_ACTION" | tr '[:upper:]' '[:lower:]' | tr -d '-')

if [[ "$ACTION" == "h" || "$ACTION" == "help" ]]; then
    echo "$HELP"
    exit 0
fi

#######################################
# Configuration
#######################################

ZHIPU_URL="https://bigmodel.cn/api/monitor/usage/quota/limit?type=2"
ZHIPU_ORG="org-0FBB17cd96B7478383bf593a4Afb2763"
ZHIPU_PROJECT="proj_E734c3D7EE9D439da64d14e398e94260"

DEEPSEEK_URL="https://api.deepseek.com/user/balance"

KIMI_URL="https://api.kimi.com/coding/v1/usages"

#######################################
# Common HTTP Helper
#######################################

# Usage:
# http_get URL OUTPUT_FILE HEADER...
#
# Returns HTTP status code.
# Network errors return 000.

http_get()
{
    local url="$1"
    local output_file="$2"
    shift 2

    local status

    if ! status=$(curl -sS \
        --connect-timeout 10 \
        --max-time 30 \
        -o "$output_file" \
        -w '%{http_code}' \
        "$@" \
        "$url" 2>/dev/null); then
        echo "000"
        return
    fi

    echo "$status"
}

#######################################
# Execution Timestamp
#######################################

# One timestamp for the entire execution.
EXECUTION_TIME=$(date '+%Y-%m-%d %H:%M:%S')

#######################################
# JSON Output Helper
#######################################

# Add the execution timestamp to a single-provider JSON result.
# Empty data means the provider has no configured API key.

output_json()
{
    local data="$1"

    if [[ -z "$data" ]]; then
        return 0
    fi

    jq --arg timestamp "$EXECUTION_TIME" \
        '. + {timestamp: $timestamp}' <<< "$data"
}

#######################################
# Zhipu AI Engine
#######################################

get_zhipu_json()
{
    # Skip silently when API key is not configured.
    if [[ -z "${ZHIPU_API_KEY:-}" ]]; then
        return 0
    fi

    local tmp
    local code

    tmp=$(mktemp)

    code=$(http_get "$ZHIPU_URL" "$tmp" \
        -H "Authorization: ${ZHIPU_API_KEY}" \
        -H "bigmodel-organization: ${ZHIPU_ORG}" \
        -H "bigmodel-project: ${ZHIPU_PROJECT}" \
        -H "User-Agent: Mozilla/5.0" \
        -H "Accept: application/json")

    if [[ "$code" != "200" ]]; then
        rm -f "$tmp"

        jq -n --arg code "$code" '{
            provider: "zhipu",
            status: "error",
            message: "API request failed",
            http_status: $code
        }'
        return
    fi

    local result

    if ! result=$(jq '
        {
            provider: "zhipu",
            status: "active",
            plan: (.data.level // "unknown"),
            limits: [
                .data.limits[]? |
                {
                    name: (
                        if .unit == 3 then "Every 5 Hours API"
                        elif .unit == 6 then "Weekly Quota"
                        elif .unit == 5 then "MCP Monthly Quota"
                        else "Other"
                        end
                    ),
                    used_percentage: .percentage,
                    remaining_percentage: (100 - .percentage),
                    next_reset_time: (
                        if .nextResetTime then
                            (.nextResetTime / 1000 |
                             strflocaltime("%Y-%m-%d %H:%M:%S"))
                        else "N/A" end
                    )
                }
            ]
        }
    ' "$tmp" 2>/dev/null); then
        result='{"provider":"zhipu","status":"error","message":"Invalid API response"}'
    fi

    rm -f "$tmp"
    echo "$result"
}

query_zhipu()
{
    local data
    data=$(get_zhipu_json)

    # No API key: skip this provider entirely.
    if [[ -z "$data" ]]; then
        return 0
    fi

    if [[ "$JSON_MODE" == true ]]; then
        output_json "$data"
        return
    fi

    title "Zhipu AI"

    if [[ $(echo "$data" | jq -r '.status') != "active" ]]; then
        echo -e "${YELLOW}$(echo "$data" | jq -r '.message')${NC}"
        echo
        return
    fi

    local plan
    plan=$(echo "$data" | jq -r '.plan')

    echo -e "Plan: ${GREEN}${plan}${NC}"
    echo

    echo "$data" | jq -r '
        .limits[] |
        [
            .name,
            (.used_percentage | tostring),
            (.remaining_percentage | tostring),
            .next_reset_time
        ] | @tsv
    ' | while IFS=$'\t' read -r name used remaining reset
    do
        echo -e "${YELLOW}${name}${NC}"
        printf " "
        progress "$used"
        echo " ${used}%"
        echo " Remaining: ${remaining}%"
        echo " Reset: ${reset}"
        echo
    done
}

#######################################
# DeepSeek Engine
#######################################

get_deepseek_json()
{
    # Skip silently when API key is not configured.
    if [[ -z "${DEEPSEEK_API_KEY:-}" ]]; then
        return 0
    fi

    local tmp
    local code

    tmp=$(mktemp)

    code=$(http_get "$DEEPSEEK_URL" "$tmp" \
        -H "Authorization: Bearer ${DEEPSEEK_API_KEY}" \
        -H "Accept: application/json")

    if [[ "$code" != "200" ]]; then
        rm -f "$tmp"

        jq -n --arg code "$code" '{
            provider: "deepseek",
            status: "error",
            message: "API request failed",
            http_status: $code
        }'
        return
    fi

    local result

    if ! result=$(jq '
        . as $root |
        ($root.balance_infos[0] // {}) as $b |
        {
            provider: "deepseek",
            status: (
                if $root.is_available == true then "active"
                else "unavailable" end
            ),
            currency: ($b.currency // "CNY"),
            balance: {
                total: ($b.total_balance // "0" | tonumber),
                topped_up: ($b.topped_up_balance // "0" | tonumber),
                granted: ($b.granted_balance // "0" | tonumber),
                granted_ratio: (
                    if (($b.total_balance // "0" | tonumber) > 0)
                    then (
                        ($b.granted_balance // "0" | tonumber) /
                        ($b.total_balance | tonumber) * 100
                    )
                    else 0 end
                )
            }
        }
    ' "$tmp" 2>/dev/null); then
        result='{"provider":"deepseek","status":"error","message":"Invalid API response"}'
    fi

    rm -f "$tmp"
    echo "$result"
}

query_deepseek()
{
    local data
    data=$(get_deepseek_json)

    # No API key: skip this provider entirely.
    if [[ -z "$data" ]]; then
        return 0
    fi

    if [[ "$JSON_MODE" == true ]]; then
        output_json "$data"
        return
    fi

    title "DeepSeek API"

    local status
    status=$(echo "$data" | jq -r '.status')

    if [[ "$status" == "error" ]]; then
        echo -e "${YELLOW}$(echo "$data" | jq -r '.message')${NC}"
        echo
        return
    fi

    if [[ "$status" != "active" ]]; then
        echo -e "Status: ${RED}Unavailable${NC}"
        echo
        return
    fi

    local total topped granted currency percentage

    total=$(echo "$data" | jq -r '.balance.total')
    topped=$(echo "$data" | jq -r '.balance.topped_up')
    granted=$(echo "$data" | jq -r '.balance.granted')
    currency=$(echo "$data" | jq -r '.currency')
    percentage=$(echo "$data" | jq -r '.balance.granted_ratio | floor')

    echo -e "Status: ${GREEN}Active & Healthy${NC}"
    echo
    echo -e "${YELLOW}Balance Distribution${NC}"

    printf " "
    progress "$percentage"
    echo " ${percentage}% Granted"

    echo -e " ├─ ${GREEN}Total Available:${NC} $total $currency"
    echo " ├─ Topped-up Funds: $topped $currency"
    echo " └─ Granted Coupons: $granted $currency"
    echo
}

#######################################
# Kimi Code Engine
#######################################

get_kimi_json()
{
    local api_key="${KIMI_CODE_API_KEY:-${KIMI_API_KEY:-}}"

    # Skip silently when API key is not configured.
    if [[ -z "$api_key" ]]; then
        return 0
    fi

    local tmp
    local code

    tmp=$(mktemp)

    code=$(http_get "$KIMI_URL" "$tmp" \
        -H "Authorization: Bearer ${api_key}" \
        -H "Accept: application/json")

    if [[ "$code" != "200" ]]; then
        local body_preview
        body_preview=$(head -c 300 "$tmp" 2>/dev/null || true)
        rm -f "$tmp"

        jq -n \
            --arg code "$code" \
            --arg detail "$body_preview" '{
            provider: "kimi",
            status: "error",
            message: "Kimi Code API request failed",
            http_status: $code,
            detail: $detail
        }'
        return
    fi

    local result
    local jq_err

    jq_err=$(mktemp)

    if ! result=$(jq '
        def round1:
            (. * 10 + 0.5 | floor) / 10;

        def to_num_or_null:
            if type == "number" then .
            elif type == "string" then
                (gsub("^\\s+|\\s+$"; "") as $s |
                 if ($s | test("^-?[0-9]+(\\.[0-9]+)?$")) then ($s | tonumber)
                 else null end)
            else null end;

        def build_limit($name; $item):
            ($item // {}) as $obj |
            (($obj.used_ratio // $obj.used_percentage // $obj.percentage) | to_num_or_null) as $v |
            if $v != null then
                (($obj.used_ratio // null) != null) as $is_ratio |
                (if $is_ratio then ($v * 100) else $v end) as $used_pct |
                (if $used_pct < 0 then 0 elif $used_pct > 100 then 100 else $used_pct end) as $clamped_used |
                {
                    name: $name,
                    used_percentage: ($clamped_used | round1),
                    remaining_percentage: ((100 - $clamped_used) | round1),
                    next_reset_time: ((($obj.reset_time // $obj.resetTime // "N/A")) | tostring)
                }
            else null end;

        . as $root |
        ($root.usages // {}) as $u |

        [
            ["5-Hour Rolling Quota", $u.limit_5h],
            ["Monthly Total Quota",  $u.limit_month_total]
        ] as $quota_specs |

        {
            provider: "kimi",
            status: "active",

            limits: [
                $quota_specs[] | build_limit(.[0]; .[1])
            ] | map(select(. != null)),

            request_limit: (
                [
                    ($root.limits // [])[]? |
                    select(
                        .window.duration == 300 and
                        .window.timeUnit == "TIME_UNIT_MINUTE"
                    ) |
                    {
                        limit: (.detail.limit | to_num_or_null),
                        used: (.detail.used | to_num_or_null),
                        remaining: (.detail.remaining | to_num_or_null),
                        reset_time: ((.detail.resetTime // "N/A") | tostring)
                    }
                ][0] // null
            ),

            booster_wallet: (
                if (($root.booster_wallet | type) == "object") then
                    {
                        status: (($root.booster_wallet.status // "unknown") | tostring),
                        monthly_used: ((($root.booster_wallet.monthlyUsed.priceInCents // 0) | to_num_or_null // 0) / 100),
                        currency: (($root.booster_wallet.monthlyUsed.currency // "CNY") | tostring),
                        topup_allowed: (($root.booster_wallet.allowTopup // false) | (. == true)),
                        topup_limit: ((($root.booster_wallet.topupLimit.priceInCents // 0) | to_num_or_null // 0) / 100)
                    }
                else null end
            )
        }
    ' "$tmp" 2>"$jq_err"); then
        local err_msg raw_snippet
        err_msg=$(tr '\n' ' ' < "$jq_err" | sed 's/"/\\"/g')
        raw_snippet=$(head -c 300 "$tmp" 2>/dev/null | tr '\n' ' ' | sed 's/"/\\"/g')
        result="{\"provider\":\"kimi\",\"status\":\"error\",\"message\":\"Invalid Kimi API response\",\"jq_error\":\"${err_msg}\",\"raw_preview\":\"${raw_snippet}\"}"
    fi

    rm -f "$tmp" "$jq_err"
    echo "$result"
}

query_kimi()
{
    local data
    data=$(get_kimi_json)

    # No API key: skip this provider entirely.
    if [[ -z "$data" ]]; then
        return 0
    fi

    if [[ "$JSON_MODE" == true ]]; then
        output_json "$data"
        return
    fi

    title "Kimi Code"

    local status
    status=$(echo "$data" | jq -r '.status')

    if [[ "$status" != "active" ]]; then
        echo -e "${YELLOW}$(echo "$data" | jq -r '.message')${NC}"

        if [[ $(echo "$data" | jq -r '.http_status // empty') ]]; then
            echo "HTTP Status: $(echo "$data" | jq -r '.http_status')"
        fi

        echo
        return
    fi

    # Quota information.
    echo "$data" | jq -r '
        .limits[] |
        [
            .name,
            (.used_percentage | tostring),
            (.remaining_percentage | tostring),
            .next_reset_time
        ] | @tsv
    ' | while IFS=$'\t' read -r name used remaining reset
    do
        echo -e "${YELLOW}${name}${NC}"
        printf " "
        progress "$(printf '%.0f' "$used")"
        echo " ${used}% Used"
        echo " Remaining: ${remaining}%"
        echo " Reset: ${reset}"
        echo
    done
}

#######################################
# Main Entry Point
#######################################

check_dep curl
check_dep jq

case "$ACTION" in

    zhipu)
        query_zhipu
        ;;

    deepseek)
        query_deepseek
        ;;

    kimi)
        query_kimi
        ;;

    all)
        if [[ "$JSON_MODE" == true ]]; then

            zhipu_data=$(get_zhipu_json)
            deepseek_data=$(get_deepseek_json)
            kimi_data=$(get_kimi_json)

            jq -n \
                --arg timestamp "$EXECUTION_TIME" \
                --argjson zhipu "${zhipu_data:-null}" \
                --argjson deepseek "${deepseek_data:-null}" \
                --argjson kimi "${kimi_data:-null}" \
                '{
                    timestamp: $timestamp
                } +
                (if $zhipu != null then {zhipu: $zhipu} else {} end) +
                (if $deepseek != null then {deepseek: $deepseek} else {} end) +
                (if $kimi != null then {kimi: $kimi} else {} end)'

        else
            query_zhipu
            query_deepseek
            query_kimi
        fi
        ;;

    *)
        echo -e "${RED}Invalid option: $RAW_ACTION${NC}" >&2
        echo "$HELP" >&2
        exit 1
        ;;
esac

#######################################
# Execution Time Output
#######################################

if [[ "$JSON_MODE" != true ]]; then
    echo
    echo "Execution Time: $EXECUTION_TIME"
fi
