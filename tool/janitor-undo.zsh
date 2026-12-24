#!/bin/zsh
# ---------------------------------------------------------------------------
# Put Everything Back - reverses the most recent tidy-up.
#
# Reads the newest move journal and walks it BACKWARDS, returning every item
# to exactly where it came from.
#
# Safety rules:
#   * Nothing belonging to the user is ever deleted, including during an undo.
#   * If something is already sitting at the original location, the item is
#     restored next to it as "name (put back).ext" instead of overwriting.
#   * Only folders this tool created, and only when completely empty, are
#     removed. A folder that was already in Downloads is never touched.
#   * The undo writes its own journal, so it can itself be undone.
# ---------------------------------------------------------------------------

emulate -L zsh
setopt extended_glob no_nomatch no_unset pipe_fail

typeset HERE=${0:A:h}

if [[ ! -r $HERE/janitor-lib.zsh || ! -r $HERE/janitor-categories.zsh ]]; then
    print -u2 ''
    print -u2 "  Some of this tool's files are missing."
    print -u2 '  Please unzip the whole "Tidy My Downloads" folder again and retry.'
    print -u2 ''
    exit 2
fi

source "$HERE/janitor-lib.zsh"        || exit 2
source "$HERE/janitor-categories.zsh" || exit 2

typeset LOGDIR='' JOURNAL=''
while (( $# )); do
    case $1 in
        --log-dir|--journal)
            if (( $# < 2 )); then print -u2 "Missing value for $1"; exit 2; fi ;;
    esac
    case $1 in
        --log-dir) LOGDIR=${2:-}; shift 2 ;;
        --journal) JOURNAL=${2:-}; shift 2 ;;
        --quiet)   JAN_QUIET=1; shift ;;
        -h|--help) sed -n '2,15p' "$0"; exit 0 ;;
        *)         print -u2 "Unknown option: $1"; exit 2 ;;
    esac
done

typeset -a MANAGED
MANAGED=( ${(u)${(v)JAN_MAP}} ${JAN_LEGACY_FOLDERS[@]} )
MANAGED=( ${(u)MANAGED[@]} )

# --------------------------------------------------------- find the journal

if [[ -z $JOURNAL ]]; then
    typeset -a dirs found
    [[ -n $LOGDIR ]] && dirs+=( "$LOGDIR" )
    dirs+=( "$HOME/Library/Application Support/TidyMyDownloads" )
    dirs+=( "${TMPDIR:-/tmp}/TidyMyDownloads" )

    typeset d
    for d in "${dirs[@]}"; do
        [[ -d $d ]] || continue
        found+=( "$d"/moves_*.tsv(N) )
    done

    if (( ${#found} == 0 )); then
        jan_say ''
        jan_say '  There is nothing to put back.' "$C_YEL"
        jan_say '  No tidy-up has been run on this Mac yet.'
        jan_say ''
        exit 0
    fi

    # Take the newest journal that actually RECORDED a move. A run where
    # nothing needed tidying writes an empty journal, and that must not
    # shadow the last run that really did move things.
    typeset -a bydate
    bydate=( ${(f)"$(
        for d in "${found[@]}"; do
            stat -f '%m %N' -- "$d" 2>/dev/null
        done | sort -rn
    )"} )

    typeset entry candidate
    for entry in "${bydate[@]}"; do
        candidate=${entry#* }
        [[ -f $candidate ]] || continue
        if grep -q -v -e '^#' -e '^$' -- "$candidate" 2>/dev/null; then
            JOURNAL=$candidate
            break
        fi
    done

    if [[ -z $JOURNAL ]]; then
        jan_say ''
        jan_say '  There is nothing to put back.' "$C_YEL"
        jan_say '  Every tidy-up so far has left your files exactly where they were.'
        jan_say ''
        exit 0
    fi
fi

if [[ ! -f $JOURNAL ]]; then
    jan_say '  Could not find the record of what was moved.' "$C_RED"
    exit 2
fi

# ------------------------------------------------------------ read the journal

typeset -a MOVES                  # not LINES, which zsh keeps for the terminal height
typeset line
while IFS= read -r line; do
    [[ -z $line || $line == '#'* ]] && continue
    MOVES+=( "$line" )
done < "$JOURNAL"

if (( ${#MOVES} == 0 )); then
    jan_say ''
    jan_say '  The last tidy-up did not move anything, so there is nothing to put back.' "$C_YEL"
    jan_say ''
    exit 0
fi

# Which destinations this tool put a Finder tag on. Only those get the tag
# taken off again; a tag the person added themselves is left alone.
typeset -A WASTAGGED
typeset TAGFILE=${JOURNAL%.tsv}.tagged
if [[ -f $TAGFILE ]]; then
    while IFS= read -r line; do
        [[ -n $line ]] && WASTAGGED[$line]=1
    done < "$TAGFILE"
fi

jan_say ''
jan_say '  ---------------------------------------------------------'
jan_say '   PUT EVERYTHING BACK'
jan_say '  ---------------------------------------------------------'
jan_say ''
jan_say "   Undoing ${#MOVES} move(s) from the last tidy-up."
jan_say ''

# ------------------------------------------------------ our own undo journal

typeset UNDOJOURNAL=''
typeset -i now=${EPOCHSECONDS:-0}
(( now )) || now=$(date '+%s')
jan_stamp_r $now
UNDOJOURNAL="${JOURNAL:h}/undo_${REPLY}.tsv"
if ! print -r -- '# put-back journal: source<tab>destination<tab>bytes' > "$UNDOJOURNAL" 2>/dev/null; then
    UNDOJOURNAL=''
fi

typeset -i restored=0 renamed=0 missing=0 failed=0 removeddirs=0
typeset -A TOUCHEDDIRS
typeset DOWNROOT=''

typeset origin current target base ext leaf dir
typeset -i i n

# Backwards, so that anything moved twice lands where it started.
for (( i = ${#MOVES}; i >= 1; i-- )); do
    line=${MOVES[i]}
    [[ $line == *$'\t'* ]] || continue

    jan_unesc_r "${line%%$'\t'*}"; origin=$REPLY
    typeset rest=${line#*$'\t'}
    jan_unesc_r "${rest%%$'\t'*}"; current=$REPLY

    [[ -n $origin && -n $current ]] || continue
    [[ -n $DOWNROOT ]] || DOWNROOT=${origin:h}

    if [[ ! -e $current && ! -L $current ]]; then
        (( missing++ ))
        jan_say "   already gone: ${current:t}"
        continue
    fi

    target=$origin
    if [[ -e $target || -L $target ]]; then
        # Something is there now. Never overwrite - restore alongside it.
        leaf=${origin:t}
        dir=${origin:h}
        if [[ $leaf == ?*.* ]]; then base=${leaf%.*}; ext=".${leaf##*.}"
        else                         base=$leaf;     ext=''
        fi
        target="$dir/$base (put back)$ext"
        n=2
        while [[ -e $target || -L $target ]]; do
            target="$dir/$base (put back $n)$ext"
            (( n++ ))
            (( n > 999 )) && break
        done
        (( renamed++ ))
    fi

    # Take our own tag off before it goes home, but only if we put it there.
    jan_esc_r "$current"
    if [[ -n ${WASTAGGED[$REPLY]:-} ]]; then
        jan_tag_remove "$current"
    fi

    if jan_move "$current" "$target"; then
        (( restored++ ))
        TOUCHEDDIRS[${current:h}]=1
        if [[ -n $UNDOJOURNAL ]]; then
            jan_esc_r "$current"; typeset a=$REPLY
            jan_esc_r "$target";  typeset b=$REPLY
            print -r -- "$a"$'\t'"$b"$'\t'0 >> "$UNDOJOURNAL" 2>/dev/null
        fi
    else
        (( failed++ ))
        jan_say "   could not move back: ${current:t}" "$C_YEL"
    fi
done

# --------------------------------------------- tidy away the empty shells
# Only folders the tidy-up itself emptied, and only when truly empty.

typeset dd up
# Sorted descending, so a "2026-08" folder is dealt with before the "Photos"
# folder that contains it.
for dd in ${(O)${(k)TOUCHEDDIRS}}; do
    [[ -d $dd ]] || continue
    typeset -a leftovers=( "$dd"/*(DN) )
    (( ${#leftovers} == 0 )) || continue
    rmdir -- "$dd" 2>/dev/null && (( removeddirs++ ))
    # The category folder above it may now be empty too.
    up=${dd:h}
    if [[ -d $up && $up != "$DOWNROOT" ]]; then
        leftovers=( "$up"/*(DN) )
        if (( ${#leftovers} == 0 )); then
            rmdir -- "$up" 2>/dev/null && (( removeddirs++ ))
        fi
    fi
done

# ------------------------------------------------- remove our own leftovers
# A category folder left holding nothing but this tool's own explanatory note
# and Smart Folder is not "back to how it was". Those two files are ours to
# clean up - but only inside a folder this tool created, never inside a
# folder that was already in Downloads.

if [[ -n $DOWNROOT && -d $DOWNROOT ]]; then
    typeset cdir k low mine
    typeset -i onlyours
    for cdir in "$DOWNROOT"/*(/DN); do
        [[ ${MANAGED[(Ie)${cdir:t}]} -gt 0 ]] || continue

        typeset -a kids=( "$cdir"/*(DN) )
        (( ${#kids} )) || continue

        onlyours=1
        jan_lower_r "_All ${cdir:t}.savedSearch"; mine=$REPLY
        for k in "${kids[@]}"; do
            jan_lower_r "${k:t}"; low=$REPLY
            if [[ $low != "$JAN_NOTE_NAME" && $low != "$mine" ]]; then
                onlyours=0
                break
            fi
        done

        if (( onlyours )); then
            for k in "${kids[@]}"; do rm -f -- "$k" 2>/dev/null; done
            rmdir -- "$cdir" 2>/dev/null && (( removeddirs++ ))
        fi
    done

    # The report describes moves that have just been undone, so it is now wrong.
    [[ -f "$DOWNROOT/$JAN_REPORT_NAME" ]] && rm -f -- "$DOWNROOT/$JAN_REPORT_NAME" 2>/dev/null
fi

jan_say ''
jan_say "   Put back      : $restored item(s)" "$C_GRN"
if (( renamed > 0 )); then
    jan_say "   Renamed       : $renamed - something else was already using the old name," "$C_YEL"
    jan_say '                   so these came back as "name (put back).ext"'
fi
(( missing > 0 )) && jan_say "   Already moved : $missing - you had already moved these yourself"
(( failed  > 0 )) && jan_say "   Could not move: $failed - probably open in another program" "$C_YEL"
(( removeddirs > 0 )) && jan_say "   Empty folders removed: $removeddirs"
jan_say ''
jan_say '   Your Downloads folder is back to how it was.' "$C_GRN"
jan_say ''

exit 0
