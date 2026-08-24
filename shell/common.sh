#!/bin/bash
# ==============================================================================
# Script Name:   common.sh
# Description:   Common Constants and Utilities
# Author:        Adam Lee (ldscfe@gmail.com)
# Date:          2026-08-24
# Version:       1.3.1
#
# Function List & Overview:
#   - die()            Prints an error message to stderr and terminates with status 1.
#   - split_line()     Renders a customizable, blue colored horizontal divider line.
#   - parse_kv_args()  Parses 'key=val' command-line args and exports them dynamically.
#   - check_dep()      Verifies if a command exists, exits with error if missing.
#   - format_time()    Converts millisecond timestamp to localized human-readable time.
#   - progress()       Generates a visual 20-character terminal progress bar.
#   - title()          Prints a stylized header block with top and bottom dividers.
# ==============================================================================

# --- Color Definitions (ANSI Escape Codes) ---
RED='\033[0;31m'          # ERROR / ALERT
GREEN='\033[0;32m'        # SUCCESS / DONE
YELLOW='\033[0;33m'       # HEADER / WARNING
BLUE='\033[0;34m'         # INFO
PURPLE='\033[0;35m'       # OPTIONAL / SPECIAL
CYAN='\033[0;36m'         # PATHS / USERS
LIGHT_GRAY='\033[0;37m'   # SECONDARY
DARK_GRAY='\033[1;30m'    # SKIP / ACTION / TRACE
NC='\033[0m'              # No Color (Reset)


# ==============================================================================
# Function:    die
# Description: Prints an error message to stderr in red and exits the script.
# Arguments:   $1 - (Optional) The error message string. Default is "Unknown fatal error."
# Exit Code:   Always exits with code 1.
#
# Examples:
#   die "Failed to connect to API"
#   [ -f "config.json" ] || die "Configuration file missing!"
# ==============================================================================
die() {
    local msg="${1:-"Unknown fatal error."}"
    
    echo -e "${RED}Error: $msg${NC}" >&2
    exit 1
}


# ==============================================================================
# Function:    split_line
# Description: Prints a stylized, blue horizontal divider line made of hyphens.
# Arguments:   $1 - (Optional) The length of the divider line. Default is 60.
# Outputs:     An ANSI-colored string of hyphens.
#
# Examples:
#   split_line
#   split_line 40
# ==============================================================================
split_line() {
    local len=${1:-60}
    echo -ne "${BLUE}"
    printf '%.0s-' $(seq 1 "$len")
    echo -e "${NC}"
}


# ==============================================================================
# Function:    parse_kv_args
# Description: Parses key-value pairs formatted as 'key=value' from arguments,
#              converts keys to uppercase, and dynamically exports them as
#              global environment variables.
# Arguments:   $@ - Array of arguments (typically "$@").
# Variables:   Automatically exports UPPERCASE_KEY="value".
#
# Examples:
#   parse_kv_args "$@"
#   echo "$ENV"
# ==============================================================================
parse_kv_args() {
    local arg key value var_name
    for arg in "$@"; do
        if [[ "$arg" == *=* ]]; then
            key="${arg%%=*}"
            value="${arg#*=}"
            
            # xxx -> XXX
            var_name=$(echo "$key" | tr '[:lower:]' '[:upper:]')
            
            printf -v "$var_name" '%s' "$value"
            export "$var_name"
        fi
    done
}


# ==============================================================================
# Function:    check_dep
# Description: Checks if a command-line executable exists in the system PATH.
#              If the tool is missing, prints a red error and exits immediately.
# Arguments:   $1 - Name of the dependency command.
# Exit Code:   Exits with code 1 if dependency is missing.
#
# Examples:
#   check_dep "curl"
#   check_dep "jq"
# ==============================================================================
check_dep() {
    command -v "$1" >/dev/null || {
        echo -e "${RED}Error: Missing dependency: $1${NC}" >&2
        exit 1
    }
}


# ==============================================================================
# Function:    format_time
# Description: Converts a millisecond timestamp into a human-readable date.
#              Supports cross-platform compatibility (macOS/BSD and Linux/GNU date).
#              Formats same-day timestamps with "Today HH:MM" prefix.
# Arguments:   $1 - Millisecond timestamp string (e.g. 1718611200000).
# Outputs:     Formatted date string, or "Unknown" if input is invalid.
#
# Examples:
#   format_time 1718611200000  # Returns: 2026-06-17 08:00 (or "Today 08:00")
#   format_time "$reset_time"
# ==============================================================================
format_time() {
    local ms=$1

    if [ "$ms" = "null" ] || [ -z "$ms" ]; then
        echo "Unknown"
        return
    fi

    local t
    # macOS (BSD) & Linux (GNU)
    t=$(date -r "$((ms/1000))" +"%Y-%m-%d %H:%M" 2>/dev/null \
        || date -d "@$((ms/1000))" +"%Y-%m-%d %H:%M" 2>/dev/null \
        || echo "Unknown")

    if [ "$t" = "Unknown" ]; then
        echo "Unknown"
        return
    fi

    local today
    today=$(date +"%Y-%m-%d")

    if [[ "$t" == "$today"* ]]; then
        echo "Today ${t:11}"
    else
        echo "$t"
    fi
}


# ==============================================================================
# Function:    progress
# Description: Generates and prints a visual, fixed-width (20 chars) progress bar
#              using Unicode solid block '█' and light shade '░' characters.
# Arguments:   $1 - Progress percentage (integer between 0 and 100).
# Outputs:     A 20-character visual bar.
#
# Examples:
#   progress 45   # Outputs: █████████░░░░░░░░░░░
#   progress "$percentage"
# ==============================================================================
progress() {
    local p=${1:-0}
    (( p < 0 )) && p=0
    (( p > 100 )) && p=100

    local size=20
    local filled=$((p*size/100))
    local empty=$((size-filled))

    printf "%${filled}s" | tr ' ' '█'
    printf "%${empty}s" | tr ' ' '░'
}


# ==============================================================================
# Function:    title
# Description: Renders a dynamic framed section title where top and bottom border
#              line lengths adapt automatically to the title text size.
# Arguments:   $1 - Title text string.
#              $2 - Optional. Show timestamp
# Outputs:     Framed title block in ANSI color with dynamic border width.
#
# Examples:
#   title "DeepSeek API" true
# ==============================================================================
title() {
    local text="$1"
    
    local len=$((${#text} + 2))
    [ $len -lt 16 ] && len=16

    local border=""
    border=$(printf '%*s' "$len" '' | tr ' ' '─')

    echo -e "${BLUE}${border}"
    echo -e "${GREEN} ${text}${BLUE}"
    
    if [ "$#" -gt 1 ]; then
        echo " $(date '+%Y-%m-%d %H:%M:%S')"
    fi
    
    echo -e "${border}${NC}"
}


# --- Export Functions for Subshells (BASH only) ---
if [ -n "$BASH_VERSION" ]; then
    export -f die
    export -f split_line
    export -f parse_kv_args
    export -f check_dep
    export -f format_time
    export -f progress
    export -f title
fi
