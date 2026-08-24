#!/usr/bin/env bash
set -euo pipefail

HELP='==============================================================================
Script Name:  ai-usage.sh
Description:  Queries and displays API usage quotas for AI platforms.
Author:       Adam Lee (ldscfe@gmail.com)
Date:         2026-08-21
Version:      1.2.1
Compatibility: macOS (BSD), Linux (GNU)

Usage:
    ./ai-usage.sh [all | zhipu | deepseek] [--json]
    ./ai-usage.sh [--all | --zhipu | --deepseek] [--json]
    ./ai-usage.sh -h | --help

Options:
    --json, -j     Output pure JSON payload (disables colors & visual UI headers).

Supported Providers:
    - Zhipu AI (GLM)
    - DeepSeek

Requirements:
    - curl
    - jq (JSON parser)
    - bc

Environment Variables:
    export ZHIPU_API_KEY="your_api_key_here"
    export DEEPSEEK_API_KEY="your_api_key_here"
=============================================================================='

# --- Load common library (colors, utilities) ---
LIB="$HOME/bin/common.sh"
[[ -f "$LIB" ]] && source "$LIB"


# --- Argument Parsing & JSON Flag Check ---
JSON_MODE=false
ARGS=()

for arg in "$@"; do
    if [[ "$arg" == "--json" || "$arg" == "-j" ]]; then
        JSON_MODE=true
    else
        ARGS+=("$arg")
    fi
done

# Extract the main action from the remaining arguments
RAW_ACTION="${ARGS[0]:-all}"
ACTION="$(echo "$RAW_ACTION" | tr '[:upper:]' '[:lower:]' | tr -d '-')"

# --- Help Interception ---
if [[ "$ACTION" == "h" || "$ACTION" == "help" ]]; then
    echo -e "${YELLOW}$HELP${NC}"
    exit 0
fi


#######################################
# Configuration
#######################################

ZHIPU_URL="https://bigmodel.cn/api/monitor/usage/quota/limit?type=2"
ZHIPU_ORG="org-0FBB17cd96B7478383bf593a4Afb2763"
ZHIPU_PROJECT="proj_E734c3D7EE9D439da64d14e398e94260"

DEEPSEEK_URL="https://api.deepseek.com/user/balance"


#######################################
# Zhipu AI Engine
#######################################

get_zhipu_raw()
{
    if [ -z "${ZHIPU_API_KEY:-}" ]; then
        echo "null"
        return
    fi

    local json
    json=$(curl -s \
        -H "Authorization: ${ZHIPU_API_KEY}" \
        -H "bigmodel-organization: ${ZHIPU_ORG}" \
        -H "bigmodel-project: ${ZHIPU_PROJECT}" \
        -H "User-Agent: Mozilla/5.0" \
        "$ZHIPU_URL"
    )
    
    if [ -z "$json" ] || [ "$json" = "null" ]; then
        echo "null"
    else
        echo "$json"
    fi
}

query_zhipu()
{
    local raw
    raw=$(get_zhipu_raw)

    if [ "$raw" = "null" ]; then
        if [ "$JSON_MODE" = true ]; then
            echo '{"status":"error","message":"ZHIPU_API_KEY is not configured or request failed"}'
        else
            title "Zhipu AI" Show
            echo -e "${YELLOW}ZHIPU_API_KEY is not configured or request failed.${NC}"
        fi
        return
    fi

    # 1. Output structured JSON with formatted time if JSON_MODE is active
    if [ "$JSON_MODE" = true ]; then
        echo "$raw" | jq '{
            provider: "zhipu",
            plan: (.data.level // "unknown"),
            limits: [
                .data.limits[] | {
                    name: (if .unit==3 then "Every 5 Hours API" elif .unit==6 then "Weekly Quota" elif .unit==5 then "MCP Monthly Quota" else "Other" end),
                    used_percentage: .percentage,
                    remaining_percentage: (100 - .percentage),
                    next_reset_time: (if .nextResetTime then (.nextResetTime / 1000 | strflocaltime("%Y-%m-%d %H:%M:%S")) else "N/A" end)
                }
            ]
        }'
        return
    fi

    # 2. Otherwise, print visualized terminal UI (English only)
    title "Zhipu AI" Show
    local plan
    plan=$(echo "$raw" | jq -r '.data.level // "unknown"')
    echo -e "Plan: ${GREEN}$plan${NC}\n"

    echo "$raw" | jq -r '
        .data.limits[] |
        if .unit==3 then ["Every 5 Hours API", .percentage, .nextResetTime]
        elif .unit==6 then ["Weekly Quota", .percentage, .nextResetTime]
        elif .unit==5 then ["MCP Monthly Quota", .percentage, .nextResetTime]
        else empty end | @tsv
    ' | while IFS=$'\t' read -r name percent reset
    do
        echo -e "${YELLOW}$name${NC}"
        printf " "
        progress "$percent"
        echo " $percent%"
        echo " Remaining: $((100-percent))%"
        echo " Reset: $(format_time "$reset")"
        echo
    done
}


#######################################
# DeepSeek Engine
#######################################

get_deepseek_raw()
{
    if [ -z "${DEEPSEEK_API_KEY:-}" ]; then
        echo "null"
        return
    fi

    local json
    json=$(curl -s \
        -H "Authorization: Bearer ${DEEPSEEK_API_KEY}" \
        -H "Accept: application/json" \
        "$DEEPSEEK_URL"
    )

    if [ -z "$json" ] || [ "$json" = "null" ]; then
        echo "null"
    else
        echo "$json"
    fi
}

query_deepseek()
{
    local raw
    raw=$(get_deepseek_raw)

    if [ "$raw" = "null" ]; then
        if [ "$JSON_MODE" = true ]; then
            echo '{"status":"error","message":"DEEPSEEK_API_KEY is not configured or endpoint failed"}'
        else
            title "DeepSeek API" Show
            echo -e "${YELLOW}DEEPSEEK_API_KEY is not configured.${NC}"
        fi
        return
    fi

    local available total_bal topped_bal granted_bal currency
    available=$(echo "$raw" | jq -r '.is_available')
    total_bal=$(echo "$raw" | jq -r '.balance_infos[0].total_balance // 0')
    topped_bal=$(echo "$raw" | jq -r '.balance_infos[0].topped_up_balance // 0')
    granted_bal=$(echo "$raw" | jq -r '.balance_infos[0].granted_balance // 0')
    currency=$(echo "$raw" | jq -r '.balance_infos[0].currency // "CNY"')

    # Calculate percentages
    local grant_percentage=0
    if (( $(echo "$total_bal > 0" | bc -l) )); then
        grant_percentage=$(echo "($granted_bal / $total_bal) * 100" | bc -l | cut -d. -f1)
        [[ -z "$grant_percentage" ]] && grant_percentage=0
    fi

    # 1. Output structured JSON if JSON_MODE is active
    if [ "$JSON_MODE" = true ]; then
        jq -n \
            --arg provider "deepseek" \
            --arg status "$available" \
            --arg total "$total_bal" \
            --arg topped "$topped_bal" \
            --arg granted "$granted_bal" \
            --arg currency "$currency" \
            --arg grant_pct "$grant_percentage" \
            '{
                provider: $provider,
                status: (if $status == "true" then "active" else "suspended" end),
                currency: $currency,
                balance: {
                    total: ($total | tonumber),
                    topped_up: ($topped | tonumber),
                    granted: ($granted | tonumber),
                    granted_ratio: ($grant_pct | tonumber)
                }
            }'
        return
    fi

    # 2. Otherwise, print visualized terminal UI (English only)
    title "DeepSeek API" Show
    if [ "$available" != "true" ]; then
        echo -e "Status: ${RED}UNAVAILABLE (Account Suspended or Out of Funds)${NC}"
        return
    else
        echo -e "Status: ${GREEN}Active & Healthy${NC}"
    fi

    echo -e "\n${YELLOW}Balance Distribution (Granted vs. Topped-up)${NC}"
    printf " "
    progress "$grant_percentage"
    echo -e " ${grant_percentage}% Granted"

    echo -e " ├─ ${GREEN}Total Available:${NC}  $total_bal $currency"
    echo -e " ├─ Topped-up Funds:  $topped_bal $currency"
    echo -e " └─ Granted Coupons:  $granted_bal $currency"

    echo -e "\n${DARK_GRAY}Tip: Keep track of your API Rate Limits at platform.deepseek.com/api_keys${NC}"
    echo
}


#######################################
# Main Entry Point
#######################################

check_dep curl
check_dep jq
check_dep bc

case "$ACTION" in
    zhipu)
        query_zhipu
        ;;
    deepseek)
        query_deepseek
        ;;
    all)
        if [ "$JSON_MODE" = true ]; then
            # Aggregate multiple sources into a unified JSON structure
            zhipu_data=$(get_zhipu_raw)
            deepseek_data=$(get_deepseek_raw)

            jq -n \
                --argjson zp "$zhipu_data" \
                --argjson ds "$deepseek_data" \
                '
                {
                    timestamp: (now | strflocaltime("%Y-%m-%d %H:%M:%S")),
                    zhipu: (if $zp == null then null else {
                        plan: ($zp.data.level // "unknown"),
                        limits: [
                            $zp.data.limits[] | {
                                name: (if .unit==3 then "Every 5 Hours API" elif .unit==6 then "Weekly Quota" elif .unit==5 then "MCP Monthly Quota" else "Other" end),
                                used_percentage: .percentage,
                                remaining_percentage: (100 - .percentage),
                                next_reset_time: (if .nextResetTime then (.nextResetTime / 1000 | strflocaltime("%Y-%m-%d %H:%M:%S")) else "N/A" end)
                            }
                        ]
                    } end),
                    deepseek: (if $ds == null then null else {
                        status: (if $ds.is_available then "active" else "suspended" end),
                        currency: ($ds.balance_infos[0].currency // "CNY"),
                        balance: {
                            total: ($ds.balance_infos[0].total_balance // 0 | tonumber),
                            topped_up: ($ds.balance_infos[0].topped_up_balance // 0 | tonumber),
                            granted: ($ds.balance_infos[0].granted_balance // 0 | tonumber)
                        }
                    } end)
                }
                '
        else
            query_zhipu
            query_deepseek
        fi
        ;;
    *)
        echo -e "${RED}Invalid option: $RAW_ACTION${NC}" >&2
        echo -e "${YELLOW}$HELP${NC}" >&2
        exit 1
        ;;
esac
