# ~/.config/fish/functions/pkg.fish
# Shelly-style front end for pacman + paru + flatpak (+ simple AppImage handling).
#
#   pkg <command> [standard|aur|flatpak|appimage|all] [options] [args...]
#   pkg -<Action><type> [args...]          (Shelly shortcodes, e.g. -Ss, -Ia, -Rf)
#   pkg <words...>                          (bare query: search repos+AUR, pick to install)

# ── settings ────────────────────────────────────────────────────────────────
# Defaults live here; override them in ~/.config/pkg/pkg.conf (pkg config).

function __pkg_conf_path
    set -l base $XDG_CONFIG_HOME
    test -z "$base"; and set base ~/.config
    echo $base/pkg/pkg.conf
end

function __pkg_default_conf
    echo "# pkg configuration — key = value, # starts a comment."
    echo "# Delete or comment out a line to go back to its default."
    echo
    echo "# Where 'pkg backup' saves lists when no path is given"
    echo "backup_dir = ~"
    echo
    echo "# Keep only the newest N automatic backups in backup_dir (0 = keep all)"
    echo "backup_keep = 0"
    echo
    echo "# AUR helper: paru or yay"
    echo "aur_helper = paru"
    echo
    echo "# Editor for 'pkg config' and 'pkg mark ignore|hold'"
    echo "editor = fresh"
    echo
    echo "# Where AppImages are kept"
    echo "appimage_dir = ~/Applications"
    echo
    echo "# Old versions of each package kept by 'pkg purify --cache' (for downgrades)"
    echo "cache_keep = 2"
    echo
    echo "# Flatpak remote used for installs"
    echo "flatpak_remote = flathub"
    echo
    echo "# Flatpak installation: system (shared, needs sudo) or user (your home only)."
    echo "# For 'user', add the remote for your user once:"
    echo "#   flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo"
    echo "flatpak_installation = system"
    echo
    echo "# How many top search results to show (0 = all). Override with --limit N / --all"
    echo "search_limit = 25"
    echo
    echo "# Include Flatpaks in a plain 'pkg upgrade': yes or no"
    echo "upgrade_flatpak = yes"
end

function __pkg_load_config
    # Defaults
    set -g __pkg_helper paru
    set -g __pkg_editor fresh
    set -g __pkg_appdir ~/Applications
    set -g __pkg_keep 2
    set -g __pkg_backup_dir ~
    set -g __pkg_backup_keep 0
    set -g __pkg_fp_remote flathub
    set -g __pkg_fp_installation system
    set -g __pkg_upgrade_flatpak yes
    set -g __pkg_search_limit 25

    set -l conf (__pkg_conf_path)
    test -f $conf; or return 0

    set -l n 0
    for line in (cat $conf)
        set n (math $n + 1)
        set line (string replace -r '\s*#.*$' '' -- $line | string trim)
        test -z "$line"; and continue
        set -l kv (string split -m1 = -- $line)
        if test (count $kv) -ne 2
            echo "pkg.conf:$n: expected 'key = value'" >&2
            continue
        end
        set -l key (string trim -- $kv[1])
        set -l val (string trim -- $kv[2] | string trim -c '"\'')
        set val (string replace -r '^~' $HOME -- $val)

        switch $key
            case backup_dir;   set -g __pkg_backup_dir $val
            case appimage_dir; set -g __pkg_appdir $val
            case editor;       set -g __pkg_editor $val
            case flatpak_remote; set -g __pkg_fp_remote $val
            case aur_helper
                if contains -- $val paru yay
                    set -g __pkg_helper $val
                else
                    echo "pkg.conf:$n: aur_helper must be paru or yay" >&2
                end
            case search_limit
                if string match -qr '^[0-9]+$' -- $val
                    set -g __pkg_search_limit $val
                else
                    echo "pkg.conf:$n: search_limit must be a whole number" >&2
                end
            case cache_keep backup_keep
                if string match -qr '^[0-9]+$' -- $val
                    test $key = cache_keep; and set -g __pkg_keep $val
                    test $key = backup_keep; and set -g __pkg_backup_keep $val
                else
                    echo "pkg.conf:$n: $key must be a whole number" >&2
                end
            case flatpak_installation
                if contains -- $val system user
                    set -g __pkg_fp_installation $val
                else
                    echo "pkg.conf:$n: flatpak_installation must be system or user" >&2
                end
            case upgrade_flatpak
                if contains -- $val yes no
                    set -g __pkg_upgrade_flatpak $val
                else
                    echo "pkg.conf:$n: upgrade_flatpak must be yes or no" >&2
                end
            case '*'
                echo "pkg.conf:$n: unknown setting '$key'" >&2
        end
    end
end

# ── helpers ─────────────────────────────────────────────────────────────────
function __pkg_head
    set_color --bold cyan; echo "── $argv ──"; set_color normal
end

function __pkg_has_flatpak
    type -q flatpak
end

function __pkg_need --description 'Fail nicely if a tool is missing'
    if not type -q $argv[1]
        echo "pkg: '$argv[1]' not found — install it with: pkg install $argv[2] $argv[3]" >&2
        return 1
    end
end

function __pkg_help_text
    echo "pkg — Shelly-style front end for pacman, paru and flatpak"
    echo
    echo "#USAGE"
    echo "  pkg <command> [type] [options] [args]"
    echo "  pkg <words…>                   search repos + AUR, pick a result to install"
    echo "  pkg -<Action><type> [args]     Shelly shortcodes, e.g. pkg -Ss spotify"
    echo
    echo "#TYPES  (optional, right after the command — leave out for everything)"
    echo "  standard   official Arch + CachyOS repos"
    echo "  aur        Arch User Repository (built locally via paru)"
    echo "  flatpak    Flathub"
    echo "  appimage   .AppImage files in ~/Applications"
    echo
    echo "#FIND & INSPECT"
    echo "  search [type] <words…>         every word must match; AUR sorted by popularity"
    echo "      --installed                only installed packages"
    echo "      --explicit                 only packages you installed yourself"
    echo "      --depends                  only packages pulled in as dependencies"
    echo "      --names-only               plain names, one per line (for scripts/pipes)"
    echo "      --detail                   full details for one exact package name"
    echo "      --limit N                  show the top N results (default 25, see pkg config)"
    echo "      --all                      every result, scrollable in less (q to quit)"
    echo "  list [type]                    installed packages"
    echo "      --explicit · --depends · --names-only"
    echo "  info [type] <pkg>              full details for one package"
    echo "      --installed                read the installed copy instead of the repo"
    echo "  list-updates [type]            pending updates — changes nothing"
    echo "  news                           Arch Linux news"
    echo "  utility owns <file>            which package installed a file"
    echo "  utility files <pkg>            files a package installed"
    echo "  resolve <pkg…>                 package name → package base"
    echo
    echo "#INSTALL & REMOVE"
    echo "  install [type] <pkg…>          appimage: give the path to the .AppImage"
    echo "  remove [type] <pkg…>"
    echo "      --cascade                  also remove dependencies nothing else needs"
    echo "  upgrade [type]                 full system upgrade, then Flatpaks"
    echo "  update aur|flatpak <pkg…>      update only the named packages"
    echo "  downgrade <pkg…>               install an older cached version"
    echo "  build [dir|PKGBUILD]           build a package with makepkg"
    echo "      --install                  install it after building"
    echo
    echo "#MAINTENANCE"
    echo "  purify [type]                  remove orphans (default)"
    echo "      --orphans                  packages nothing depends on anymore"
    echo "      --cache                    trim package caches (keeps 2 versions)"
    echo "      --check                    list missing package files"
    echo "  repair                         check Flatpak data, prune leftovers nothing uses"
    echo "  mark explicit|deps <pkg…>      change why a package counts as installed"
    echo "  mark ignore|hold|list          edit/show IgnorePkg & HoldPkg"
    echo "  sync [type]                    refresh package databases"
    echo "  keyring update|list|recv <id>  fix signature errors / manage keys"
    echo "  utility pacfiles               merge .pacnew / .pacsave config files"
    echo "  backup [file]                  save installed packages to a .txt list (→ backup_dir)"
    echo "  restore <file>                 reinstall from a backup"
    echo "  config                         edit pkg's own settings (~/.config/pkg/pkg.conf)"
    echo "  config show                    print the settings in effect"
    echo "  config pacman|paru|flatpak     edit pacman.conf / paru.conf, list Flatpak remotes"
    echo "  run [type] <app>               launch a Flatpak or AppImage"
    echo "  stop <app>                     stop a running Flatpak"
    echo "  repo-db add|remove|list <db>   manage a local package repo"
    echo
    echo "#GLOBAL OPTIONS"
    echo "  -n, --no-confirm               skip prompts (avoid for AUR — skips PKGBUILD review)"
    echo "  -h, --help                     this page · pkg <command> --help for one command"
    echo
    echo "#SHORTCODES   -<Action><type>, type: s standard · a aur · f flatpak · i appimage · x all"
    echo "  -S search    -I install   -R remove    -U upgrade   -E update    -L list"
    echo "  -P list-updates           -Z purify    -D downgrade -M mark      -N news"
    echo "  -Y sync      -B backup    -T utility   -C config    -K keyring   -X run"
    echo "  -A build     -Q resolve   -G repo-db"
    echo
    echo "#EXAMPLES"
    echo "  pkg install aur zen-browser-bin"
    echo "  pkg search flatpak obs"
    echo "  pkg search standard --installed --explicit qt"
    echo "  pkg remove standard --cascade foo"
    echo "  pkg list aur --names-only"
    echo "  pkg purify --orphans --cache"
    echo "  pkg -Rf org.gimp.GIMP"
end

function __pkg_help --argument-names cmd
    set -l lines (__pkg_help_text)

    # pkg <command> --help → that command's entry, its options and examples
    if test -n "$cmd"; and not contains -- $cmd help -h --help '-?'
        set -l out
        set -l on 0
        for l in $lines
            if string match -qr -- "^  $cmd( |\$)" $l
                set on 1
                set -a out $l
            else if test $on -eq 1; and string match -qr -- '^      ' $l
                set -a out $l
            else
                set on 0
            end
        end
        if test (count $out) -eq 0
            echo "pkg: no help for '$cmd' — see pkg --help" >&2
            return 1
        end
        set_color --bold; echo "pkg $cmd"; set_color normal
        printf '%s\n' $out
        set -l ex (string match -- "  pkg $cmd *" $lines)
        if test (count $ex) -gt 0
            echo; set_color --bold; echo Examples; set_color normal
            printf '%s\n' $ex
        end
        return 0
    end

    # Full page: headings marked with # get bold/colour
    for l in $lines
        if string match -q -- '#*' $l
            set_color --bold yellow
            echo (string sub -s 2 -- $l)
            set_color normal
        else
            echo $l
        end
    end
end

# Turn a Shelly shortcode (e.g. -Ss, -Ra, -U) into command + type words
function __pkg_shortcode
    set -l code (string sub -s 2 -- $argv[1])
    set -l action (string sub -l 1 -- $code)
    set -l sel (string sub -s 2 -l 1 -- $code)
    set -l mods (string sub -s 3 -- $code)

    set -l cmd
    switch $action
        case S; set cmd search
        case I; set cmd install
        case U; set cmd upgrade
        case D; set cmd downgrade
        case M; set cmd mark
        case N; set cmd news
        case P; set cmd list-updates
        case L; set cmd list
        case B; set cmd backup
        case T; set cmd utility
        case Z; set cmd purify
        case R; set cmd remove
        case Y; set cmd sync
        case E; set cmd update
        case C; set cmd config
        case K; set cmd keyring
        case X; set cmd run
        case A; set cmd build
        case Q; set cmd resolve
        case G; set cmd repo-db
        case '*'
            echo "pkg: unknown shortcode '$argv[1]'" >&2
            return 1
    end

    set -l type
    switch $sel
        case s; set type standard
        case a A; set type aur
        case f F; set type flatpak
        case i I; set type appimage
        case x; set type all
        case h; set type --help
        case ''
        case '*'
            # Standalone actions (downgrade, resolve, repo-db…) take no type
            set mods $sel$mods
    end

    if test -n "$mods"
        echo "pkg: note — shortcode modifiers '$mods' are ignored; use long options" >&2
    end
    echo $cmd
    test -n "$type"; and echo $type
    return 0
end


# ── table output (Shelly-style) ─────────────────────────────────────────────
# argv[1] = header row, argv[2..] = data rows. Fields are tab-separated.
# Field 1 of every row is a flag: 1 = installed (name shown in green),
# 2 = installed, but from another source than the one searched (magenta;
# $__pkg_alt_note says which).
function __pkg_table
    set -l header (string split \t -- $argv[1])
    set -e header[1]
    set -l ncol (count $header)
    set -l rows (string match -v -- "" $argv[2..-1])   # drop blank lines
    set -l n (count $rows)

    if test $n -eq 0
        set -q __pkg_names_only; or echo "No results."
        return 0
    end

    # Searches show the top N rows (lists and --names-only show everything)
    set -l page_note
    if set -q __pkg_paging; and not set -q __pkg_names_only; and test $__pkg_limit -gt 0 -a $n -gt $__pkg_limit
        set rows $rows[1..$__pkg_limit]
        set -l order "best matches first"
        set -q __pkg_by_popularity; and set order "most popular first"
        set page_note "Top $__pkg_limit of $n matches ($order) · --all for everything"
    end
    set -l total_n $n
    set n (count $rows)

    # --names-only: just the name column, one per line, no table
    if set -q __pkg_names_only
        set -l nf 2
        set -q __pkg_nf; and set nf $__pkg_nf   # flatpak uses the App ID column
        string split --allow-empty -f$nf \t -- $rows
        return 0
    end
    if test $ncol -gt 7
        echo "pkg: table supports at most 7 columns" >&2
        return 1
    end

    # Work column-by-column (one builtin call per column, not per cell)
    set -l flags (string split --allow-empty -f1 \t -- $rows)
    set -l idx (seq $ncol)
    set -l widths
    set -l c1; set -l c2; set -l c3; set -l c4; set -l c5; set -l c6; set -l c7
    for i in $idx
        set -l c (string split --allow-empty -f(math $i + 1) \t -- $rows)
        set -l w (math max (string join , (string length -V -- $header[$i] $c)))
        set widths[$i] $w
        set c$i $c
    end

    # Keep descriptions compact (max 60), like Shelly
    for i in $idx
        if test "$header[$i]" = Description -a $widths[$i] -gt 60
            set widths[$i] 60
        end
    end

    # Shrink the last column (description) to fit the terminal
    set -l term $COLUMNS
    test -z "$term"; and set term 120
    set -l total (math $ncol \* 3 + 1 + (string join + $widths))
    if test $total -gt $term
        # a) shrink the description, but keep it readable (≥ 30)
        set -l over (math $total - $term)
        set -l cut (math "min($over, max(0, $widths[-1] - 30))")
        set widths[-1] (math $widths[-1] - $cut)
        set total (math $total - $cut)
        # b) still too wide: trim the widest other column, one char at a time,
        #    never below its header (long git versions are the usual culprit)
        set -l mins
        for i in $idx
            set mins[$i] (math "max(8, "(string length -- $header[$i])")")
        end
        while test $total -gt $term
            set -l wi 0; set -l ww 0
            for i in (seq (math $ncol - 1))
                if test $widths[$i] -gt $mins[$i] -a $widths[$i] -gt $ww
                    set wi $i; set ww $widths[$i]
                end
            end
            test $wi -eq 0; and break
            set widths[$wi] (math $widths[$wi] - 1)
            set total (math $total - 1)
        end
        # c) last resort: description down to 12
        if test $total -gt $term
            set widths[-1] (math "max(12, $widths[-1] - ($total - $term))")
        end
    end

    # Truncate + pad whole columns at once
    for i in $idx
        set -l name c$i
        set $name (string pad -r -w $widths[$i] -- (string shorten -m $widths[$i] -- $$name))
    end
    # Installed rows: name in green
    set -l green (set_color green); set -l magenta (set_color magenta); set -l off (set_color normal)
    for k in (seq $n)
        test "$flags[$k]" = 1; and set c1[$k] "$green$c1[$k]$off"
        test "$flags[$k]" = 2; and set c1[$k] "$magenta$c1[$k]$off"
    end

    set -l segs
    for w in $widths
        set -a segs (string repeat -n (math $w + 2) ─)
    end
    set -l fmt "│"(string repeat -n $ncol ' %s │')"\n"
    set -l yellow (set_color yellow)
    set -l hdr
    for i in $idx
        set -a hdr "$yellow"(string pad -r -w $widths[$i] -- $header[$i])"$off"
    end

    echo "┌"(string join ┬ $segs)"┐"
    printf $fmt $hdr
    echo "├"(string join ┼ $segs)"┤"
    for k in (seq $n)
        printf $fmt $c1[$k] $c2[$k] $c3[$k] $c4[$k] $c5[$k] $c6[$k] $c7[$k]
    end
    echo "└"(string join ┴ $segs)"┘"

    set -l noun packages
    test $total_n -eq 1; and set noun package
    if test -n "$page_note"
        printf '%s' $page_note
    else
        printf 'Total: %s %s' $total_n $noun
    end
    if contains -- 1 $flags
        printf '%s  (green = installed)%s' $green $off
    end
    if contains -- 2 $flags; and set -q __pkg_alt_note
        printf '%s  (magenta = %s)%s' $magenta $__pkg_alt_note $off
    end
    echo
end

function __pkg_mib
    LC_NUMERIC=C printf '%.2f MiB' (math "$argv[1] / 1048576")
end

# Name-prefix matches first, then alphabetical (like Shelly)
function __pkg_rank --argument-names term
    set -l pre; set -l rest
    while read -l row
        set -l name (string split -f2 \t -- $row)
        if string match -qi -- "$term*" $name
            set -a pre $row
        else
            set -a rest $row
        end
    end
    test (count $pre) -gt 0; and printf '%s\n' $pre | LC_ALL=C sort -t \t -k2,2
    test (count $rest) -gt 0; and printf '%s\n' $rest | LC_ALL=C sort -t \t -k2,2
end

# True if every search word appears (case-insensitive) in the given text
function __pkg_match_all --argument-names text
    for t in $argv[2..-1]
        string match -qi -- "*$t*" "$text"; or return 1
    end
    return 0
end

# Longest search word: narrowest query for APIs that only take one term
function __pkg_longest
    set -l best $argv[1]
    for t in $argv
        test (string length -- $t) -gt (string length -- $best); and set best $t
    end
    echo $best
end

# Split installed packages by where the installed copy came from:
#   __pkg_inst_repo   installed from a sync repo
#   __pkg_inst_local  AUR / locally built
# pacman -Qn/-Qm only compare names, so an AUR build counts as a repo package
# as soon as a repo ships the same name. The installed copy tells them apart:
# a repo install is validated by checksum or signature, a makepkg build by
# nothing ("Validated By: None").
function __pkg_split_installed
    set -g __pkg_inst_repo (pacman -Qnq)
    set -g __pkg_inst_local (pacman -Qmq)
    type -q expac; or return 0
    for p in (expac -Q '%n\t%V' | string replace -rf '\tNone$' '')
        if set -l i (contains -i -- $p $__pkg_inst_repo)
            set -e __pkg_inst_repo[$i]
            set -a __pkg_inst_local $p
        end
    end
end

function __pkg_search_repo
    if not type -q expac
        echo "pkg: install 'expac' for table output (pkg install standard expac)" >&2
        $__pkg_helper -Ss --repo $argv
        return
    end
    __pkg_split_installed
    set -l seen
    set -l rows
    # expac lists repos in pacman.conf priority order → first hit wins
    for line in (expac -Ss '%r\t%n\t%v\t%m\t%d' $argv)
        set -l f (string split \t -- $line)
        contains -- $f[2] $seen; and continue
        __pkg_match_all "$f[2] $f[5]" $argv; or continue   # every word must match, like pacman
        set -a seen $f[2]
        set -l flag 0
        if contains -- $f[2] $__pkg_inst_repo
            set flag 1
        else if contains -- $f[2] $__pkg_inst_local
            set flag 2
        end
        set -a rows (string join \t $flag $f[2] $f[1] $f[3] (__pkg_mib $f[4]) "$f[5]")
    end
    set -g __pkg_alt_note "installed as AUR/local build"
    __pkg_table (string join \t - Name Repository Version Size Description) \
        (printf '%s\n' $rows | __pkg_rank $argv[1])
    set -e __pkg_alt_note
end

function __pkg_search_aur
    # Query the AUR web API directly: gives maintainer + last-updated, which paru's output lacks
    if not type -q jq
        echo "pkg: install 'jq' for maintainer/updated columns (pkg install standard jq)" >&2
        __pkg_search_aur_paru $argv
        return
    end
    set -l json (curl -fsS --get --data-urlencode "arg="(__pkg_longest $argv) \
        'https://aur.archlinux.org/rpc/?v=5&type=search&by=name-desc' 2>/dev/null)
    if test $status -ne 0
        echo "pkg: AUR API unreachable — falling back to paru" >&2
        __pkg_search_aur_paru $argv
        return
    end
    set -l err (printf '%s' $json | jq -r 'select(.type == "error") | .error')
    if test -n "$err"
        echo "pkg: AUR says: $err" >&2
        return 1
    end

    __pkg_split_installed
    set -l rows
    for line in (printf '%s' $json | jq -r '.results[] | [
            .Name,
            .Version,
            (.Maintainer // "ORPHAN"),
            (.LastModified | strftime("%Y-%m-%d")),
            (.NumVotes | tostring),
            (if .OutOfDate then "1" else "0" end),
            (.Description // "" | gsub("\t"; " ")),
            (.Popularity | tostring)
        ] | @tsv')
        set -l f (string split \t -- $line)
        __pkg_match_all "$f[1] $f[7]" $argv; or continue
        set -l flag 0
        if contains -- $f[1] $__pkg_inst_local
            set flag 1
        else if contains -- $f[1] $__pkg_inst_repo
            set flag 2
        end
        set -l ver $f[2]
        test "$f[6]" = 1; and set ver "$ver (outdated)"
        # Field 8 (popularity) is only used for sorting; the table shows 6 columns
        set -a rows (string join \t $flag $f[1] $ver $f[3] $f[4] $f[5] "$f[7]" $f[8])
    end
    # AUR "Popularity" weights recent votes and decays old ones (what Shelly sorts by);
    # total votes break ties
    set -g __pkg_by_popularity 1
    set -g __pkg_alt_note "installed from a repo"
    __pkg_table (string join \t - Name Version Maintainer Updated Votes Description) \
        (printf '%s\n' $rows | LC_ALL=C sort -t \t -k8,8gr -k6,6nr -k2,2)
    set -e __pkg_by_popularity __pkg_alt_note
end

function __pkg_search_aur_paru
    set -l rows
    set -l cur
    # paru -Ss output: "aur/name ver [+votes ~pop] [Installed] [Out-of-date: …]" + indented description
    for line in ($__pkg_helper -Ss --aur --color=never $argv 2>/dev/null)
        if set -l m (string match -r '^aur/(\S+) (\S+) \[\+(\d+) ~[\d.]+\](.*)$' -- $line)
            set -l flag 0
            string match -qi '*installed*' -- $m[5]; and set flag 1
            set -l ver $m[3]
            string match -qi '*out-of-date*' -- $m[5]; and set ver "$ver (outdated)"
            set cur $flag $m[2] aur $ver $m[4]
        else if test (count $cur) -gt 0
            set -l desc (string trim -- $line)
            __pkg_match_all "$cur[2] $desc" $argv; and set -a rows (string join \t $cur $desc)
            set cur
        end
    end
    __pkg_table (string join \t - Name Repository Version Votes Description) \
        (printf '%s\n' $rows | LC_ALL=C sort -t \t -k5,5nr -k2,2)
end

function __pkg_search_flatpak
    set -l installed (flatpak list --app --columns=application 2>/dev/null)
    set -l rows
    for line in (flatpak search --columns=name,application,version,remotes,description (__pkg_longest $argv) 2>/dev/null)
        set -l f (string split \t -- $line)
        test (count $f) -lt 5; and continue
        __pkg_match_all "$f[1] $f[2] $f[5]" $argv; or continue
        set -l flag 0
        contains -- $f[2] $installed; and set flag 1
        set -a rows (string join \t $flag $f[1] $f[2] $f[3] $f[4] "$f[5]")
    end
    set -g __pkg_nf 3
    __pkg_table (string join \t - Name "App ID" Version Remote Description) \
        (printf '%s\n' $rows | __pkg_rank $argv[1])
    set -e __pkg_nf
end

# Installed packages as a table, optionally filtered by search words.
# argv: type (standard|aur|''), filter (explicit|depends|''), words...
function __pkg_installed --argument-names type filter
    set -l words $argv[3..-1]
    set -l q Q
    switch "$filter"
        case explicit; set q {$q}e
        case depends; set q {$q}d
    end
    set -l names (pacman -{$q}q)
    # standard/aur by where the installed copy came from, not by name alone
    if contains -- "$type" standard aur
        __pkg_split_installed
        set -l local
        for p in $__pkg_inst_local
            if set -l i (contains -i -- $p $names)
                set -e names[$i]
                set -a local $p
            end
        end
        test "$type" = aur; and set names (string join \n -- $local | LC_ALL=C sort | string match -v '')
    end

    if not type -q expac
        echo "pkg: install 'expac' for table output (pkg install standard expac)" >&2
        for w in $words
            set names (string match -i -- "*$w*" $names)
        end
        printf '%s\n' $names
        return
    end

    set -l lines (expac -Q '%n\t%v\t%m\t%d' $names)
    for w in $words          # every word must appear in name or description
        set lines (string match -i -- "*$w*" $lines)
    end
    set -l rows (printf '%s\n' $lines | string match -v '' | \
        LC_ALL=C awk -F '\t' '{ printf "0\t%s\t%s\t%.2f MiB\t%s\n", $1, $2, $3 / 1048576, $4 }')
    if test (count $words) -gt 0
        set rows (printf '%s\n' $rows | __pkg_rank $words[1])
    end
    __pkg_table (string join \t - Name Version Size Description) $rows
end

function __pkg_installed_flatpak
    set -l rows
    for line in (flatpak list --app --columns=name,application,version,origin 2>/dev/null)
        __pkg_match_all "$line" $argv; or continue
        set -a rows (string join \t 0 $line)
    end
    set -g __pkg_nf 3
    __pkg_table (string join \t - Name "App ID" Version Remote) $rows
    set -e __pkg_nf
end

# Full details for one exact package
function __pkg_info --argument-names type name installed
    if test -z "$name"
        echo "pkg: give one exact package name" >&2
        return 1
    end
    switch "$type"
        case flatpak
            flatpak info $name 2>/dev/null; or flatpak remote-info $__pkg_fp_remote $name
        case aur
            $__pkg_helper -Si --aur $name
        case standard
            if test "$installed" = 1
                pacman -Qi $name
            else
                pacman -Si $name
            end
        case '*'
            if test "$installed" = 1
                pacman -Qi $name
            else
                $__pkg_helper -Si $name
            end
    end
end

# Pending updates as one table. argv: which sources (standard aur flatpak)
function __pkg_list_updates
    set -l rows
    if contains standard $argv
        if __pkg_need checkupdates standard pacman-contrib
            for line in (checkupdates 2>/dev/null)
                set -l m (string match -r '^(\S+) (\S+) -> (\S+)' -- $line); or continue
                set -a rows (string join \t 0 $m[2] $m[3] $m[4] standard)
            end
        end
    end
    if contains aur $argv
        for line in ($__pkg_helper -Qua --color=never 2>/dev/null)
            set -l m (string match -r '^(\S+) (\S+) -> (\S+)' -- $line); or continue
            set -l src aur
            string match -q '*ignored*' -- $line; and set src "aur (ignored)"
            set -a rows (string join \t 0 $m[2] $m[3] $m[4] $src)
        end
    end
    if contains flatpak $argv; and __pkg_has_flatpak
        set -l cur_ids; set -l cur_vers
        for line in (flatpak list --columns=application,version 2>/dev/null)
            set -l f (string split \t -- $line)
            set -a cur_ids $f[1]
            set -a cur_vers "$f[2]"
        end
        for line in (flatpak remote-ls --updates --columns=application,version 2>/dev/null)
            set -l f (string split \t -- $line)
            set -l cur '?'
            if set -l i (contains -i -- $f[1] $cur_ids)
                test -n "$cur_vers[$i]"; and set cur $cur_vers[$i]
            end
            set -l new "$f[2]"
            test -z "$new"; and set new '(new build)'
            set -a rows (string join \t 0 $f[1] $cur $new flatpak)
        end
    end

    if test (count $rows) -eq 0
        echo "Everything is up to date."
        return 0
    end
    __pkg_table (string join \t - Name Current New Source) $rows
end

function __pkg_do_search --argument-names type filter installed detail
    set argv $argv[5..-1]
    if test $detail -eq 1
        __pkg_info "$type" $argv[1] $installed
        return
    end
    if test $installed -eq 1
        switch "$type"
            case flatpak
                __pkg_installed_flatpak $argv
            case appimage
                ls -1 $__pkg_appdir/*.AppImage 2>/dev/null | string match -ie -- "$argv[1]"
            case standard aur
                __pkg_installed $type "$filter" $argv
            case '*'
                __pkg_installed '' "$filter" $argv
        end
        return
    end
    switch "$type"
        case standard
            __pkg_search_repo $argv
        case aur
            __pkg_search_aur $argv
        case flatpak
            __pkg_search_flatpak $argv
        case appimage
            echo "pkg: no AppImage catalog — download the .AppImage, then: pkg install appimage <file>" >&2
            return 1
        case '*'
            __pkg_head Repos; __pkg_search_repo $argv
            echo; __pkg_head AUR; __pkg_search_aur $argv
            if __pkg_has_flatpak
                echo; __pkg_head Flathub; __pkg_search_flatpak $argv
            end
    end
end

# ── main ────────────────────────────────────────────────────────────────────
function pkg --description 'Shelly-style wrapper around pacman, paru and flatpak'
    __pkg_load_config
    set -l h $__pkg_helper
    set -l fs --$__pkg_fp_installation   # --system / --user for flatpak changes

    # Shortcode mode
    if string match -qr -- '^-[A-Z]' "$argv[1]"
        set -l expanded (__pkg_shortcode $argv[1]); or return 1
        set argv $expanded $argv[2..-1]
    end

    if test (count $argv) -eq 0
        __pkg_help
        return 0
    end

    set -l cmd $argv[1]
    set -e argv[1]

    if contains -- $cmd -h --help '-?' help
        __pkg_help $argv[1]
        return 0
    end

    # Pull out options we understand, wherever they appear
    set -l nc_pac        # --noconfirm for pacman/paru
    set -l nc_fp         # -y for flatpak
    set -l cascade 0
    set -l orphans 0
    set -l cache 0
    set -l check 0
    set -l install_built 0
    set -l filter        # explicit | depends
    set -l installed 0
    set -l detail 0
    set -l want_help 0
    set -e __pkg_names_only
    set -e __pkg_paging
    set -g __pkg_limit $__pkg_search_limit
    set -l rest
    set -l pending      # option waiting for its value (--limit N)
    for a in $argv
        if test -n "$pending"
            if string match -qr '^[0-9]+$' -- $a
                set -g __pkg_limit $a
            else
                echo "pkg: --$pending needs a number" >&2
                return 1
            end
            set pending
            continue
        end
        switch $a
            case --all
                set -g __pkg_limit 0
            case --limit
                set pending limit
            case '--limit=*'
                set -g __pkg_limit (string split -f2 = -- $a)
            case -n --no-confirm
                set nc_pac --noconfirm
                set nc_fp -y
            case --cascade
                set cascade 1
            case --orphans
                set orphans 1
            case --cache
                set cache 1
            case --check
                set check 1
            case --install
                set install_built 1
            case --explicit
                set filter explicit
                set installed 1
            case --depends
                set filter depends
                set installed 1
            case --installed
                set installed 1
            case --names-only
                set -g __pkg_names_only 1
            case --detail --info
                set detail 1
            case -h --help '-?'
                set want_help 1
            case '--*'
                # Search/list/info only take the options above — catch typos and old flags
                if contains -- $cmd search s list ls info
                    echo "pkg: unknown option '$a' for $cmd — see pkg $cmd --help" >&2
                    return 1
                end
                set -a rest $a
            case '*'
                set -a rest $a
        end
    end
    set argv $rest

    if test $want_help -eq 1
        __pkg_help $cmd
        return 0
    end

    # Optional type word
    set -l type
    if contains -- "$argv[1]" standard aur flatpak appimage all
        set type $argv[1]
        set -e argv[1]
    end
    test "$type" = all; and set type ''

    set -l scope
    switch "$type"
        case standard; set scope --repo
        case aur; set scope --aur
    end

    switch $cmd
        # ── search ──────────────────────────────────────────────────────────
        case info
            __pkg_info "$type" $argv[1] $installed

        case search s
            set -g __pkg_paging 1
            # --all on a terminal: open in less (scroll with arrows/PgUp/PgDn, / to search, q to quit)
            if test $__pkg_limit -eq 0; and isatty stdout; and not set -q __pkg_names_only
                __pkg_do_search "$type" "$filter" $installed $detail $argv | less -RFX
            else
                __pkg_do_search "$type" "$filter" $installed $detail $argv
            end

        # ── install ─────────────────────────────────────────────────────────
        case install i
            switch "$type"
                case flatpak
                    for a in $argv
                        if string match -q -- '*.flatpakref' $a; or string match -q -- '*.flatpak' $a
                            flatpak install $fs $nc_fp $a
                        else
                            flatpak install $fs $nc_fp $__pkg_fp_remote $a
                        end
                    end
                case appimage
                    mkdir -p $__pkg_appdir ~/.local/share/applications
                    for f in $argv
                        if not test -f $f
                            echo "pkg: '$f' is not a file" >&2
                            continue
                        end
                        set -l name (basename $f .AppImage)
                        set -l dest $__pkg_appdir/(basename $f)
                        mv $f $dest; and chmod +x $dest
                        printf '[Desktop Entry]\nType=Application\nName=%s\nExec=%s\nTerminal=false\nCategories=Utility;\n' \
                            $name $dest > ~/.local/share/applications/appimage-$name.desktop
                        echo "Installed $name → $dest"
                    end
                case '*'
                    $h -S $scope $nc_pac $argv
            end

        # ── remove ──────────────────────────────────────────────────────────
        case remove rm
            switch "$type"
                case flatpak
                    flatpak uninstall $fs $nc_fp $argv
                    and test $cascade -eq 1
                    and flatpak uninstall $fs $nc_fp --unused
                case appimage
                    for n in $argv
                        set -l files $__pkg_appdir/$n*.AppImage
                        if test (count $files) -eq 0
                            echo "pkg: no AppImage matching '$n' in $__pkg_appdir" >&2
                            continue
                        end
                        for f in $files
                            set -l name (basename $f .AppImage)
                            rm -i $f
                            rm -f ~/.local/share/applications/appimage-$name.desktop
                        end
                    end
                case '*'
                    if test $cascade -eq 1
                        $h -Rs $nc_pac $argv
                    else
                        $h -R $nc_pac $argv
                    end
            end

        # ── upgrade (everything, or one type) ───────────────────────────────
        case upgrade up
            switch "$type"
                case flatpak
                    flatpak update $fs $nc_fp
                case standard aur
                    $h -Syu $scope $nc_pac
                case appimage
                    echo "pkg: AppImages update themselves or need a fresh download" >&2
                case '*'
                    $h -Syu $nc_pac
                    and test "$__pkg_upgrade_flatpak" = yes
                    and __pkg_has_flatpak
                    and flatpak update $fs $nc_fp
            end

        # ── update (selected packages only) ─────────────────────────────────
        case update
            switch "$type"
                case flatpak
                    flatpak update $fs $nc_fp $argv
                case aur
                    $h -S --aur $nc_pac $argv
                case '*'
                    echo "pkg: updating single repo packages is a partial upgrade, which Arch doesn't support" >&2
                    echo "       (it can break shared libraries). Run 'pkg upgrade standard' instead." >&2
                    return 1
            end

        # ── list installed ──────────────────────────────────────────────────
        case list ls
            switch "$type"
                case standard aur
                    __pkg_installed $type "$filter"
                case flatpak
                    __pkg_installed_flatpak
                case appimage
                    ls -1 $__pkg_appdir/*.AppImage 2>/dev/null; or echo "No AppImages in $__pkg_appdir"
                case '*'
                    set -q __pkg_names_only; or __pkg_head Repos
                    __pkg_installed standard "$filter"
                    set -q __pkg_names_only; or begin; echo; __pkg_head AUR; end
                    __pkg_installed aur "$filter"
                    if __pkg_has_flatpak; and test -z "$filter"
                        set -q __pkg_names_only; or begin; echo; __pkg_head Flatpak; end
                        __pkg_installed_flatpak
                    end
            end

        # ── list-updates (read only) ────────────────────────────────────────
        case list-updates
            switch "$type"
                case standard aur flatpak
                    __pkg_list_updates $type
                case '*'
                    __pkg_list_updates standard aur flatpak
            end

        # ── purify ──────────────────────────────────────────────────────────
        case purify
            # No flags → orphans only (the safe, common case)
            if test $orphans -eq 0 -a $cache -eq 0 -a $check -eq 0
                set orphans 1
            end

            if test $orphans -eq 1
                set -l o
                switch "$type"
                    case standard; set o (pacman -Qdtnq)
                    case aur; set o (pacman -Qdtmq)
                    case flatpak
                    case '*'; set o (pacman -Qdtq)
                end
                if test "$type" != flatpak
                    if test (count $o) -eq 0
                        echo "No orphaned packages."
                    else
                        $h -Rns $nc_pac $o
                    end
                end
                if contains -- "$type" flatpak ''; and __pkg_has_flatpak
                    flatpak uninstall $fs $nc_fp --unused
                end
            end

            if test $cache -eq 1
                if contains -- "$type" standard ''
                    if __pkg_need paccache standard pacman-contrib
                        sudo paccache -rk$__pkg_keep    # keep last N versions (for downgrades)
                        sudo paccache -ruk0               # drop cache of uninstalled pkgs
                    end
                end
                if contains -- "$type" aur ''
                    $h -Sc --aur $nc_pac
                end
            end

            if test $check -eq 1
                echo "Checking installed files (missing files listed below)…"
                pacman -Qkq 2>/dev/null; or true
            end

        # ── repair ──────────────────────────────────────────────────────────
        case repair
            # Flatpak only: verify installed data and prune repo objects nothing
            # references anymore (what removed apps leave in the installation)
            if test -n "$type" -a "$type" != flatpak
                echo "pkg: repair only applies to flatpak" >&2
                return 1
            end
            __pkg_need flatpak standard flatpak; or return 1
            if test $__pkg_fp_installation = system
                sudo flatpak repair --system
            else
                flatpak repair --user
            end

        # ── downgrade ───────────────────────────────────────────────────────
        case downgrade
            if type -q downgrade
                sudo downgrade $argv
                return
            end
            for p in $argv
                set -l files /var/cache/pacman/pkg/$p-[0-9]*.pkg.tar.zst
                if test (count $files) -eq 0
                    echo "pkg: no cached versions of '$p' (install 'downgrade' from the AUR for the Arch Archive)" >&2
                    continue
                end
                for i in (seq (count $files))
                    echo "  $i) "(basename $files[$i])
                end
                read -P "Version to install for $p (number, empty to skip): " choice
                if string match -qr '^[0-9]+$' -- $choice; and test $choice -le (count $files)
                    sudo pacman -U $files[$choice]
                end
            end

        # ── mark ────────────────────────────────────────────────────────────
        case mark
            switch "$argv[1]"
                case explicit
                    sudo pacman -D --asexplicit $argv[2..-1]
                case deps dependency
                    sudo pacman -D --asdeps $argv[2..-1]
                case ignore hold
                    echo "Edit the IgnorePkg / HoldPkg lines under [options]."
                    SUDO_EDITOR=$__pkg_editor sudoedit /etc/pacman.conf
                case list ''
                    grep -E '^\s*#?\s*(IgnorePkg|IgnoreGroup|HoldPkg)' /etc/pacman.conf
                case '*'
                    echo "pkg mark explicit|deps <pkgs>  ·  ignore|hold  ·  list" >&2
                    return 1
            end

        # ── news ────────────────────────────────────────────────────────────
        case news
            $h -Pw

        # ── sync ────────────────────────────────────────────────────────────
        case sync
            switch "$type"
                case flatpak
                    flatpak update --appstream
                case '*'
                    sudo pacman -Sy
                    and echo "Databases synced. Run 'pkg upgrade' before installing anything (avoids partial upgrades)."
                    if test -z "$type"; and __pkg_has_flatpak
                        flatpak update --appstream
                    end
            end

        # ── backup / restore ────────────────────────────────────────────────
        case backup
            set -l out $argv[1]
            set -l auto 0
            if test -z "$out"
                mkdir -p $__pkg_backup_dir; or return 1
                set out $__pkg_backup_dir/pkg-backup-(date +%Y%m%d-%H%M).txt
                set auto 1
            end
            begin
                echo "# pkg backup — "(date '+%Y-%m-%d %H:%M')" — $hostname"
                echo "# One package per line as <type>/<name>. Restore with: pkg restore <file>"
                # Same split as search/list: an AUR build stays aur/ even when
                # a repo ships a package of the same name
                __pkg_split_installed
                for p in (pacman -Qeq)
                    if contains -- $p $__pkg_inst_local
                        echo "aur/$p"
                    else
                        echo "standard/$p"
                    end
                end | LC_ALL=C sort -s -t / -k1,1r
                if __pkg_has_flatpak
                    for p in (flatpak list --app --columns=application); echo "flatpak/$p"; end
                end
            end > $out
            set -l n (string match -v -- '#*' < $out | count)
            echo "Saved $n packages → $out"
            # Rotation: only for automatic backups in backup_dir
            if test $auto -eq 1 -a $__pkg_backup_keep -gt 0
                set -l old (ls -1 $__pkg_backup_dir/pkg-backup-*.txt 2>/dev/null | LC_ALL=C sort -r)
                if test (count $old) -gt $__pkg_backup_keep
                    set -l drop $old[(math $__pkg_backup_keep + 1)..-1]
                    rm -f -- $drop
                    echo "Removed "(count $drop)" old backup(s) (backup_keep = $__pkg_backup_keep)"
                end
            end

        case restore
            set -l file $argv[1]
            if not test -f "$file"
                echo "pkg restore <backup.txt>" >&2
                return 1
            end
            set -l std; set -l aur; set -l fp; set -l any
            for line in (string trim < $file | string match -rv -- '^(#|$)')
                set -l parts (string split -m1 / -- $line)
                if test (count $parts) -eq 1
                    set -a any $line        # bare name (e.g. from pacman -Qqe): let paru decide
                    continue
                end
                switch $parts[1]
                    case standard; set -a std $parts[2]
                    case aur; set -a aur $parts[2]
                    case flatpak; set -a fp $parts[2]
                    case '*'; echo "pkg: skipping unknown type in '$line'" >&2
                end
            end
            test (count $std) -gt 0; and $h -S --needed --repo $nc_pac $std
            test (count $aur) -gt 0; and $h -S --needed --aur $nc_pac $aur
            test (count $any) -gt 0; and $h -S --needed $nc_pac $any
            if test (count $fp) -gt 0
                if __pkg_has_flatpak
                    flatpak install $fs $nc_fp $__pkg_fp_remote $fp
                else
                    echo "pkg: flatpak not installed — skipped "(count $fp)" Flatpak apps" >&2
                end
            end

        # ── utility ─────────────────────────────────────────────────────────
        case utility
            switch "$argv[1]"
                case pacfiles pacnew
                    __pkg_need pacdiff standard pacman-contrib; and sudo pacdiff
                case owns
                    pacman -Qo $argv[2..-1]
                case files
                    pacman -Ql $argv[2..-1]
                case '*'
                    echo "pkg utility pacfiles  ·  owns <file>  ·  files <pkg>" >&2
            end

        # ── config ──────────────────────────────────────────────────────────
        case config
            switch "$argv[1]"
                case '' pkg
                    set -l conf (__pkg_conf_path)
                    if not test -f $conf
                        mkdir -p (dirname $conf)
                        __pkg_default_conf > $conf
                        echo "Created $conf with defaults"
                    end
                    $__pkg_editor $conf
                case show
                    echo "config file          "(__pkg_conf_path)
                    echo "backup_dir           $__pkg_backup_dir"
                    echo "backup_keep          $__pkg_backup_keep"
                    echo "aur_helper           $__pkg_helper"
                    echo "editor               $__pkg_editor"
                    echo "appimage_dir         $__pkg_appdir"
                    echo "cache_keep           $__pkg_keep"
                    echo "flatpak_remote       $__pkg_fp_remote"
                    echo "flatpak_installation $__pkg_fp_installation"
                    echo "upgrade_flatpak      $__pkg_upgrade_flatpak"
                    echo "search_limit         $__pkg_search_limit"
                case pacman
                    SUDO_EDITOR=$__pkg_editor sudoedit /etc/pacman.conf
                case paru
                    mkdir -p ~/.config/paru
                    test -f ~/.config/paru/paru.conf; or cp /etc/paru.conf ~/.config/paru/paru.conf
                    $__pkg_editor ~/.config/paru/paru.conf
                case flatpak
                    flatpak remotes --show-details
                case '*'
                    echo "pkg config [pkg|show|pacman|paru|flatpak]" >&2
                    return 1
            end

        # ── keyring ─────────────────────────────────────────────────────────
        case keyring
            switch "$argv[1]"
                case update
                    # Arch-recommended fix for signature errors: keyrings first, then full upgrade
                    sudo pacman -Sy --needed archlinux-keyring cachyos-keyring
                    and $h -Su $nc_pac
                case list
                    pacman-key --list-keys
                case recv
                    # For PKGBUILD source signatures (user keyring, not pacman's)
                    gpg --recv-keys $argv[2..-1]
                case '*'
                    echo "pkg keyring update  ·  list  ·  recv <keyid>" >&2
            end

        # ── run / stop ──────────────────────────────────────────────────────
        case run
            switch "$type"
                case appimage
                    set -l f $__pkg_appdir/$argv[1]*.AppImage
                    if test (count $f) -eq 0
                        echo "pkg: no AppImage matching '$argv[1]'" >&2
                        return 1
                    end
                    $f[1] $argv[2..-1] &
                    disown
                case '*'
                    flatpak run $argv
            end

        case stop
            flatpak kill $argv

        # ── build ───────────────────────────────────────────────────────────
        case build
            set -l dir $argv[1]
            test -z "$dir"; and set dir .
            test -f $dir; and set dir (dirname $dir)   # accept path to PKGBUILD
            pushd $dir; or return 1
            if test $install_built -eq 1
                makepkg -si
            else
                makepkg -s
            end
            popd

        # ── resolve ─────────────────────────────────────────────────────────
        case resolve
            if type -q expac
                expac -S '%n → %e' $argv
            else
                for p in $argv
                    $h -Si $p 2>/dev/null | string match -r '^(Name|Base|Package Base)\s*:.*'
                end
            end

        # ── repo-db ─────────────────────────────────────────────────────────
        case repo-db
            switch "$argv[1]"
                case add
                    repo-add $argv[2..-1]
                case remove
                    repo-remove $argv[2..-1]
                case list
                    bsdtar -tf $argv[2] | string match -r '^[^/]+/$' | string trim -r -c /
                case '*'
                    echo "pkg repo-db add|remove <db> <pkgs>  ·  list <db>" >&2
                    return 1
            end

        # ── bare query: search repos+AUR, pick interactively ────────────────
        case '*'
            $h $cmd $argv
    end
end
