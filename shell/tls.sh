#!/bin/bash
# ==============================================================================
# Script Name:   tls.sh
# Description:   Project Structure Viewer with Conservative Engineering filters.
# Author:        Adam Lee (ldscfe@gmail.com)
# Date:          2026-09-07
# Version:       1.2.0
# License:       MIT
# Compatibility: macOS (BSD), Linux (GNU)
# ==============================================================================

HELP=$(cat <<'EOF'
 Usage:
   tls [depth] [path] [filter]

 Filter Modes:
   (default)        Use built-in ignore rules
   +pattern         Append ignore rules
   -pattern         Remove rules from default ignore (i.e. show them)
   pattern          Replace ignore rules completely

 Examples:
   tls 4 docai
   tls 2 . "+tmp|logs"
   tls 2 . "-src|docs"
   tls 2 . "src|docs"

 Default Ignore:
   dist|target|src/test|.*|node_modules|__pycache__|tmp|temp

 Setup (~/.zshrc or ~/.bashrc):
   alias tls="bash ~/bin/tls.sh"
EOF
)

tls() {
    local depth="${1:-4}"
    local target_path="${2:-.}"
    local mode="$3"

    # Help（必须放最前，否则 depth 会吃掉 -h）
    if [[ "$1" == "-h" || "$1" == "--help" ]]; then
        printf "%s\n" "$HELP"
        return 0
    fi

    # Default filter
    local default_ignore='dist|target|src/test|.*|node_modules|__pycache__|tmp|temp'
    local ignore="$default_ignore"

    if [[ -n "$mode" ]]; then
        if [[ "$mode" == +* ]]; then
            # Append ignore
            ignore="${default_ignore}|${mode#+}"

        elif [[ "$mode" == -* ]]; then
            # Remove from default ignore（集合减法）
            local remove="${mode#-}"

            IFS='|' read -ra default_arr <<< "$default_ignore"
            IFS='|' read -ra remove_arr <<< "$remove"

            local new_ignore=""

            for item in "${default_arr[@]}"; do
                local skip=false

                for r in "${remove_arr[@]}"; do
                    if [[ "$item" == "$r" ]]; then
                        skip=true
                        break
                    fi
                done

                if [[ "$skip" == false ]]; then
                    [[ -z "$new_ignore" ]] && new_ignore="$item" || new_ignore+="|$item"
                fi
            done

            ignore="$new_ignore"

        else
            # Replace mode
            ignore="$mode"
        fi
    fi

    # ⚠️ 关键：避免 ignore 为空导致 tree 报错
    if [[ -z "$ignore" ]]; then
        tree --dirsfirst -F -L "$depth" "$target_path"
    else
        tree --dirsfirst -F -L "$depth" -I "$ignore" "$target_path"
    fi
}

# Execute if script
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    tls "$@"
fi
