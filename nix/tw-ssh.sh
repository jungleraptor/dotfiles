usage() {
    echo 'Usage: tw-ssh [--host HOST] [list | SESSION]'
    echo 'Pick a running tmux session on codex-dev, use list to print the sessions,'
    echo 'or give an exact session name to attach. Use -- SESSION for a reserved name.'
}

host=codex-dev
list=false
session=
while (( $# )); do
    case $1 in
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

if "$list" && [[ -n $session ]]; then
    usage >&2
    exit 2
fi
if ! "$list"; then
    [[ -t 0 ]] || { echo 'tw-ssh: use a terminal or run tw-ssh list' >&2; exit 1; }
fi

# Bypass the alias's auto-attach and use the same tmux version as the server.
# shellcheck disable=SC2016 # The remote shell expands its own HOME and PATH.
remote='export PATH="$HOME/.nix-profile/bin:$PATH"; exec tmux'
format=$'#{session_id}\t#{session_name}'
rows=$(ssh -nT -o RemoteCommand=none "$host" "$remote list-sessions -F '$format'")
if [[ -z $rows ]]; then
    echo "tw-ssh: no running sessions on $host" >&2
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
        printf 'tw-ssh: no session named %s on %s\n' "$session" "$host" >&2
        exit 1
    fi
else
    # Display and search only the name. fzf returns the original row with the ID.
    selection=$(FZF_DEFAULT_OPTS='' FZF_DEFAULT_OPTS_FILE='' fzf \
        --delimiter=$'\t' --with-nth=2.. \
        --height='~60%' --layout=reverse --prompt="$host > " \
        --header='Enter to attach · Esc to cancel' <<< "$rows") || exit $?
fi

# Only a literal tmux ID goes through the remote shell, never a session name.
id=${selection%%$'\t'*}
if [[ ! $id =~ ^\$[0-9]+$ ]]; then
    echo 'tw-ssh: invalid session ID' >&2
    exit 1
fi
exec ssh -t -o RemoteCommand=none "$host" "$remote attach-session -t '$id'"
