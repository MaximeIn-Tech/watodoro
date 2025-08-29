# ---- Pomodoro Functions ----
# Configuration at the beginning of your .zshrc
# Filter projects by period (options: "year", "6months", "3months", "month", "all")
export WATSON_PROJECT_FILTER="year"
# Alternative: export WATSON_PROJECT_FILTER="3months"

work() {
    local duration=${1:-50}
    if ! command -v fzf >/dev/null 2>&1; then
        echo "❌ fzf isn't installed. Install it with: brew install fzf"
        return 1
    fi

    # Calculate start date based on config
    local since_date=""
    case "${WATSON_PROJECT_FILTER:-year}" in
        "year")
            since_date=$(date -j -v-1y '+%Y-%m-%d')
            local filter_label="this year"
            ;;
        "6months")
            since_date=$(date -j -v-6m '+%Y-%m-%d')
            local filter_label="last 6 months"
            ;;
        "3months")
            since_date=$(date -j -v-3m '+%Y-%m-%d')
            local filter_label="last 3 months"
            ;;
        "month")
            since_date=$(date -j -v-1m '+%Y-%m-%d')
            local filter_label="last month"
            ;;
        "all"|*)
            since_date=""
            local filter_label="all time"
            ;;
    esac

    # Get projects filtered by date
    local existing_projects=()
    if [ -n "$since_date" ]; then
        existing_projects=($(watson log --from "$since_date" --json 2>/dev/null | \
                            jq -r '.[].project' 2>/dev/null | \
                            sort -u | grep -v "^$"))
        echo "🔍 Showing projects from $filter_label"
    else
        existing_projects=($(watson projects 2>/dev/null | grep -v "^$" | sort -u))
        echo "🔍 Showing all projects"
    fi

    local project
    if [ ${#existing_projects[@]} -gt 0 ]; then
        echo "🚀 Select a project (↑↓ to navigate, type to search, Enter to confirm):"
        project=$(printf '%s\n' "${existing_projects[@]}" "📅 View all projects" "➕ New project" | \
                  fzf --height=50% \
                      --border \
                      --prompt="📋 Project: " \
                      --header="↑↓ Navigation | Type to search | Enter to confirm" \
                      --preview-window=hidden)
        if [ -z "$project" ]; then
            echo "Cancelled."
            return 0
        fi
        if [[ "$project" == "📅 View all projects" ]]; then
            echo ""
            echo "🔍 Showing ALL existing projects:"
            local all_projects=($(watson projects 2>/dev/null | grep -v "^$" | sort -u))
            project=$(printf '%s\n' "${all_projects[@]}" "➕ New project" | \
                      fzf --height=50% \
                          --border \
                          --prompt="📋 All projects: " \
                          --header="↑↓ Navigation | Type to search | Enter to confirm" \
                          --preview-window=hidden)
            if [ -z "$project" ]; then
                echo "Cancelled."
                return 0
            fi
        fi
        if [[ "$project" == "➕ New project" ]]; then
            echo -n "📝 New project's name: " > /dev/tty
            read project < /dev/tty
            if [ -z "$project" ]; then
                echo "No project specified. Cancelled."
                return 0
            fi
        fi
    else
        echo "ℹ️  No projects found for $filter_label"
        echo -n "📝 What project: " > /dev/tty
        read project < /dev/tty
        if [ -z "$project" ]; then
            echo "No project specified. Cancelled."
            return 0
        fi
    fi

    # ----- TAGS -----
    local existing_tags=($(watson log --project "$project" --json 2>/dev/null | \
                           jq -r '.[].tags[]?' 2>/dev/null | \
                           sort -u | grep -v "^$"))
    local selected_tags=()
    if [ ${#existing_tags[@]} -gt 0 ]; then
        echo ""
        echo "🏷️  Select tags for '$project':"
        echo "   💡 Tab = select multiple | Space = toggle | Enter = confirm"
        local chosen=$(printf '%s\n' "${existing_tags[@]}" "➕ New tags" "❌ No tags" | \
                       fzf --multi \
                           --height=50% \
                           --border \
                           --prompt="🏷️  Tags: " \
                           --header="Tab=multi | Space=toggle | ↑↓ Navigation | Enter=confirm" \
                           --preview-window=hidden \
                           --bind 'tab:toggle+down' \
                           --bind 'space:toggle')
        selected_tags=()
        while IFS= read -r line; do
            selected_tags+=("$line")
        done <<< "$chosen"

        # Gestion des nouveaux tags
        if printf '%s\n' "${selected_tags[@]}" | grep -q "➕ New tags"; then
            selected_tags=($(printf '%s\n' "${selected_tags[@]}" | grep -v "➕ New tags" | grep -v "❌ No tags"))
            echo -n "📝 New tags (comma separated): " > /dev/tty
            read new_tags < /dev/tty
            if [ -n "$new_tags" ]; then
                # Split manuel par virgule
                IFS=',' read -r -A extra_tags <<< "$new_tags"
                for t in "${extra_tags[@]}"; do
                    clean_tag=$(echo "$t" | xargs)
                    [ -n "$clean_tag" ] && selected_tags+=("$clean_tag")
                done
            fi
        elif printf '%s\n' "${selected_tags[@]}" | grep -q "❌ No tags"; then
            selected_tags=()
        fi
    else
        echo ""
        echo -n "🏷️  Tags for this project (comma separated, or empty): " > /dev/tty
        read tags_input < /dev/tty
        if [ -n "$tags_input" ]; then
            IFS=',' read -r -A selected_tags <<< "$tags_input"
        fi
    fi

    # Suppression des doublons éventuels
    selected_tags=($(printf '%s\n' "${selected_tags[@]}" | sort -u))

    # Build +tags arguments
    watson_args=()
    for t in "${selected_tags[@]}"; do
        clean_tag=$(echo "$t" | xargs) # trim
        [ -n "$clean_tag" ] && watson_args+=("+$clean_tag")
    done

    # Start Watson
    echo ""
    if [ ${#watson_args[@]} -eq 0 ]; then
        echo "▶️  Starting: watson start \"$project\""
        watson start "$project"
    else
        echo "▶️  Starting: watson start \"$project\" ${watson_args[*]}"
        watson start "$project" "${watson_args[@]}"
    fi

    # Display status
    echo "⏰ Session started for $project"
    if [ ${#watson_args[@]} -gt 0 ]; then
        echo "🏷️  Tags: ${watson_args[*]}"
    fi
    echo "⏱️  Timer: ${duration} minutes"
    echo ""

    # Timer
    if command -v timer >/dev/null 2>&1; then
        timer "${duration}m"
    else
        sleep $((duration * 60))
    fi

    # Stop Watson
    if [ -n "$project" ]; then
        watson stop
        echo "⏹️  Session stopped."
    fi

    # Notification
    terminal-notifier -message "Pomodoro" \
        -title "Work Timer is up! Take a Break 😊" \
        -appIcon "$HOME/Pictures/pumpkin.png" \
        -sound Crystal
}

# Utility function to change filter quickly
watson_filter() {
    case "$1" in
        "year"|"6months"|"3months"|"month"|"all")
            export WATSON_PROJECT_FILTER="$1"
            echo "✅ Watson filter updated: $1"
            ;;
        *)
            echo "🔧 Current filter: ${WATSON_PROJECT_FILTER:-year}"
            echo ""
            echo "Usage: watson_filter [year|6months|3months|month|all]"
            echo "  year     - Projects from this year"
            echo "  6months  - Projects from last 6 months"
            echo "  3months  - Projects from last 3 months"
            echo "  month    - Projects from last month"
            echo "  all      - All projects"
            ;;
    esac
}

rest() {
    echo "☕ 10-minute break..."
    if command -v timer >/dev/null 2>&1; then
        timer 10m
    else
        sleep 600
    fi

    terminal-notifier -message "Pomodoro" \
        -title "Break is over! Get back to work 😬" \
        -appIcon "$HOME/Pictures/pumpkin.png" \
        -sound Crystal
}
