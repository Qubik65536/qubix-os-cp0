# The Qubix profile for fish in Terminal. Terminal passes this text with --init-command and
# points fish's configuration folder at a folder of its own, so the user's fish settings and
# login shell stay as they are. Everything here is global, never universal, so nothing of it
# is saved.

# Programs started from here see the user's own configuration folder again.
if set -q QUBIX_XDG_CONFIG_HOME
    set -gx XDG_CONFIG_HOME $QUBIX_XDG_CONFIG_HOME
else
    set -e XDG_CONFIG_HOME
end
set -e QUBIX_XDG_CONFIG_HOME

set -g fish_greeting
# A history of its own, so that the user's fish history stays as it is.
set -g fish_history qubix

# Colours by name only. Terminal gives the 16 terminal colours the colours of theme roles:
# red and yellow the highlight, green and cyan the icon colour, blue the main colour, bright
# black the text colour and white the name colour. Typed words stay in the name colour, so
# that the suggestion after them, in bright black, looks dimmed.
set -g fish_color_normal normal
set -g fish_color_command normal
set -g fish_color_keyword yellow
set -g fish_color_param normal
set -g fish_color_option normal
set -g fish_color_quote green
set -g fish_color_redirection cyan
set -g fish_color_end yellow
set -g fish_color_operator cyan
set -g fish_color_escape cyan
set -g fish_color_error red --underline
set -g fish_color_comment brblack
set -g fish_color_valid_path --underline
set -g fish_color_autosuggestion brblack
set -g fish_color_cancel brblack
set -g fish_color_search_match --background=brblack
set -g fish_color_selection white --background=blue
set -g fish_color_history_current --bold
set -g fish_color_cwd yellow
set -g fish_color_user normal
set -g fish_color_host normal
set -g fish_pager_color_prefix yellow
set -g fish_pager_color_completion normal
set -g fish_pager_color_description brblack
set -g fish_pager_color_progress brblack
set -g fish_pager_color_selected_background --background=blue
set -g fish_pager_color_selected_prefix white
set -g fish_pager_color_selected_completion white
set -g fish_pager_color_selected_description white

# The folder as the prompt shows it: ~ for home, and when it is wider than $argv[1]
# cells, its end after ..., from the last whole folder name that fits, as in ~/.../qubix.
function qubix_folder
    set -l folder $PWD
    if test "$PWD" = "$HOME"
        set folder '~'
    else if string match -q -- "$HOME/*" $PWD
        set folder '~'(string sub --start (math (string length -- $HOME) + 1) -- $PWD)
    end
    if test (string length --visible -- $folder) -gt $argv[1]
        set -l head (string match -r -- '^~/|^/' $folder)
        set -l keep (math "max(1, $argv[1] - $(string length -- "$head") - 3)")
        set -l tail (string sub --start -$keep -- $folder)
        # A Chinese character takes two cells.
        while test (string length --visible -- $tail) -gt $keep; and test (string length -- $tail) -gt 1
            set tail (string sub --start 2 -- $tail)
        end
        if string match -rq -- '^[^/]+/' $tail
            set tail /(string split --max 1 / -- $tail)[2]
        end
        set folder "$head...$tail"
    end
    echo $folder
end

# The virtual environment has a block of its own.
set -g VIRTUAL_ENV_DISABLE_PROMPT 1
set -g qubix_owner (id -un)@(prompt_hostname)

# Two lines, as in Terminal's prompt for bash: blocks with the facts, then $ and the command,
# which so has the whole width. Each block is a background colour with a space on each side;
# Terminal draws each colour from the theme and keeps the text on it readable. user@host goes
# first when the line is wider than the terminal, then the folder keeps its end.
function fish_prompt
    set -l last $status
    set -l venv
    set -q VIRTUAL_ENV; and set venv (path basename -- $VIRTUAL_ENV)
    set -l jobs (count (jobs -p))
    set -l rest 0
    test -n "$venv"; and set rest (math $rest + (string length --visible -- $venv) + 2)
    test $jobs -gt 0; and set rest (math $rest + (string length -- $jobs) + 2)
    test $last -ne 0; and set rest (math $rest + (string length -- $last) + 2)
    # The line stays a column short of the edge, so that it never wraps.
    set -l room (math $COLUMNS - 1 - $rest)
    set -l folder (qubix_folder (math $room - 2))
    if test (math (string length --visible -- $qubix_owner) + (string length --visible -- $folder) + 4) -le $room
        set_color --background blue
        printf ' %s ' $qubix_owner
    end
    set_color --background brblack
    printf ' %s ' $folder
    if test -n "$venv"
        set_color --background green
        printf ' %s ' $venv
    end
    if test $jobs -gt 0
        set_color --background white
        printf ' %s ' $jobs
    end
    if test $last -ne 0
        set_color --background red
        printf ' %s ' $last
    end
    set_color normal
    printf '\n'
    set_color yellow
    if fish_is_root_user
        printf '#'
    else
        printf '$'
    end
    set_color normal
    printf ' '
end

function fish_right_prompt
end

function fish_mode_prompt
end

# The title: the name of the running program, or the folder. Never a full path, which may
# hold the user's name.
function fish_title
    if set -q argv[1]; and test -n "$argv[1]"
        path basename -- (string split --fields 1 ' ' -- $argv[1])
    else
        prompt_pwd
    end
end

# With starship there, it draws the prompt from Terminal's preset, which has the same blocks.
if set -q QUBIX_STARSHIP_CONFIG
    if command -q starship
        set -gx STARSHIP_CONFIG $QUBIX_STARSHIP_CONFIG
        # An older starship warns at every start about a part of the preset that it doesn't know.
        set -q STARSHIP_LOG; or set -gx STARSHIP_LOG error
        starship init fish | source
    end
    set -e QUBIX_STARSHIP_CONFIG
end
