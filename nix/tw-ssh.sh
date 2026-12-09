usage() {
    echo 'Usage: tw-ssh [--local | --host HOST] [list | SESSION]'
    echo 'Pick a running tmux session on codex-dev by default, or use --local for this machine.'
    echo 'Use list to print the sessions or give an exact session name to attach.'
    echo 'Use -- SESSION for a reserved name.'
}

host=
local_sessions=false
list=false
session=
while (( $# )); do
    case $1 in
        --local) local_sessions=true; shift ;;
        --host)
            if [[ -z ${2:-} || $2 == -* ]]; then
                echo 'tw-ssh: --host requires an SSH destination' >&2
                exit 2
            fi
            host=$2
            shift 2 ;;
        list|--list) list=true; shift ;;
        -h|--help) usage; exit 0 ;;
        --)
            if (( $# != 2 )) || [[ -n $session || -z $2 ]]; then
                usage >&2
                exit 2
            fi
            session=$2
            shift 2 ;;
        -*|'') usage >&2; exit 2 ;;
        *)
            if [[ -n $session ]]; then
                usage >&2
                exit 2
            fi
            session=$1
            shift ;;
    esac
done

if "$local_sessions" && [[ -n $host ]]; then
    echo 'tw-ssh: --local and --host cannot be used together' >&2
    exit 2
fi
if "$list" && [[ -n $session ]]; then
    usage >&2
    exit 2
fi
if ! "$list"; then
    [[ -t 0 ]] || { echo 'tw-ssh: use a terminal or run tw-ssh list' >&2; exit 1; }
fi

format=$'#{session_id}\t#{session_name}'
if "$local_sessions"; then
    label=local
    location=locally
    rows=$(tmux list-sessions -F "$format")
else
    host=${host:-codex-dev}
    label=$host
    location="on $host"
    # Bypass the alias's auto-attach and use the same tmux version as the server.
    # shellcheck disable=SC2016 # The remote shell expands its own HOME and PATH.
    remote='export PATH="$HOME/.nix-profile/bin:$PATH"; exec tmux'
    rows=$(ssh -nT -o RemoteCommand=none "$host" "$remote list-sessions -F '$format'")
fi
if [[ -z $rows ]]; then
    echo "tw-ssh: no running sessions $location" >&2
    exit 1
fi

if "$list"; then
    cut -f2- <<< "$rows"
    exit 0
fi

if [[ -n $session ]]; then
    # Match the displayed name literally, even when it looks like a tmux ID.
    selection=
    while IFS= read -r row; do
        if [[ ${row#*$'\t'} == "$session" ]]; then
            selection=$row
            break
        fi
    done <<< "$rows"
    if [[ -z $selection ]]; then
        printf 'tw-ssh: no session named %s %s\n' "$session" "$location" >&2
        exit 1
    fi
else
    # Display and search only the name. fzf returns the original row with the ID.
    selection=$(FZF_DEFAULT_OPTS='' FZF_DEFAULT_OPTS_FILE='' fzf \
        --delimiter=$'\t' --with-nth=2.. \
        --height='~60%' --layout=reverse --prompt="$label > " \
        --header='Enter to attach · Esc to cancel' <<< "$rows") || exit $?
fi

id=${selection%%$'\t'*}
if [[ ! $id =~ ^\$[0-9]+$ ]]; then
    echo 'tw-ssh: invalid session ID' >&2
    exit 1
fi
if "$local_sessions"; then
    if [[ -n ${TMUX:-} ]]; then
        exec tmux switch-client -t "$id"
    fi
    exec tmux attach-session -t "$id"
fi

# Send only the tmux session ID through the remote shell.
exec ssh -t -o RemoteCommand=none "$host" "$remote attach-session -t '$id'"
