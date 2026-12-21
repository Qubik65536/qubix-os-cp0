# Terminal's rc file for bash. Terminal writes it to its state folder at each start, and bash
# reads it instead of ~/.bashrc, so it runs that first. Then it draws Terminal's prompt of two
# lines: blocks with the facts, then $ and the command, which so has the whole width. With
# starship there, starship draws it from Terminal's preset instead.

__qubix_starship=${QUBIX_STARSHIP_CONFIG-}
unset QUBIX_STARSHIP_CONFIG
if [ -f ~/.bashrc ]; then . ~/.bashrc; fi
# The virtual environment has a block of its own.
VIRTUAL_ENV_DISABLE_PROMPT=1

# Keeps the last command's status for the prompt, and gives it on to the user's
# PROMPT_COMMAND, which runs after this.
__qubix_keep() {
    __qubix_status=$?
    return $__qubix_status
}

# The folder as the prompt shows it: ~ for home, and when it is longer than $1 characters, its
# end after ..., from the last whole folder name that fits, as in ~/.../qubix.
__qubix_folder() {
    local folder=$PWD head tail keep
    case $PWD in
        "$HOME") folder='~' ;;
        "$HOME"/*) folder="~${PWD#"$HOME"}" ;;
    esac
    if [ ${#folder} -gt "$1" ]; then
        case $folder in
            '~/'*) head='~/' ;;
            /*) head=/ ;;
        esac
        keep=$(($1 - ${#head} - 3))
        [ $keep -lt 1 ] && keep=1
        tail=${folder:$((${#folder} - keep))}
        case $tail in
            /*) ;;
            */*) tail=/${tail#*/} ;;
        esac
        folder=$head...$tail
    fi
    __qubix_shown_folder=$folder
}

# Builds PS1 for the width of the terminal, COLUMNS. Each block is a background colour with a
# space on each side, and Terminal draws each colour from the theme. The text of the blocks is
# in variables that PS1 names, so that a folder's name is never read as prompt code.
__qubix_prompt() {
    local width=${COLUMNS:-40} rest=0 room count=0 job
    __qubix_venv=
    __qubix_jobs=
    [ -n "${VIRTUAL_ENV-}" ] && __qubix_venv=${VIRTUAL_ENV##*/}
    for job in $(jobs -p); do count=$((count + 1)); done
    [ $count -gt 0 ] && __qubix_jobs=$count
    [ -n "$__qubix_venv" ] && rest=$((rest + ${#__qubix_venv} + 2))
    [ -n "$__qubix_jobs" ] && rest=$((rest + ${#__qubix_jobs} + 2))
    [ "$__qubix_status" != 0 ] && rest=$((rest + ${#__qubix_status} + 2))
    # The line stays a column short of the edge, so that it never wraps.
    room=$((width - 1 - rest))
    __qubix_folder $((room - 2))
    PS1=
    if [ $((${#__qubix_owner} + ${#__qubix_shown_folder} + 4)) -le $room ]; then
        PS1='\[\e[44m\] ${__qubix_owner} '
    fi
    PS1+='\[\e[100m\] ${__qubix_shown_folder} '
    [ -n "$__qubix_venv" ] && PS1+='\[\e[42m\] ${__qubix_venv} '
    [ -n "$__qubix_jobs" ] && PS1+='\[\e[47m\] ${__qubix_jobs} '
    [ "$__qubix_status" != 0 ] && PS1+='\[\e[41m\] ${__qubix_status} '
    PS1+='\[\e[m\]\n\[\e[33m\]\$\[\e[m\] '
}

if [ -n "$__qubix_starship" ] && command -v starship >/dev/null 2>&1; then
    export STARSHIP_CONFIG=$__qubix_starship
    eval "$(starship init bash)"
else
    shopt -s checkwinsize
    __qubix_owner="$(id -un 2>/dev/null)@${HOSTNAME%%.*}"
    __qubix_status=0
    PROMPT_COMMAND=$'__qubix_keep\n'"${PROMPT_COMMAND-}"$'\n__qubix_prompt'
fi
unset __qubix_starship
