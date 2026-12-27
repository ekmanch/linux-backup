source /usr/share/cachyos-fish-config/cachyos-config.fish

# set default global text editor for git to Fresh
set -gx GIT_EDITOR fresh

# use Fresh as the diff tool for pacdiff (topgrade, cachy-update)
set -gx DIFFPROG "fresh --diff"

# use Ctrl+Backspace to delete whole word to the left of the cursor
# use Ctrl+Delete to delete whole word to the right of the cursor
function fish_user_key_bindings
    bind ctrl-h backward-kill-path-component
    bind ctrl-backspace backward-kill-path-component
end

# can be used to overwrite greeting
# leave empty to simply disable fastfetch from running on startup
function fish_greeting
    # do nothing
end

# use starship in command terminal
starship init fish | source
