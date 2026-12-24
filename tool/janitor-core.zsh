#!/bin/zsh
# ---------------------------------------------------------------------------
# Tidy My Downloads - the engine.
#
# Sorts settled items in the Downloads folder into <Category>/<yyyy-MM>/
# subfolders, and REPORTS (never deletes) old clutter.
#
# Safety rules this file must always uphold:
#   * Nothing belonging to the user is ever deleted. There is no purge switch
#     and there never will be.
#   * Everything is moved through jan_move, which has no force flag and
#     verifies afterwards, so an existing file can never be overwritten.
#   * Every move is written to the journal BEFORE it happens, so a run that is
#     interrupted half way can still be undone completely.
#   * If the journal cannot be written, the run stops before moving anything.
#   * File CONTENTS are never read. No hashing, no sniffing. That is what
#     stops iCloud pulling gigabytes of "optimised" files back down.
#   * Preview is the default. Moving requires --apply.
#
# Usage:
#   janitor-core.zsh                       preview, changes nothing
#   janitor-core.zsh --apply               actually move
#   janitor-core.zsh --path DIR --apply
#
# Options:
#   --path DIR          folder to tidy (default: your Downloads folder)
#   --grace-days N      never touch anything newer than this (default 30)
#   --stale-days N      report clutter unchanged for this long (default 90)
#   --apply             move files; without it nothing changes
#   --quiet             no console output (used by the weekly run)
#   --notify            post a Notification Centre alert when finished
#   --random-delay N    wait 0..N seconds before starting (weekly run)
#   --no-tag            do not put a Finder tag on moved files
#   --log-dir DIR       where to keep the log and the undo journal
# ---------------------------------------------------------------------------

emulate -L zsh
setopt extended_glob no_nomatch no_unset pipe_fail

typeset HERE=${0:A:h}

if [[ ! -r $HERE/janitor-lib.zsh || ! -r $HERE/janitor-categories.zsh ]]; then
    print -u2 ''
    print -u2 "  Some of this tool's files are missing."
    print -u2 "  Expected to find them in: $HERE"
    print -u2 '  Please unzip the whole "Tidy My Downloads" folder again and retry.'
    print -u2 ''
    exit 2
fi

source "$HERE/janitor-lib.zsh"        || exit 2
source "$HERE/janitor-categories.zsh" || exit 2

# ---------------------------------------------------------------- arguments

typeset TARGET='' LOGDIR=''
typeset -i GRACE=30 STALE=90 APPLY=0 NOTIFY=0 DELAYMAX=0 DOTAG=1

while (( $# )); do
    case $1 in
        --path|--grace-days|--stale-days|--log-dir|--random-delay)
            # With one argument left, shift 2 fails and this loop would never end.
            if (( $# < 2 )); then print -u2 "Missing value for $1"; exit 2; fi ;;
    esac
    case $1 in
        --path)         TARGET=${2:-}; shift 2 ;;
        --grace-days)   GRACE=${2:-30}; shift 2 ;;
        --stale-days)   STALE=${2:-90}; shift 2 ;;
        --log-dir)      LOGDIR=${2:-}; shift 2 ;;
        --random-delay) DELAYMAX=${2:-0}; shift 2 ;;
        --apply)        APPLY=1; shift ;;
        --quiet)        JAN_QUIET=1; shift ;;
        --notify)       NOTIFY=1; shift ;;
        --no-tag)       DOTAG=0; shift ;;
        -h|--help)      sed -n '2,40p' "$0"; exit 0 ;;
        *)              print -u2 "Unknown option: $1"; exit 2 ;;
    esac
done

(( GRACE < 0 )) && GRACE=0
(( STALE < 1 )) && STALE=1

if (( DELAYMAX > 0 )); then
    sleep $(( RANDOM % DELAYMAX ))
fi

# ${#name} counts characters. Under no_multibyte it counts bytes, which is
# what the 255-byte file name limit is actually measured in.
jan_bytelen_r() {
    local restore=0
    [[ -o multibyte ]] && restore=1
    setopt no_multibyte
    REPLY=${#1}
    (( restore )) && setopt multibyte
}

typeset -i RUN_START=${EPOCHSECONDS:-0}
(( RUN_START )) || RUN_START=$(date '+%s')

typeset LOCKFILE='' JOURNAL='' TAGFILE=''
typeset -i HAVELOCK=0 EXITCODE=0

jan_cleanup() {
    (( HAVELOCK )) && [[ -n $LOCKFILE ]] && rm -f -- "$LOCKFILE" 2>/dev/null
    return 0
}
trap 'jan_cleanup' EXIT
trap 'jan_cleanup; exit 130' INT TERM

# Every folder this tool has ever created, so its own output is never mistaken
# for the user's junk.
typeset -a MANAGED
MANAGED=( ${(u)${(v)JAN_MAP}} ${JAN_LEGACY_FOLDERS[@]} )
MANAGED=( ${(u)MANAGED[@]} )

# ------------------------------------------------------------ target folder

if [[ -z $TARGET ]]; then
    TARGET=$(jan_downloads_path)
fi

if [[ ! -d $TARGET ]]; then
    jan_say ''
    jan_say '  Could not find your Downloads folder.' "$C_RED"
    jan_say "  Looked in: $TARGET"
    jan_say '  If your Downloads folder lives somewhere unusual, nothing has been changed.'
    jan_say ''
    exit 2
fi

TARGET=${TARGET:A}
TARGET=${TARGET%/}

jan_unsafe_target_r "$TARGET"
if [[ -n $REPLY ]]; then
    jan_say ''
    jan_say '  Stopping without changing anything.' "$C_YEL"
    jan_say "  $TARGET"
    jan_say "  $REPLY, and this tool only ever tidies a Downloads folder."
    jan_say ''
    exit 2
fi

# macOS asks permission before any program may look inside Downloads. If that
# was declined, listings come back empty and this would cheerfully report
# "nothing to tidy" while actually being locked out.
if ! jan_can_read_dir "$TARGET"; then
    jan_say ''
    jan_say '  macOS is not letting this tool look inside your Downloads folder.' "$C_RED"
    jan_say ''
    jan_say '  Nothing has been changed. To fix it, open:'
    jan_say '     System Settings > Privacy & Security > Files and Folders'
    jan_say '  and switch on Downloads for Terminal.'
    jan_say ''
    jan_say '  If Terminal is not in that list, use Full Disk Access instead.'
    jan_say ''
    # The weekly run happens with no window open, and it is not Terminal that
    # is asking, so it can be refused even though the run you did by hand was
    # allowed. Say so out loud, or it would quietly do nothing every Sunday.
    (( NOTIFY )) && jan_notify "$JAN_TOOL_NAME" \
        'Could not read your Downloads folder. Give Terminal permission in System Settings > Privacy & Security > Full Disk Access.'
    exit 2
fi

# --------------------------------------------------------------- log folder

typeset STATEDIR=''
STATEDIR=$(jan_state_dir "$LOGDIR") || STATEDIR=''
if [[ -n $STATEDIR ]]; then
    JAN_LOGFILE="$STATEDIR/janitor.log"
fi

jan_log "=== start (apply=$APPLY) target=$TARGET grace=${GRACE}d stale=${STALE}d ==="

# ---------------------------------------------------------------- preflight

typeset -i ONICLOUD=0
[[ $TARGET == "$HOME/Library/Mobile Documents"* ]] && ONICLOUD=1

jan_say ''
jan_say '  ---------------------------------------------------------'
jan_say '   TIDY MY DOWNLOADS'
jan_say '  ---------------------------------------------------------'
jan_say ''
jan_say "   Folder    : $TARGET"
(( ONICLOUD )) && jan_say '   iCloud    : yes - files stay in the cloud, nothing is downloaded'
jan_say "   Keeping   : anything from the last $GRACE days stays put"
if (( APPLY )); then
    jan_say '   Mode      : MOVING FILES' "$C_YEL"
else
    jan_say '   Mode      : preview only, nothing will be changed' "$C_CYN"
fi
[[ -z $STATEDIR ]] && jan_say '   Note      : could not open a log folder, continuing without a log'
jan_say ''

# --------------------------------------------------------------------- lock

if (( APPLY )) && [[ -n $STATEDIR ]]; then
    LOCKFILE="$STATEDIR/running.lock"
    if [[ -f $LOCKFILE ]]; then
        typeset -i lockstale=1 otherpid=0 lockage=0
        typeset lockdata=''
        lockdata=$(cat -- "$LOCKFILE" 2>/dev/null)
        if jan_stat "$LOCKFILE"; then
            lockage=$(( (RUN_START - JAN_MTIME) / 3600 ))
            if (( lockage < 3 )) && [[ $lockdata == <-> ]]; then
                otherpid=$lockdata
                if kill -0 $otherpid 2>/dev/null; then lockstale=0; fi
            fi
        fi
        if (( ! lockstale )); then
            jan_say '   Tidy My Downloads is already running. Nothing to do.' "$C_YEL"
            jan_say ''
            jan_log 'another copy holds the lock; exiting'
            exit 0
        fi
        rm -f -- "$LOCKFILE" 2>/dev/null
    fi
    if print -r -- "$$" > "$LOCKFILE" 2>/dev/null; then HAVELOCK=1; fi
fi

# ------------------------------------------------------------------ journal
# Invariant: a move that cannot be journalled does not happen.

if (( APPLY )); then
    if [[ -z $STATEDIR ]]; then
        jan_say '  Cannot write the undo record, so nothing will be moved.' "$C_RED"
        jan_say '  (Without it, "Put Everything Back" could not work.)'
        jan_say ''
        exit 2
    fi
    jan_stamp_r $RUN_START
    JOURNAL="$STATEDIR/moves_${REPLY}.tsv"
    TAGFILE="$STATEDIR/moves_${REPLY}.tagged"
    if ! print -r -- "# Tidy My Downloads move journal: source<tab>destination<tab>bytes" > "$JOURNAL" 2>/dev/null; then
        jan_say '  Cannot write the undo record, so nothing will be moved.' "$C_RED"
        jan_say ''
        exit 2
    fi
fi

# --------------------------------------------------- Finder tag preparation

typeset -i CANTAG=0
if (( APPLY && DOTAG )); then
    if jan_tag_prepare; then CANTAG=1; else jan_log 'Finder tagging unavailable' 'WARN'; fi
fi

# ================================================== PHASE 1 : sort the files

typeset -i GRACE_CUTOFF=$(( RUN_START - GRACE * 86400 ))
typeset -i SKIPPED=0 TAGGED=0

typeset -a MOVE_NAME MOVE_DEST MOVE_FOLDER MOVE_SIZE
typeset -a LEFT_NAME LEFT_REASON

typeset entry name category bucket destdir destpath leaf esrc edst
typeset -i arrived size

for entry in "$TARGET"/*(DN); do
    name=${entry:t}

    jan_never_move_r "$entry" "$name"
    if [[ -n $REPLY ]]; then
        (( SKIPPED++ )); jan_log "skip ($REPLY): $name"; continue
    fi

    jan_stat "$entry" || { (( SKIPPED++ )); jan_log "skip (unreadable): $name"; continue }

    jan_arrived_r $JAN_BIRTH $JAN_MTIME
    arrived=$REPLY
    size=$JAN_SIZE

    # A package is a folder, so its own entry size means nothing. Ask how big
    # the contents are instead.
    if [[ -d $entry ]]; then
        jan_du_kb_r "$entry"; size=$REPLY
    fi

    if (( arrived > GRACE_CUTOFF )); then
        (( SKIPPED++ )); jan_log "skip (recent): $name"; continue
    fi

    jan_category_r "$name"; category=$REPLY
    jan_month_r $arrived;   bucket=$REPLY
    destdir="$TARGET/$category/$bucket"

    if ! jan_nonclashing_r "$destdir" "$name" $arrived; then
        LEFT_NAME+=( "$name" )
        LEFT_REASON+=( 'too many files with this name already' )
        jan_log "left alone (no free name): $name" 'WARN'
        continue
    fi
    destpath=$REPLY
    leaf=${destpath:t}

    jan_bytelen_r "$leaf"
    if (( REPLY > 250 )); then
        LEFT_NAME+=( "$name" )
        LEFT_REASON+=( 'the name would be too long once renamed' )
        jan_log "left alone (name too long): $name" 'WARN'
        continue
    fi
    jan_bytelen_r "$destpath"
    if (( REPLY > 1000 )); then
        LEFT_NAME+=( "$name" )
        LEFT_REASON+=( 'the new folder path would be too long' )
        jan_log "left alone (path too long): $name" 'WARN'
        continue
    fi

    if [[ ! -e $entry && ! -L $entry ]]; then
        (( SKIPPED++ )); jan_log "skip (vanished before move): $name"; continue
    fi

    if (( APPLY )); then
        # Journal FIRST. An interrupted run stays fully undoable.
        jan_esc_r "$entry";    esrc=$REPLY
        jan_esc_r "$destpath"; edst=$REPLY
        if ! print -r -- "$esrc"$'\t'"$edst"$'\t'"$size" >> "$JOURNAL" 2>/dev/null; then
            LEFT_NAME+=( "$name" )
            LEFT_REASON+=( 'could not record the undo step, so it was not moved' )
            jan_log "left alone (journal write failed): $name" 'ERROR'
            continue
        fi

        if ! jan_move "$entry" "$destpath"; then
            LEFT_NAME+=( "$name" )
            LEFT_REASON+=( 'it is open in another program, or something is already there' )
            jan_log "left alone (move failed): $name" 'WARN'
            continue
        fi

        if (( CANTAG )); then
            if jan_tag_apply "$destpath"; then
                (( TAGGED++ ))
                # Kept in its own file so the move journal stays exactly one
                # line per move and an undo cannot double-count.
                print -r -- "$edst" >> "$TAGFILE" 2>/dev/null
            fi
        fi
    fi

    MOVE_NAME+=( "$name" )
    MOVE_DEST+=( "$destpath" )
    MOVE_FOLDER+=( "$category/$bucket" )
    MOVE_SIZE+=( $size )

    jan_log "move: $name -> $destpath"
    [[ $leaf != $name ]] && jan_log "renamed to avoid a clash: '$name' -> '$leaf'" 'WARN'
done

# ================================================ PHASE 2 : the old-stuff list

typeset -i STALE_CUTOFF=$(( RUN_START - STALE * 86400 ))

typeset -a STALE_NAME STALE_WHERE STALE_SIZE STALE_AGE
typeset -a UNMANAGED_DIRS UNMANAGED_ROOTS

typeset d
for d in "$TARGET"/*(/DN); do
    [[ ${MANAGED[(Ie)${d:t}]} -gt 0 ]] && continue
    UNMANAGED_DIRS+=( "$d" )
    UNMANAGED_ROOTS+=( "$d/" )
done

# Packages are listed as one item and never descended into, so a single .app
# cannot contribute ten thousand rows to the report.
typeset -a PRUNE
typeset e
for e in ${(k)JAN_BUNDLE} ${(k)JAN_LIBRARY}; do
    PRUNE+=( -iname "*.${e}" -o )
done
(( ${#PRUNE} )) && PRUNE[-1]=()

typeset f low rel topfolder where u
typeset -i ts age inunmanaged fsize

# NUL-separated, split with ${(0)...}, so a file name containing a newline
# cannot be mistaken for two files.
typeset -a FOUND
FOUND=( ${(0)"$( find "$TARGET" -mindepth 1 \( -type d \( "${PRUNE[@]}" \) -print0 -prune \) -o \( -type f -print0 \) 2>/dev/null )"} )

for f in "${FOUND[@]}"; do
    [[ -n $f ]] || continue
    name=${f:t}
    jan_lower_r "$name"; low=$REPLY

    [[ ${JAN_SKIP_NAMES[(Ie)$low]} -gt 0 ]] && continue
    [[ $low == '~$'* ]] && continue
    [[ $low == '._'* ]] && continue
    # Never offer this tool's own files up as clutter to delete.
    [[ $low == *.savedsearch ]] && continue
    [[ $low == '_all '* ]] && continue

    # Anything inside an unmanaged folder is summarised by that folder's own
    # row instead, so one busy torrent folder cannot flood the report.
    inunmanaged=0
    for u in "${UNMANAGED_ROOTS[@]}"; do
        if [[ $f == "${u}"* ]]; then inunmanaged=1; break; fi
    done
    (( inunmanaged )) && continue

    # Paperwork is exempt: an old contract is doing its job.
    rel=${f#"$TARGET"/}
    topfolder=''
    [[ $rel == */* ]] && topfolder=${rel%%/*}
    [[ ${JAN_RECORDS_CATEGORIES[(Ie)$topfolder]} -gt 0 ]] && continue

    jan_stat "$f" || continue
    fsize=$JAN_SIZE
    [[ -d $f ]] && { jan_du_kb_r "$f"; fsize=$REPLY }

    jan_newest_r $JAN_BIRTH $JAN_MTIME $JAN_ATIME
    ts=$REPLY
    (( ts < STALE_CUTOFF )) || continue

    where=${f:h}
    if [[ $where == "$TARGET" ]]; then
        where='(loose in Downloads)'
    else
        where=${where#"$TARGET"/}
    fi

    STALE_NAME+=( "$name" )
    STALE_WHERE+=( "$where" )
    STALE_SIZE+=( $fsize )
    STALE_AGE+=( $(( (RUN_START - ts) / 86400 )) )
done

# One roll-up row per unmanaged folder, emitted whenever it holds anything
# old - even if the folder itself is in active use.
typeset dir c
typeset -i lasttouch stalen stalesize kidcount
for dir in "${UNMANAGED_DIRS[@]}"; do
    stalen=0; stalesize=0; kidcount=0
    lasttouch=0
    if jan_stat "$dir"; then jan_newest_r $JAN_BIRTH $JAN_MTIME $JAN_ATIME; lasttouch=$REPLY; fi

    typeset -a KIDS
    KIDS=( ${(0)"$( find "$dir" -mindepth 1 -type f -print0 2>/dev/null )"} )
    for c in "${KIDS[@]}"; do
        [[ -n $c ]] || continue
        (( kidcount++ ))
        jan_stat "$c" || continue
        jan_newest_r $JAN_BIRTH $JAN_MTIME $JAN_ATIME
        ts=$REPLY
        # The age shown is time since the MOST RECENT activity anywhere in the
        # folder, not since its oldest file. Reporting the oldest would make a
        # folder look more abandoned than it is, and this list invites people
        # to delete things.
        (( ts > lasttouch )) && lasttouch=$ts
        if (( ts < STALE_CUTOFF )); then
            (( stalen++ ))
            (( stalesize += JAN_SIZE ))
        fi
    done

    if (( stalen > 0 )); then
        STALE_NAME+=( "${dir:t} ($stalen of $kidcount files unchanged)" )
        STALE_WHERE+=( '(folder in Downloads)' )
        STALE_SIZE+=( $stalesize )
        STALE_AGE+=( $(( (RUN_START - lasttouch) / 86400 )) )
    fi
done

# Sort the old-stuff list biggest first, carrying all four columns together.
if (( ${#STALE_NAME} > 1 )); then
    typeset -a stale_packed sorted
    typeset -i i
    for (( i = 1; i <= ${#STALE_NAME}; i++ )); do
        stale_packed+=( "${(l:12::0:)STALE_SIZE[i]}|$i" )
    done
    sorted=( ${(On)stale_packed} )
    typeset -a n2 w2 s2 a2
    typeset item
    for item in "${sorted[@]}"; do
        i=${item#*|}
        n2+=( "${STALE_NAME[i]}" ); w2+=( "${STALE_WHERE[i]}" )
        s2+=( "${STALE_SIZE[i]}" ); a2+=( "${STALE_AGE[i]}" )
    done
    STALE_NAME=( "${n2[@]}" ); STALE_WHERE=( "${w2[@]}" )
    STALE_SIZE=( "${s2[@]}" ); STALE_AGE=( "${a2[@]}" )
fi

# ============================================ notes, smart folders, report

typeset REPORTPATH=''

# ---------------------------------------------------------------------------
# "See everything in here" view.
#
# Sorting by month is great for tidiness and terrible for "which month was
# that picture in?". This drops a Smart Folder into each category folder: one
# double-click and the Finder lists every item in that category, flat, all
# months together, with thumbnails. Nothing runs; Spotlight builds the list
# when it is opened, so it is always current.
# ---------------------------------------------------------------------------
jan_write_smart_folder() {        # $1 = category folder  $2 = category name
    local dir=$1 cat=$2
    local out="$dir/_All ${cat}.savedSearch"
    [[ -e $out ]] && return 0

    local query='((kMDItemContentTypeTree != "public.folder"cd) && (kMDItemFSName != "_All *"cd))'
    local qesc pesc cesc
    jan_html_r "$query"; qesc=$REPLY
    jan_html_r "$dir";   pesc=$REPLY
    jan_html_r "All $cat"; cesc=$REPLY

    {
        print -r -- '<?xml version="1.0" encoding="UTF-8"?>'
        print -r -- '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">'
        print -r -- '<plist version="1.0">'
        print -r -- '<dict>'
        print -r -- '  <key>CompatibleVersion</key><integer>1</integer>'
        print -r -- "  <key>RawQuery</key><string>${qesc}</string>"
        print -r -- '  <key>RawQueryDict</key>'
        print -r -- '  <dict>'
        print -r -- '    <key>FinderFilesOnly</key><true/>'
        print -r -- "    <key>RawQuery</key><string>${qesc}</string>"
        print -r -- '    <key>SearchScopes</key>'
        print -r -- "    <array><string>${pesc}</string></array>"
        print -r -- '    <key>UserFilesOnly</key><true/>'
        print -r -- '  </dict>'
        print -r -- '  <key>SearchCriteria</key>'
        print -r -- '  <dict>'
        print -r -- '    <key>AnyAttributeContains</key><string></string>'
        print -r -- '    <key>FXCriteriaSlices</key><array/>'
        print -r -- '    <key>FXScope</key><integer>0</integer>'
        print -r -- '    <key>FXScopeArrayOfPaths</key>'
        print -r -- "    <array><string>${pesc}</string></array>"
        print -r -- "    <key>displayName</key><string>${cesc}</string>"
        print -r -- '  </dict>'
        print -r -- '</dict>'
        print -r -- '</plist>'
    } > "$out" 2>/dev/null || { rm -f -- "$out" 2>/dev/null; return 1 }

    # If this Mac disagrees about the format, take the file away again rather
    # than leave a broken-looking item sitting in the person's folder.
    if (( $+commands[plutil] )); then
        if ! plutil -lint "$out" >/dev/null 2>&1; then
            rm -f -- "$out" 2>/dev/null
            jan_log "smart folder rejected by plutil: $out" 'WARN'
            return 1
        fi
    fi
    return 0
}

if (( APPLY )); then
    # The short explanatory note, for the categories whose name is not obvious
    typeset cat notefile
    typeset -A seencat
    for cat in "${MOVE_FOLDER[@]}"; do
        cat=${cat%%/*}
        [[ -n ${seencat[$cat]:-} ]] && continue
        seencat[$cat]=1
        [[ -n ${JAN_CATEGORY_NOTES[$cat]:-} ]] || continue
        notefile="$TARGET/$cat/$JAN_NOTE_NAME"
        [[ -e $notefile ]] && continue
        {
            print -r -- "$cat"
            printf '=%.0s' {1..${#cat}}; print -r --
            print -r --
            print -r -- "${JAN_CATEGORY_NOTES[$cat]}"
            print -r --
            print -r -- 'Put here automatically by Tidy My Downloads. Nothing was deleted.'
            print -r -- 'To undo, run "Put Everything Back" from the Tidy My Downloads folder.'
        } > "$notefile" 2>/dev/null
    done

    # Every category folder that exists gets a flat "see everything" view, not
    # just the ones touched on this run, so it heals itself.
    for d in "$TARGET"/*(/DN); do
        [[ ${MANAGED[(Ie)${d:t}]} -gt 0 ]] || continue
        typeset -a subdirs=( "$d"/*(/DN) )
        (( ${#subdirs} )) || continue
        jan_write_smart_folder "$d" "${d:t}"
    done
fi

# ------------------------------------------------------------- HTML report

jan_write_report() {
    local out="$TARGET/$JAN_REPORT_NAME"
    local -a h
    local -i i total=0
    local esc lnk url

    for (( i = 1; i <= ${#MOVE_SIZE}; i++ )); do (( total += MOVE_SIZE[i] )); done

    h+=( '<!doctype html><html><head><meta charset="utf-8">' )
    h+=( '<meta name="viewport" content="width=device-width,initial-scale=1">' )
    h+=( '<title>Where are my files</title>' )
    h+=( '<style>' )
    h+=( 'body{font-family:-apple-system,BlinkMacSystemFont,"SF Pro Text","Helvetica Neue",sans-serif;max-width:900px;margin:40px auto;padding:0 20px;color:#1a1a1a;background:#fff;line-height:1.6}' )
    h+=( 'h1{font-size:26px;margin-bottom:4px} h2{font-size:18px;margin-top:36px;border-bottom:1px solid #e5e5e5;padding-bottom:6px}' )
    h+=( '.sub{color:#666;margin-top:0} .box{background:#f6f8fa;border:1px solid #e5e5e5;border-radius:8px;padding:14px 18px;margin:18px 0}' )
    h+=( 'table{border-collapse:collapse;width:100%;font-size:14px} td,th{text-align:left;padding:6px 10px;border-bottom:1px solid #eee;vertical-align:top}' )
    h+=( 'th{background:#fafafa;font-weight:600} td.r{text-align:right;white-space:nowrap;color:#666}' )
    h+=( '#f{width:100%;padding:10px 12px;font-size:15px;border:1px solid #ccc;border-radius:6px;margin:10px 0}' )
    h+=( 'a{color:#0b5fff;text-decoration:none} a:hover{text-decoration:underline}' )
    h+=( '.none{color:#666;font-style:italic} .ok{color:#137333;font-weight:600}' )
    h+=( '.wrap{overflow-x:auto}' )
    h+=( '@media(prefers-color-scheme:dark){body{background:#161616;color:#e8e8e8}.box{background:#1f1f1f;border-color:#333}' )
    h+=( 'th{background:#1f1f1f}td,th{border-color:#2a2a2a}#f{background:#1f1f1f;color:#e8e8e8;border-color:#444}a{color:#6fa8ff}}' )
    h+=( '</style></head><body>' )

    h+=( '<h1>Where are my files</h1>' )
    jan_date_r $RUN_START
    h+=( "<p class=\"sub\">Tidied on $REPLY</p>" )

    jan_format_size $total; local totaltxt=$REPLY
    jan_html_r "$TARGET"; local targettxt=$REPLY
    h+=( '<div class="box">' )
    h+=( "<p><span class=\"ok\">Nothing was deleted.</span> ${#MOVE_NAME} item(s) were moved into folders inside <b>${targettxt}</b>, a total of ${totaltxt}.</p>" )
    h+=( "<p>Only things older than ${GRACE} days are ever moved, so anything you downloaded recently is still sitting in Downloads where you left it.</p>" )
    h+=( '<p>Changed your mind? Double-click <b>Put Everything Back</b> in the Tidy My Downloads folder and every file returns to exactly where it was.</p>' )
    (( TAGGED > 0 )) && h+=( "<p>${TAGGED} of them also got the blue Finder tag <b>${JAN_TAG_NAME}</b>, so you can click that tag in any Finder sidebar to see the whole lot at once.</p>" )
    h+=( '</div>' )

    if (( ${#MOVE_NAME} > 0 )); then
        h+=( '<h2>What moved where</h2>' )
        h+=( '<p>Type below to find something - for example <b>invoice</b>, or <b>.pdf</b>.</p>' )
        h+=( '<input id="f" placeholder="Search your moved files..." oninput="flt()">' )
        h+=( '<div class="wrap"><table id="t"><tr><th>Item</th><th>Now lives in</th><th class="r">Size</th></tr>' )
        for (( i = 1; i <= ${#MOVE_NAME}; i++ )); do
            jan_url_r "${MOVE_DEST[i]}"; url="file://$REPLY"
            jan_html_r "$url";              lnk=$REPLY
            jan_html_r "${MOVE_NAME[i]}";   local nm=$REPLY
            jan_html_r "${MOVE_FOLDER[i]}"; local fd=$REPLY
            jan_format_size ${MOVE_SIZE[i]}; local sz=$REPLY
            h+=( "<tr><td><a href=\"$lnk\">$nm</a></td><td>$fd</td><td class=\"r\">$sz</td></tr>" )
        done
        h+=( '</table></div>' )
    fi

    if (( ${#LEFT_NAME} > 0 )); then
        h+=( '<h2>Left exactly where they were</h2>' )
        h+=( '<div class="wrap"><table><tr><th>Item</th><th>Why</th></tr>' )
        for (( i = 1; i <= ${#LEFT_NAME}; i++ )); do
            jan_html_r "${LEFT_NAME[i]}";   local ln=$REPLY
            jan_html_r "${LEFT_REASON[i]}"; local lr=$REPLY
            h+=( "<tr><td>$ln</td><td>$lr</td></tr>" )
        done
        h+=( '</table></div>' )
    fi

    h+=( '<h2>Old clutter you might not need</h2>' )
    if (( ${#STALE_NAME} > 0 )); then
        local -i stotal=0
        for (( i = 1; i <= ${#STALE_SIZE}; i++ )); do (( stotal += STALE_SIZE[i] )); done
        jan_format_size $stotal; local stotaltxt=$REPLY
        jan_html_r "${(j:, :)${(o)JAN_RECORDS_CATEGORIES}}"; local exempt=$REPLY
        h+=( "<div class=\"box\"><p>These have not changed in over ${STALE} days and take up <b>${stotaltxt}</b>." )
        h+=( ' <b>Nothing here has been deleted or moved for you</b> - this is only a list. Delete anything you recognise as junk, and ignore the rest.</p>' )
        h+=( "<p style=\"color:#666;font-size:14px\">macOS records when a file last <i>changed</i> more reliably than when you last <i>opened</i> it, so read this as \"unchanged\", not \"unused\". Your ${exempt} are never listed here.</p></div>" )
        h+=( '<div class="wrap"><table><tr><th>Item</th><th>Where</th><th class="r">Size</th><th class="r">Age</th></tr>' )
        for (( i = 1; i <= ${#STALE_NAME}; i++ )); do
            jan_html_r "${STALE_NAME[i]}";  local sn=$REPLY
            jan_html_r "${STALE_WHERE[i]}"; local sw=$REPLY
            jan_format_size ${STALE_SIZE[i]}; local ss=$REPLY
            h+=( "<tr><td>$sn</td><td>$sw</td><td class=\"r\">$ss</td><td class=\"r\">${STALE_AGE[i]} days</td></tr>" )
        done
        h+=( '</table></div>' )
    else
        h+=( '<p class="none">Nothing old enough to bother you about. Your Downloads folder is in good shape.</p>' )
    fi

    h+=( '<h2>Do not know which month it was in?</h2>' )
    h+=( '<div class="box">' )
    h+=( '<p>Inside each folder there is a Smart Folder called <b>_All Photos</b>, <b>_All Documents</b> and so on.</p>' )
    h+=( '<p><b>Double-click it and you see everything in that folder in one flat list</b> - every month together, with thumbnails, sortable by name, date or size. It keeps itself up to date.</p>' )
    h+=( '<p style="color:#666;font-size:14px">Or just press Command-Space and type the name. Spotlight looks inside all of these folders too.</p>' )
    h+=( '</div>' )

    h+=( '<script>function flt(){var q=document.getElementById("f").value.toLowerCase();' )
    h+=( 'var rows=document.getElementById("t").rows;for(var i=1;i<rows.length;i++){' )
    h+=( 'rows[i].style.display=rows[i].innerText.toLowerCase().indexOf(q)>-1?"":"none";}}</script>' )
    h+=( '</body></html>' )

    print -rl -- "${h[@]}" > "$out" 2>/dev/null || return 1
    REPORTPATH=$out
    return 0
}

if (( APPLY )); then
    if ! jan_write_report; then
        jan_log 'could not write the HTML report' 'WARN'
        REPORTPATH=''
    fi
fi

# ----------------------------------------------------------------- summary

typeset -i MOVEDBYTES=0 STALEBYTES=0 k
for (( k = 1; k <= ${#MOVE_SIZE};  k++ )); do (( MOVEDBYTES += MOVE_SIZE[k] ));  done
for (( k = 1; k <= ${#STALE_SIZE}; k++ )); do (( STALEBYTES += STALE_SIZE[k] )); done

jan_say ''
jan_format_size $MOVEDBYTES
if (( APPLY )); then
    jan_say "   Moved      : ${#MOVE_NAME} item(s), $REPLY" "$C_GRN"
else
    jan_say "   Would move : ${#MOVE_NAME} item(s), $REPLY" "$C_CYN"
fi

typeset -A BYCAT
for (( k = 1; k <= ${#MOVE_FOLDER}; k++ )); do
    cat=${MOVE_FOLDER[k]%%/*}
    BYCAT[$cat]=$(( ${BYCAT[$cat]:-0} + 1 ))
done
for cat in ${(ko)BYCAT}; do
    jan_say "                $(printf '%-20s %s' "$cat" "${BYCAT[$cat]}")"
done

jan_say "   Kept back  : $SKIPPED item(s) too recent, hidden, or still in use"
(( ${#LEFT_NAME} > 0 )) && jan_say "   Left alone : ${#LEFT_NAME} item(s) - listed in the report" "$C_YEL"
(( TAGGED > 0 ))        && jan_say "   Tagged     : $TAGGED item(s) marked '$JAN_TAG_NAME' in the Finder"
jan_format_size $STALEBYTES
jan_say "   Old stuff  : ${#STALE_NAME} item(s), $REPLY - REPORTED ONLY, nothing deleted"
jan_say ''
if [[ -n $REPORTPATH ]]; then
    jan_say '   Full details, and a search box to find anything:'
    jan_say "   $REPORTPATH" "$C_CYN"
    jan_say ''
fi

jan_log "=== done: moved=${#MOVE_NAME} skipped=$SKIPPED leftAlone=${#LEFT_NAME} stale=${#STALE_NAME} tagged=$TAGGED ==="

if (( NOTIFY && APPLY )); then
    if (( ${#MOVE_NAME} > 0 )); then
        jan_format_size $MOVEDBYTES
        jan_notify "$JAN_TOOL_NAME" "Tidied ${#MOVE_NAME} items ($REPLY). Nothing was deleted."
    else
        jan_notify "$JAN_TOOL_NAME" 'Nothing needed tidying today.'
    fi
fi

exit $EXITCODE
