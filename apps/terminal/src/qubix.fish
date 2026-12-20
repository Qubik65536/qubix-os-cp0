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

# The current folder's name for the prompt: ~ at home, / at the root, and a long name cut to
# 16 characters, so that at least 21 of 40 columns are left to type in.
function qubix_folder
    switch $PWD
        case $HOME
            echo '~'
        case /
            echo /
        case '*'
            set -l name (path basename -- $PWD)
            if test (string length -- $name) -gt 16
                set name (string sub --length 14 -- $name)..
            end
            echo $name
    end
end

# One line: the folder, then > after success or ! after a failure.
function fish_prompt
    set -l last $status
    set -l mark '>'
    if test $last -ne 0
        set mark '!'
    end
    set_color yellow
    printf '%s %s' (qubix_folder) $mark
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
