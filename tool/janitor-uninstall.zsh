#!/bin/zsh
# ---------------------------------------------------------------------------
# Removes the weekly schedule. Touches none of your files.
#
# Deliberately does NOT un-sort anything. Moving hundreds of items back is a
# far bigger risk than leaving them tidy, and tidy is what was asked for.
# To reverse the sorting, use "Put Everything Back" instead.
# ---------------------------------------------------------------------------

emulate -L zsh
setopt extended_glob no_nomatch no_unset

typeset HERE=${0:A:h}
[[ -r $HERE/janitor-lib.zsh ]] && source "$HERE/janitor-lib.zsh"

typeset -i NOPAUSE=0
[[ ${1:-} == '--no-pause' ]] && NOPAUSE=1

say() { print -r -- "${2:-}${1:-}${C_OFF:-}" }

typeset -i removed=0

# The current label, plus every label an older version of this tool used.
typeset label
for label in 'com.tidymydownloads.weekly' 'com.downloadsjanitor.weekly'; do
    typeset plist="$HOME/Library/LaunchAgents/${label}.plist"
    typeset -i wasthere=0

    if launchctl print "gui/${UID}/${label}" >/dev/null 2>&1; then wasthere=1; fi
    [[ -f $plist ]] && wasthere=1

    if (( wasthere )); then
        launchctl bootout "gui/${UID}/${label}" >/dev/null 2>&1 ||
            launchctl unload -w "$plist" >/dev/null 2>&1
        rm -f -- "$plist" 2>/dev/null
        say "   Removed the weekly schedule: $label" "${C_GRN:-}"
        removed=1
    fi
done

# The Finder right-click item is also ours, so it goes too.
typeset service="$HOME/Library/Services/Tidy My Downloads.workflow"
if [[ -d $service ]]; then
    rm -rf -- "$service" 2>/dev/null
    /System/Library/CoreServices/pbs -flush >/dev/null 2>&1
    say '   Removed the Finder right-click shortcut.' "${C_GRN:-}"
    removed=1
fi

say ''
if (( ! removed )); then
    say '   There was no weekly schedule to remove.' "${C_CYN:-}"
fi
say ''
say '   Your files have NOT been touched.' "${C_GRN:-}"
say '   Everything stays exactly where it is, tidy and findable.'
say ''
say '   If you would rather have your Downloads folder back the way'
say '   it was, close this and double-click "Put Everything Back".'
say ''

if (( ! NOPAUSE )); then
    print -n -- '   Press Return to close this window...'
    typeset dummy=''
    read -r dummy 2>/dev/null
fi
exit 0
