# ~/.config/fish/completions/pkg.fish
# Tab completion for pkg (pkg.fish). Must live in ~/.config/fish/completions/
# so it takes priority over any other pkg.fish completion file.

# Wipe any completions for `pkg` that something else may have defined
complete -c pkg -e
# No default file completion — we decide when files make sense
complete -c pkg -f

# ── context helpers ─────────────────────────────────────────────────────────
function __pkg_c_words --description 'Positional words after "pkg", shortcodes expanded'
    set -l t (commandline -xpc 2>/dev/null); or set t (commandline -opc)
    set -e t[1]
    # Expand a leading Shelly shortcode (e.g. -Ra → remove aur)
    if string match -qr -- '^-[A-Z]' "$t[1]"
        set -l a (string sub -s 2 -l 1 -- $t[1])
        set -l s (string sub -s 3 -l 1 -- $t[1])
        set -l map S search I install U upgrade D downgrade M mark N news P list-updates \
            L list B backup T utility Z purify R remove Y sync E update C config K keyring \
            X run A build Q resolve G repo-db
        set -l i (contains -i -- $a $map)
        set -l out
        test -n "$i"; and set out $map[(math $i + 1)]
        switch $s
            case s; set -a out standard
            case a A; set -a out aur
            case f F; set -a out flatpak
            case i I; set -a out appimage
        end
        set t $out $t[2..-1]
    end
    string match -v -- '-*' $t
end

function __pkg_c_cmd
    set -l w (__pkg_c_words)
    echo $w[1]
end

function __pkg_c_has_cmd
    set -l c (__pkg_c_cmd)
    test -n "$c"
end

function __pkg_c_is --description 'True if the current command is one of argv'
    contains -- (__pkg_c_cmd) $argv
end

# ── candidate lists ─────────────────────────────────────────────────────────
function __pkg_c_repo_all;     pacman -Slq 2>/dev/null | LC_ALL=C sort -u; end
function __pkg_c_installed;    pacman -Qq 2>/dev/null; end
# Same split as __pkg_split_installed in functions/pkg.fish: an AUR/local build
# whose name a repo also ships is "Validated By: None", unlike a repo install
function __pkg_c_local_builds
    type -q expac; or return
    set -l native (pacman -Qnq 2>/dev/null)
    for p in (expac -Q '%n\t%V' | string replace -rf '\tNone$' '')
        contains -- $p $native; and echo $p
    end
end
function __pkg_c_inst_repo
    set -l names (pacman -Qnq 2>/dev/null)
    for p in (__pkg_c_local_builds)
        set -e names[(contains -i -- $p $names)]
    end
    printf '%s\n' $names
end
function __pkg_c_inst_aur;     pacman -Qmq 2>/dev/null; __pkg_c_local_builds; end
function __pkg_c_flatpaks
    type -q flatpak; or return
    flatpak list --app --columns=application,name 2>/dev/null
end
function __pkg_c_appimages
    set -l dir ~/Applications
    for f in $dir/*.AppImage
        basename $f .AppImage
    end
end
function __pkg_c_files
    __fish_complete_path (commandline -ct)
end

function __pkg_c_commands
    printf '%s\t%s\n' \
        search 'Search repos, AUR and Flathub' \
        install 'Install packages' \
        remove 'Remove packages' \
        upgrade 'Upgrade everything (or one type)' \
        update 'Update only named AUR/Flatpak packages' \
        list 'List installed packages' \
        list-updates 'Show pending updates' \
        info 'Full details for one package' \
        purify 'Remove orphans, trim caches' \
        repair 'Check Flatpak data, prune leftovers' \
        downgrade 'Install an older cached version' \
        mark 'Change install reason / ignore packages' \
        news 'Arch Linux news' \
        sync 'Refresh package databases' \
        backup 'Save installed packages to a .txt list' \
        restore 'Reinstall from a backup' \
        utility 'pacfiles, owns, files' \
        config 'Edit pkg settings (or pacman/paru)' \
        keyring 'Fix signature errors, manage keys' \
        run 'Launch a Flatpak or AppImage' \
        stop 'Stop a running Flatpak' \
        build 'Build a PKGBUILD with makepkg' \
        resolve 'Package name → package base' \
        repo-db 'Manage a local package repo' \
        help 'Show help'
end

function __pkg_c_types
    printf '%s\t%s\n' \
        standard 'Official Arch + CachyOS repos' \
        aur 'Arch User Repository' \
        flatpak 'Flathub apps' \
        appimage 'AppImages in ~/Applications' \
        all 'Everything'
end

# ── main dispatcher ─────────────────────────────────────────────────────────
function __pkg_complete
    set -l w (__pkg_c_words)
    set -l cmd $w[1]

    # 1) No command yet → commands (and shortcodes if typing a dash)
    if test -z "$cmd"
        __pkg_c_commands
        if string match -q -- '-*' (commandline -ct)
            printf '%s\t%s\n' \
                -Ss 'search standard' -Sa 'search aur' -Sf 'search flatpak' \
                -Is 'install standard' -Ia 'install aur' -If 'install flatpak' \
                -Rs 'remove standard' -Ra 'remove aur' -Rf 'remove flatpak' \
                -Ls 'list standard' -La 'list aur' -Lf 'list flatpak' \
                -U 'upgrade all' -P 'list-updates' -N 'news' -Zs 'purify standard'
        end
        return
    end

    set -l rest $w[2..-1]
    set -l type
    if contains -- "$rest[1]" standard aur flatpak appimage all
        set type $rest[1]
        set -e rest[1]
    end
    set -l nargs (count $rest)

    # 2) Commands that take a type → offer types until one is given
    set -l typed search install remove upgrade update list list-updates info purify sync run
    if contains -- $cmd $typed; and test -z "$type" -a $nargs -eq 0
        __pkg_c_types
        # fall through: some commands also accept names without a type
    end

    # 3) Arguments per command
    switch $cmd
        case install
            switch "$type"
                case standard '' all; __pkg_c_repo_all
                case appimage; __fish_complete_suffix .AppImage
                # aur / flatpak: too many to list — use `pkg search` first
            end
        case remove
            switch "$type"
                case standard; __pkg_c_inst_repo
                case aur; __pkg_c_inst_aur
                case flatpak; __pkg_c_flatpaks
                case appimage; __pkg_c_appimages
                case '' all; __pkg_c_installed
            end
        case update
            switch "$type"
                case aur; __pkg_c_inst_aur
                case flatpak; __pkg_c_flatpaks
            end
        case info
            test $nargs -gt 0; and return
            switch "$type"
                case standard '' all; __pkg_c_repo_all
                case aur; __pkg_c_inst_aur
                case flatpak; __pkg_c_flatpaks
            end
        case run
            switch "$type"
                case appimage; __pkg_c_appimages
                case flatpak '' all; __pkg_c_flatpaks
            end
        case stop
            type -q flatpak; and flatpak ps --columns=application 2>/dev/null
        case downgrade
            __pkg_c_installed
        case resolve
            __pkg_c_repo_all
        case mark
            if test $nargs -eq 0
                printf '%s\t%s\n' explicit 'Mark as installed by you' deps 'Mark as a dependency' \
                    ignore 'Edit IgnorePkg' hold 'Edit HoldPkg' list 'Show ignored/held packages'
            else if contains -- $rest[1] explicit deps dependency
                __pkg_c_installed
            end
        case keyring
            test $nargs -eq 0; and printf '%s\t%s\n' update 'Refresh keyrings, then upgrade' \
                list 'List pacman keys' recv 'Import a key for PKGBUILD sources'
        case utility
            if test $nargs -eq 0
                printf '%s\t%s\n' pacfiles 'Merge .pacnew/.pacsave files' \
                    owns 'Which package owns a file' files 'Files installed by a package'
            else if test "$rest[1]" = files
                __pkg_c_installed
            else if test "$rest[1]" = owns
                __pkg_c_files
            end
        case config
            test $nargs -eq 0; and printf '%s\t%s\n' pkg 'pkg settings (default)' \
                show 'Print settings in effect' pacman 'Edit /etc/pacman.conf' \
                paru 'Edit paru.conf' flatpak 'List Flatpak remotes'
        case repo-db
            if test $nargs -eq 0
                printf '%s\t%s\n' add 'Add packages to a repo db' remove 'Remove from a repo db' list 'List a repo db'
            else
                __pkg_c_files
            end
        case backup restore build
            __pkg_c_files
        case help
            test $nargs -eq 0; and __pkg_c_commands
    end
end

complete -c pkg -a '(__pkg_complete)'

# ── options, only where they apply ──────────────────────────────────────────
complete -c pkg -n '__pkg_c_is search' -l installed  -d 'Only installed packages'
complete -c pkg -n '__pkg_c_is search list' -l explicit -d 'Only packages you installed yourself'
complete -c pkg -n '__pkg_c_is search list' -l depends  -d 'Only packages installed as dependencies'
complete -c pkg -n '__pkg_c_is search list' -l names-only -d 'Plain names, one per line'
complete -c pkg -n '__pkg_c_is search' -l detail -d 'Full details for one exact package'
complete -c pkg -n '__pkg_c_is info' -l installed -d 'Show the installed copy'
complete -c pkg -n '__pkg_c_is remove' -l cascade -d 'Also remove deps nothing else needs'
complete -c pkg -n '__pkg_c_is purify' -l orphans -d 'Remove orphaned packages'
complete -c pkg -n '__pkg_c_is purify' -l cache   -d 'Trim package caches'
complete -c pkg -n '__pkg_c_is purify' -l check   -d 'List missing package files'
complete -c pkg -n '__pkg_c_is build' -l install  -d 'Install after building'
complete -c pkg -n __pkg_c_has_cmd -s n -l no-confirm -d 'Skip prompts (not for AUR)'
complete -c pkg -s h -l help -d 'Show help'
complete -c pkg -n '__pkg_c_is search' -l limit -x -d 'Show the top N results'
complete -c pkg -n '__pkg_c_is search' -l all      -d 'Every result, scrollable in less'
