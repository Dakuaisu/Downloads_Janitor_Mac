#!/bin/zsh
# janitor-lib.zsh
# ---------------------------------------------------------------------------
# Shared helpers. This file is sourced by the other scripts and is never run
# on its own.
#
# Anything in here that touches a file is deliberately incapable of deleting
# or overwriting one. See jan_move.
# ---------------------------------------------------------------------------

setopt extended_glob
setopt no_nomatch

# Numbers, dates and sorting must not follow the user's locale. A German
# locale would print "1,5 GB", and a calendar-shifted locale would name a
# folder 2569-08 instead of 2026-08.
export LC_NUMERIC=C
export LC_COLLATE=C
export LC_TIME=C

zmodload zsh/datetime 2>/dev/null

typeset -g JAN_TOOL_NAME='Tidy My Downloads'
typeset -g JAN_LABEL='com.tidymydownloads.weekly'
typeset -g JAN_REPORT_NAME='Where are my files.html'
typeset -g JAN_NOTE_NAME='_what-is-this.txt'
typeset -g JAN_AGENT_PLIST="$HOME/Library/LaunchAgents/com.tidymydownloads.weekly.plist"
typeset -g JAN_SERVICE_DIR="$HOME/Library/Services/Tidy My Downloads.workflow"
typeset -g JAN_TAG_NAME='Tidied'
typeset -g JAN_TAG_COLOUR='4'          # 4 = blue in the Finder tag palette

typeset -g JAN_QUIET=0
typeset -g JAN_LOGFILE=''
typeset -g JAN_TAG_HEX=''

# --------------------------------------------------------------------- output

if [[ -t 1 ]]; then
    typeset -g C_OFF=$'\e[0m'  C_RED=$'\e[31m' C_GRN=$'\e[32m'
    typeset -g C_YEL=$'\e[33m' C_CYN=$'\e[36m' C_DIM=$'\e[2m'
else
    typeset -g C_OFF='' C_RED='' C_GRN='' C_YEL='' C_CYN='' C_DIM=''
fi

jan_say() {                       # jan_say "text" [$C_RED]
    (( JAN_QUIET )) && return 0
    if [[ -n ${2:-} ]]; then
        print -r -- "${2}${1}${C_OFF}"
    else
        print -r -- "${1:-}"
    fi
    return 0
}

# Write-through logging: every line hits the disk immediately, so if the
# process is killed mid-run the log still shows exactly how far it got.
jan_log() {
    [[ -n $JAN_LOGFILE ]] || return 0
    local stamp
    if (( ${+EPOCHSECONDS} )); then
        strftime -s stamp '%Y-%m-%d %H:%M:%S' $EPOCHSECONDS
    else
        stamp=$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)
    fi
    print -r -- "$stamp [${2:-INFO}] $1" >> $JAN_LOGFILE 2>/dev/null
    return 0
}

jan_both() { jan_log "$1" "${3:-INFO}"; jan_say "$1" "${2:-}"; }

# ------------------------------------------------------------------ formatting

jan_format_size() {               # REPLY = "1.4 GB"
    local -i b=${1:-0}
    if   (( b >= 1073741824 )); then REPLY=$(printf '%.1f GB' $(( b / 1073741824.0 )))
    elif (( b >= 1048576    )); then REPLY=$(printf '%.1f MB' $(( b / 1048576.0 )))
    elif (( b >= 1024       )); then REPLY=$(printf '%.0f KB' $(( b / 1024.0 )))
    else                             REPLY="$b bytes"
    fi
}

# ${(L)} follows the locale. On a Turkish or Azerbaijani Mac, tolower() turns
# an ASCII I into a dotless i and ".AI" stops matching the map. Folding the
# ASCII I by hand first makes the answer the same on every Mac.
jan_lower_r() { REPLY=${1//I/i}; REPLY=${(L)REPLY} }

# Extension without the dot, lowercased. A name that is nothing but a leading
# dot (".bashrc") has no extension.
jan_ext_r() {
    local n=${1#.}
    if [[ $n == *.* ]]; then jan_lower_r "${n##*.}"; else REPLY=''; fi
}

# Build "yyyy-MM" from the integer parts, never from a locale-aware date
# format string, so the folder is named the same on every Mac.
jan_month_r() {
    if (( ${+EPOCHSECONDS} )); then strftime -s REPLY '%Y-%m' ${1:-0}
    else REPLY=$(date -r ${1:-0} '+%Y-%m' 2>/dev/null); fi
}
jan_date_r() {
    if (( ${+EPOCHSECONDS} )); then strftime -s REPLY '%Y-%m-%d' ${1:-0}
    else REPLY=$(date -r ${1:-0} '+%Y-%m-%d' 2>/dev/null); fi
}
jan_stamp_r() {
    if (( ${+EPOCHSECONDS} )); then strftime -s REPLY '%Y-%m-%d_%H%M%S' ${1:-0}
    else REPLY=$(date -r ${1:-0} '+%Y-%m-%d_%H%M%S' 2>/dev/null); fi
}

# --------------------------------------------------------------- text escaping

jan_html_r() {
    local s=${1//&/&amp;}
    s=${s//</&lt;}; s=${s//>/&gt;}; s=${s//\"/&quot;}
    REPLY=$s
}

# Enough percent-encoding for a file:// href. UTF-8 bytes are left alone,
# which every browser handles; only the characters that would end the URL or
# start a fragment are encoded.
jan_url_r() {
    local s=${1//\%/%25}
    s=${s// /%20}; s=${s//\#/%23}; s=${s//\?/%3F}
    s=${s//\"/%22}; s=${s//\'/%27}; s=${s//\`/%60}
    s=${s//</%3C}; s=${s//>/%3E}
    REPLY=$s
}

# A Mac file name may contain tabs and newlines, either of which would tear a
# tab-separated journal in half. Percent-escape just those, so one move is
# always exactly one line and the file stays readable.
jan_esc_r() {
    local s=${1//\%/%25}
    s=${s//$'\t'/%09}; s=${s//$'\n'/%0A}; s=${s//$'\r'/%0D}
    REPLY=$s
}
jan_unesc_r() {
    local s=$1
    # Unescaped, a leading % would mean "only at the end of the string".
    s=${s//\%09/$'\t'}; s=${s//\%0A/$'\n'}; s=${s//\%0D/$'\r'}
    REPLY=${s//\%25/%}
}

# ------------------------------------------------------------------ timestamps

# stat is asked for four integers, so nothing in the file's own name can be
# mistaken for part of the answer.
jan_stat() {                      # sets JAN_BIRTH JAN_MTIME JAN_ATIME JAN_SIZE
    local out
    out=$(stat -f '%B %m %a %z' -- "$1" 2>/dev/null) || return 1
    [[ -n $out ]] || return 1
    local -a p=( ${=out} )
    (( ${#p} >= 4 )) || return 1
    JAN_BIRTH=$p[1]; JAN_MTIME=$p[2]; JAN_ATIME=$p[3]; JAN_SIZE=$p[4]
    return 0
}

# Arrival time. A file extracted from a zip can carry a 2019 modified date
# while having landed seconds ago. Taking the later of created and modified
# stops it being filed under 2019, and stops the grace period being bypassed.
jan_arrived_r() {                 # $1 birth  $2 mtime
    local -i b=${1:-0} m=${2:-0}
    (( b <= 0 )) && b=$m
    (( b > m )) && REPLY=$b || REPLY=$m
}

# Newest of created / modified / accessed, used only for the "old stuff" list.
jan_newest_r() {
    local -i b=${1:-0} m=${2:-0} a=${3:-0} n
    n=$m
    (( b > n )) && n=$b
    (( a > n )) && n=$a
    REPLY=$n
}

jan_du_kb_r() {                   # REPLY = size in bytes of a folder
    local out
    local -a fields
    REPLY=0
    out=$(du -sk -- "$1" 2>/dev/null) || return 1
    # du may pad its number with leading spaces, so split into words rather
    # than trimming at the first space. A non-numeric first word would make
    # the arithmetic below fail outright, so it is checked.
    fields=( ${=out} )
    [[ ${fields[1]:-} == <-> ]] || return 1
    REPLY=$(( fields[1] * 1024 ))
    return 0
}

# ------------------------------------------------------------- classification

jan_category_r() {                # REPLY = category name for a file name
    local name=$1 ext stem pext
    jan_ext_r "$name"; ext=$REPLY

    if [[ -n $ext && -n ${JAN_MAP[$ext]:-} ]]; then REPLY=${JAN_MAP[$ext]}; return 0; fi

    # US tax software emits .tax, .tax2024, .tax2029 - a family, not a list.
    # The match is whole-string, so ".taxonomy" does not qualify.
    if [[ $ext == tax[0-9]# ]]; then REPLY='Accounting'; return 0; fi

    # A sidecar rides with its parent: contract.pdf.p7s is a signature for a
    # document, not a mystery file.
    jan_lower_r "$name"; stem=${REPLY%.*}
    if [[ $stem == *.* ]]; then
        pext=${stem##*.}
        if [[ -n ${JAN_MAP[$pext]:-} ]]; then REPLY=${JAN_MAP[$pext]}; return 0; fi
    fi

    REPLY='Everything Else'
}

# REPLY = the reason this item must be left alone, or '' if it may be moved.
jan_never_move_r() {              # $1 = full path, $2 = leaf name
    local path=$1 name=$2 low ext s
    REPLY=''

    if [[ -L $path ]]; then REPLY='an alias or link'; return 0; fi

    jan_lower_r "$name"; low=$REPLY

    # Anything beginning with a dot is housekeeping the system owns.
    if [[ $low == .* ]]; then REPLY='a hidden system file'; return 0; fi
    if [[ $low == '._'* ]]; then REPLY='a hidden system file'; return 0; fi
    if [[ ${JAN_SKIP_NAMES[(Ie)$low]} -gt 0 ]]; then REPLY='not ours to move'; return 0; fi
    if [[ $low == '~$'* ]]; then REPLY='an Office lock file'; return 0; fi

    jan_ext_r "$name"; ext=$REPLY
    if [[ -n $ext && ${JAN_NEVER_EXT[(Ie)$ext]} -gt 0 ]]; then
        REPLY='a pointer or a live data file'; return 0
    fi

    # Partial downloads are matched on how the NAME ENDS, because clients use
    # both the "file.part" and the "big.iso.aria2" shape.
    #
    # The suffix MUST be quoted. extended_glob is on, and ".tmp~" unquoted
    # would be read as "match .tmp, except ..." instead of as a literal.
    for s in $JAN_SKIP_SUFFIXES; do
        if [[ $low == *"${s}" ]]; then REPLY='still downloading'; return 0; fi
    done

    if [[ -d $path ]]; then
        if [[ -n $ext && -n ${JAN_LIBRARY[$ext]:-} ]]; then
            REPLY='a library or code folder an app keeps open'; return 0
        fi
        if [[ -z $ext || -z ${JAN_BUNDLE[$ext]:-} ]]; then
            REPLY='a folder, and folders are never moved'; return 0
        fi
    fi

    REPLY=''                      # jan_ext_r left the extension in here
    return 0
}

# ----------------------------------------------------------------- moving

jan_nonclashing_r() {             # $1 dir  $2 name  $3 arrival epoch
    local dir=$1 name=$2 base ext cand
    local -i i

    cand="$dir/$name"
    if [[ ! -e $cand && ! -L $cand ]]; then REPLY=$cand; return 0; fi

    if [[ $name == ?*.* ]]; then base=${name%.*}; ext=".${name##*.}"
    else                          base=$name;     ext=''
    fi

    # A date reads better than a number: "statement (2026-08-14).pdf" tells
    # you which statement it is.
    jan_date_r ${3:-0}
    cand="$dir/$base ($REPLY)$ext"
    if [[ ! -e $cand && ! -L $cand ]]; then REPLY=$cand; return 0; fi

    for (( i = 2; i < 1000; i++ )); do
        cand="$dir/$base ($i)$ext"
        if [[ ! -e $cand && ! -L $cand ]]; then REPLY=$cand; return 0; fi
    done

    REPLY=''
    return 1
}

# The ONE place in this tool that relocates anything.
#
# There is no force flag here and mv is called with -n, so an existing file
# cannot be overwritten. BSD mv -n exits 0 even when it declines, so the
# result is verified rather than trusted.
jan_move() {                      # $1 source  $2 destination
    local src=$1 dst=$2 dir=${2:h}

    [[ -e $src || -L $src ]] || return 1
    [[ -e $dst || -L $dst ]] && return 1

    if [[ ! -d $dir ]]; then
        mkdir -p -- "$dir" 2>/dev/null || return 1
    fi

    mv -n -- "$src" "$dst" 2>/dev/null || return 1

    [[ -e $dst || -L $dst ]] || return 1
    [[ -e $src || -L $src ]] && return 1
    return 0
}

# ------------------------------------------------------------- Finder tags

# A Finder tag lives in an extended attribute holding a binary plist. Building
# that plist costs two processes, so it is built once per run and the bytes
# are reused for every file.
jan_tag_prepare() {
    JAN_TAG_HEX=''
    (( $+commands[plutil] )) || return 1
    (( $+commands[xattr]  )) || return 1
    (( $+commands[xxd]    )) || return 1

    local tmp="${TMPDIR:-/tmp}/tidymydownloads-tag.$$.plist"
    {
        print -r -- '<?xml version="1.0" encoding="UTF-8"?>'
        print -r -- '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">'
        print -r -- '<plist version="1.0"><array><string>'"${JAN_TAG_NAME}"$'\n'"${JAN_TAG_COLOUR}"'</string></array></plist>'
    } > "$tmp" 2>/dev/null || return 1

    if ! plutil -convert binary1 "$tmp" >/dev/null 2>&1; then
        rm -f -- "$tmp"; return 1
    fi
    JAN_TAG_HEX=$(xxd -p "$tmp" 2>/dev/null | tr -d '\n')
    rm -f -- "$tmp"
    [[ -n $JAN_TAG_HEX ]]
}

# Returns 0 only if a tag was actually written, so the caller can record it
# and take it off again during an undo.
jan_tag_apply() {                 # $1 = absolute path
    [[ -n $JAN_TAG_HEX ]] || return 1
    # Never clobber tags the person put on the file themselves.
    xattr -p com.apple.metadata:_kMDItemUserTags "$1" >/dev/null 2>&1 && return 1
    xattr -w -x com.apple.metadata:_kMDItemUserTags "$JAN_TAG_HEX" "$1" >/dev/null 2>&1
}

jan_tag_remove() {
    (( $+commands[xattr] )) || return 0
    xattr -d com.apple.metadata:_kMDItemUserTags "$1" >/dev/null 2>&1
    return 0
}

# ----------------------------------------------------------- notifications

jan_notify() {                    # $1 title  $2 message
    (( $+commands[osascript] )) || return 0
    local t=$1 m=$2
    t=${t//\\/\\\\}; t=${t//\"/\\\"}
    m=${m//\\/\\\\}; m=${m//\"/\\\"}
    osascript -e "display notification \"$m\" with title \"$t\"" >/dev/null 2>&1
    return 0
}

# ------------------------------------------------------- locating the folder

# $HOME/Downloads is a guess. The Finder knows where the folder really is,
# even if it has been moved to another disk.
jan_downloads_path() {
    local p=''
    if (( $+commands[osascript] )); then
        p=$(osascript -e 'POSIX path of (path to downloads folder)' 2>/dev/null)
        p=${p%$'\n'}; p=${p%/}
    fi
    if [[ -n $p && -d $p ]]; then print -r -- "$p"; return 0; fi
    print -r -- "$HOME/Downloads"
}

# Refuse to "tidy" anywhere that is not a downloads-like folder. Turning this
# loose on a home folder or on Documents would be a catastrophe.
jan_unsafe_target_r() {           # REPLY = reason, or '' if the folder is fine
    local t=${1%/} f
    REPLY=''

    if [[ -z $t || $t == '/' ]]; then REPLY='that is the top of the disk'; return 0; fi

    local -a forbidden
    forbidden=(
        "$HOME" "$HOME/Desktop" "$HOME/Documents" "$HOME/Pictures"
        "$HOME/Movies" "$HOME/Music" "$HOME/Public" "$HOME/Library"
        "$HOME/Applications" "$HOME/Sites"
        "$HOME/Library/Mobile Documents"
        "$HOME/Library/Mobile Documents/com~apple~CloudDocs"
        '/' '/Users' '/Users/Shared' '/Applications' '/Library' '/System'
        '/Volumes' '/Network' '/private' '/tmp' '/var' '/etc' '/usr' '/bin'
        '/sbin' '/opt' '/cores'
    )
    # Quoted, so a home folder containing a bracket or star is compared as
    # text rather than used as a pattern.
    for f in $forbidden; do
        [[ $t == "${f%/}" ]] && { REPLY="that is a protected folder ($f)"; return 0 }
    done

    # The top level of any mounted disk, e.g. /Volumes/Backup
    [[ $t == /Volumes/[^/]## ]] && { REPLY='that is the top of a disk'; return 0 }

    return 0
}

# --------------------------------------------------------------- state folder

jan_state_dir() {
    local -a cand
    [[ -n ${1:-} ]] && cand+=( "$1" )
    cand+=( "$HOME/Library/Application Support/TidyMyDownloads" )
    cand+=( "${TMPDIR:-/tmp}/TidyMyDownloads" )

    local d probe
    for d in $cand; do
        [[ -d $d ]] || mkdir -p -- "$d" 2>/dev/null || continue
        probe="$d/.writetest.$$"
        if print -r -- x > "$probe" 2>/dev/null; then
            rm -f -- "$probe"
            print -r -- "$d"
            return 0
        fi
    done
    return 1
}

# macOS asks permission before any program may look inside Downloads. If the
# answer was no, every listing silently comes back empty, which would look
# like "there is nothing to tidy" instead of "I am not allowed to look".
jan_can_read_dir() {
    /bin/ls -a -- "$1" >/dev/null 2>&1
}

return 0
