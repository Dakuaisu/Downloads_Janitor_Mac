#!/bin/zsh
# ---------------------------------------------------------------------------
# Tidy My Downloads - the thing a person actually runs.
#
# Five steps, all optional, nothing surprising:
#   1. Ask how old something must be before it is moved. Default 30 days.
#   2. Show a preview for that answer. Always. Nothing is moved yet.
#   3. Ask permission to tidy. The default is no. Saying no offers another
#      go at step 1 with a different number of days.
#   4. Ask permission to repeat weekly, using the same number of days.
#   5. Ask permission to add a Finder right-click item. The default is no.
# ---------------------------------------------------------------------------

emulate -L zsh
setopt extended_glob no_nomatch no_unset

typeset HERE=${0:A:h}
typeset PKGROOT=${HERE:h}

if [[ ! -r $HERE/janitor-lib.zsh ]]; then
    print -u2 ''
    print -u2 '  Some files are missing.'
    print -u2 '  Please unzip the whole "Tidy My Downloads" folder, then run this again.'
    print -u2 ''
    exit 2
fi
source "$HERE/janitor-lib.zsh" || exit 2

typeset CORE="$HERE/janitor-core.zsh"
typeset LAUNCHER="$PKGROOT/Tidy My Downloads.command"
typeset -i NOPAUSE=0
[[ ${1:-} == '--no-pause' ]] && NOPAUSE=1

# How old something must be before it is tidied away. Chosen in step 1, and
# passed to every run, including the weekly one.
typeset -i GRACE=30

# Files that arrive by download or AirDrop are flagged by macOS. Clearing that
# flag on our own folder needs no admin rights and stops the security prompts.
if (( $+commands[xattr] )); then
    xattr -d -r com.apple.quarantine "$PKGROOT" >/dev/null 2>&1
fi
chmod +x "$PKGROOT"/*.command "$HERE"/*.zsh >/dev/null 2>&1

say()  { print -r -- "${2:-}${1:-}${C_OFF}" }

ask() {
    print -r --
    print -n -- "   $1 "
    print -n -- "[y/N] "
    local a=''
    read -r a || return 1
    a=${a## }; a=${a%% }
    jan_lower_r "$a"
    [[ $REPLY == (y|yes|ja|oui|si|sim|yep|ok) ]]
}

pause_here() {
    (( NOPAUSE )) && return 0
    print -r --
    print -n -- "   Press Return to close this window..."
    local dummy=''
    read -r dummy 2>/dev/null
    return 0
}

xmlesc() { jan_html_r "$1"; print -r -- "$REPLY" }

# Ask how old something must be before it counts as settled. A plain number
# of days, not a numbered menu - "3" should mean three days, not "option 3".
ask_grace() {
    local a=''
    local -i tries=0

    say ''
    say '   Anything NEWER than your answer is never touched.' "$C_CYN"
    say ''
    say '   Most people pick 30. As a guide:'
    say ''
    say '        7  = older than a week'
    say '       30  = older than a month        (recommended)'
    say '       90  = older than three months'
    say '      365  = older than a year'
    say ''

    while (( tries < 3 )); do
        (( tries++ ))
        print -n -- '   How many days old? [30] '
        if ! read -r a; then a=''; fi
        a=${a## }; a=${a%% }

        if [[ -z $a ]]; then GRACE=30; break; fi
        if [[ $a == <-> ]]; then
            # 10# forces base ten. Without it, someone typing 010 would get
            # eight days, because a leading zero means octal in arithmetic.
            GRACE=$(( 10#$a ))
            (( GRACE > 100000 )) && GRACE=100000
            break
        fi
        say ''
        say '   Please type a whole number of days, for example 30.' "$C_YEL"
        say ''
        GRACE=30
    done

    say ''
    if (( GRACE == 0 )); then
        say '   Chosen: everything, including things downloaded today.' "$C_YEL"
        say '   Nothing is deleted, and Put Everything Back still undoes it all.'
    elif (( GRACE < 7 )); then
        say "   Chosen: older than $GRACE day(s)." "$C_YEL"
        say '   That is quite recent - things you are still working with may move.'
    else
        say "   Chosen: older than $GRACE days. Anything newer stays put." "$C_GRN"
    fi
    return 0
}

# ---------------------------------------------------------------------------

register_weekly() {
    local logdir="$HOME/Library/Logs/TidyMyDownloads"
    mkdir -p -- "$logdir" "$HOME/Library/LaunchAgents" 2>/dev/null

    local core_x out_x err_x
    core_x=$(xmlesc "$CORE")
    out_x=$(xmlesc "$logdir/agent.out")
    err_x=$(xmlesc "$logdir/agent.err")

    {
        print -r -- '<?xml version="1.0" encoding="UTF-8"?>'
        print -r -- '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">'
        print -r -- '<plist version="1.0">'
        print -r -- '<dict>'
        print -r -- "  <key>Label</key><string>${JAN_LABEL}</string>"
        print -r -- '  <key>ProgramArguments</key>'
        print -r -- '  <array>'
        print -r -- '    <string>/bin/zsh</string>'
        print -r -- "    <string>${core_x}</string>"
        print -r -- '    <string>--apply</string>'
        print -r -- '    <string>--quiet</string>'
        print -r -- '    <string>--notify</string>'
        print -r -- '    <string>--grace-days</string>'
        print -r -- "    <string>${GRACE}</string>"
        print -r -- '    <string>--random-delay</string>'
        print -r -- '    <string>900</string>'
        print -r -- '  </array>'
        print -r -- '  <key>StartCalendarInterval</key>'
        print -r -- '  <dict>'
        print -r -- '    <key>Weekday</key><integer>0</integer>'
        print -r -- '    <key>Hour</key><integer>12</integer>'
        print -r -- '    <key>Minute</key><integer>0</integer>'
        print -r -- '  </dict>'
        print -r -- '  <key>RunAtLoad</key><false/>'
        print -r -- '  <key>ProcessType</key><string>Background</string>'
        print -r -- "  <key>StandardOutPath</key><string>${out_x}</string>"
        print -r -- "  <key>StandardErrorPath</key><string>${err_x}</string>"
        print -r -- '</dict>'
        print -r -- '</plist>'
    } > "$JAN_AGENT_PLIST" 2>/dev/null || return 1

    if (( $+commands[plutil] )); then
        plutil -lint "$JAN_AGENT_PLIST" >/dev/null 2>&1 || {
            rm -f -- "$JAN_AGENT_PLIST"; return 1
        }
    fi

    launchctl bootout "gui/${UID}/${JAN_LABEL}" >/dev/null 2>&1
    if ! launchctl bootstrap "gui/${UID}" "$JAN_AGENT_PLIST" >/dev/null 2>&1; then
        # Older macOS does not know "bootstrap".
        launchctl load -w "$JAN_AGENT_PLIST" >/dev/null 2>&1 || return 1
    fi

    launchctl print "gui/${UID}/${JAN_LABEL}" >/dev/null 2>&1 && return 0
    launchctl list 2>/dev/null | grep -q -- "$JAN_LABEL" && return 0
    return 1
}

install_quick_action() {
    local dir="$JAN_SERVICE_DIR/Contents"
    rm -rf -- "$JAN_SERVICE_DIR" 2>/dev/null
    mkdir -p -- "$dir" 2>/dev/null || return 1

    # The Quick Action just opens the same window you would get by
    # double-clicking, so there is nothing new to explain and nothing runs
    # invisibly in the background.
    local cmd="open -a Terminal ${(qq)LAUNCHER}"
    local cmd_x
    cmd_x=$(xmlesc "$cmd")

    {
        print -r -- '<?xml version="1.0" encoding="UTF-8"?>'
        print -r -- '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">'
        print -r -- '<plist version="1.0">'
        print -r -- '<dict>'
        print -r -- '  <key>CFBundleName</key><string>Tidy My Downloads</string>'
        print -r -- '  <key>CFBundleIdentifier</key><string>com.tidymydownloads.quickaction</string>'
        print -r -- '  <key>CFBundlePackageType</key><string>APPL</string>'
        print -r -- '  <key>CFBundleShortVersionString</key><string>1.0</string>'
        print -r -- '  <key>NSServices</key>'
        print -r -- '  <array>'
        print -r -- '    <dict>'
        print -r -- '      <key>NSMenuItem</key>'
        print -r -- '      <dict><key>default</key><string>Tidy My Downloads</string></dict>'
        print -r -- '      <key>NSMessage</key><string>runWorkflowAsService</string>'
        print -r -- '      <key>NSSendFileTypes</key><array/>'
        print -r -- '      <key>NSSendTypes</key><array/>'
        print -r -- '    </dict>'
        print -r -- '  </array>'
        print -r -- '</dict>'
        print -r -- '</plist>'
    } > "$dir/Info.plist" 2>/dev/null || return 1

    {
        print -r -- '<?xml version="1.0" encoding="UTF-8"?>'
        print -r -- '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">'
        print -r -- '<plist version="1.0">'
        print -r -- '<dict>'
        print -r -- '  <key>AMApplicationBuild</key><string>521</string>'
        print -r -- '  <key>AMApplicationVersion</key><string>2.10</string>'
        print -r -- '  <key>AMDocumentVersion</key><string>2</string>'
        print -r -- '  <key>actions</key>'
        print -r -- '  <array>'
        print -r -- '    <dict>'
        print -r -- '      <key>action</key>'
        print -r -- '      <dict>'
        print -r -- '        <key>AMAccepts</key>'
        print -r -- '        <dict>'
        print -r -- '          <key>Container</key><string>List</string>'
        print -r -- '          <key>Optional</key><true/>'
        print -r -- '          <key>Types</key><array><string>com.apple.cocoa.string</string></array>'
        print -r -- '        </dict>'
        print -r -- '        <key>AMActionVersion</key><string>2.0.3</string>'
        print -r -- '        <key>AMProvides</key>'
        print -r -- '        <dict>'
        print -r -- '          <key>Container</key><string>List</string>'
        print -r -- '          <key>Types</key><array><string>com.apple.cocoa.string</string></array>'
        print -r -- '        </dict>'
        print -r -- '        <key>ActionBundlePath</key><string>/System/Library/Automator/Run Shell Script.action</string>'
        print -r -- '        <key>ActionName</key><string>Run Shell Script</string>'
        print -r -- '        <key>ActionParameters</key>'
        print -r -- '        <dict>'
        print -r -- "          <key>COMMAND_STRING</key><string>${cmd_x}</string>"
        print -r -- '          <key>CheckedForUserDefaultShell</key><true/>'
        print -r -- '          <key>inputMethod</key><integer>0</integer>'
        print -r -- '          <key>shell</key><string>/bin/zsh</string>'
        print -r -- '          <key>source</key><string></string>'
        print -r -- '        </dict>'
        print -r -- '        <key>BundleIdentifier</key><string>com.apple.RunShellScript</string>'
        print -r -- '        <key>CFBundleVersion</key><string>2.0.3</string>'
        print -r -- '        <key>CanShowSelectedItemsWhenRun</key><false/>'
        print -r -- '        <key>CanShowWhenRun</key><true/>'
        print -r -- '        <key>Category</key><array><string>AMCategoryUtilities</string></array>'
        print -r -- '        <key>Class Name</key><string>RunShellScriptAction</string>'
        print -r -- '        <key>InputUUID</key><string>0B1CF0E2-7A11-4A31-9E8E-1D0E4B0A0001</string>'
        print -r -- '        <key>Keywords</key><array><string>Shell</string></array>'
        print -r -- '        <key>OutputUUID</key><string>0B1CF0E2-7A11-4A31-9E8E-1D0E4B0A0002</string>'
        print -r -- '        <key>UUID</key><string>0B1CF0E2-7A11-4A31-9E8E-1D0E4B0A0003</string>'
        print -r -- '        <key>UnlocalizedApplications</key><array><string>Automator</string></array>'
        print -r -- '        <key>arguments</key><dict/>'
        print -r -- '        <key>isViewVisible</key><integer>1</integer>'
        print -r -- '        <key>location</key><string>309.000000:253.000000</string>'
        print -r -- '      </dict>'
        print -r -- '      <key>isViewVisible</key><integer>1</integer>'
        print -r -- '    </dict>'
        print -r -- '  </array>'
        print -r -- '  <key>connectors</key><dict/>'
        print -r -- '  <key>workflowMetaData</key>'
        print -r -- '  <dict>'
        print -r -- '    <key>serviceInputTypeIdentifier</key><string>com.apple.Automator.nothing</string>'
        print -r -- '    <key>serviceOutputTypeIdentifier</key><string>com.apple.Automator.nothing</string>'
        print -r -- '    <key>serviceApplicationBundleID</key><string>com.apple.finder</string>'
        print -r -- '    <key>serviceApplicationPath</key><string>/System/Library/CoreServices/Finder.app</string>'
        print -r -- '    <key>presentationMode</key><integer>0</integer>'
        print -r -- '    <key>processesInput</key><integer>0</integer>'
        print -r -- '    <key>serviceProcessesInput</key><integer>0</integer>'
        print -r -- '    <key>workflowTypeIdentifier</key><string>com.apple.Automator.servicesMenu</string>'
        print -r -- '  </dict>'
        print -r -- '</dict>'
        print -r -- '</plist>'
    } > "$dir/document.wflow" 2>/dev/null || return 1

    if (( $+commands[plutil] )); then
        plutil -lint "$dir/Info.plist"     >/dev/null 2>&1 || return 1
        plutil -lint "$dir/document.wflow" >/dev/null 2>&1 || return 1
    fi

    # Nudge the Services menu so the new item shows up without a logout.
    /System/Library/CoreServices/pbs -flush >/dev/null 2>&1
    return 0
}

# ===========================================================================

say ''
say '   ============================================='
say '     TIDY MY DOWNLOADS'
say '   ============================================='
say ''
say '   This sorts your Downloads folder into tidy folders'
say '   like Photos, Documents and Spreadsheets.'
say ''
say '   It never deletes anything. Not ever.' "$C_GRN"
say '   You choose how old something must be before it moves.'
say ''

if [[ ! -r $CORE ]]; then
    say '   Some files are missing.' "$C_RED"
    say '   Please unzip the whole "Tidy My Downloads" folder, then run this again.'
    pause_here
    exit 2
fi

typeset -i rc=0

# ------------------------------------------------ steps 1 to 3: choose, look
# Pick an age, see exactly what that age would do, then either go ahead or
# pick a different age and look again. Nothing is moved anywhere in this loop.

while true; do

    say '   ---------------------------------------------'
    say '   STEP 1 of 5   How old is old enough to move?'
    say '   ---------------------------------------------'
    ask_grace

    say ''
    say '   ---------------------------------------------'
    say '   STEP 2 of 5   Have a look first'
    say '   ---------------------------------------------'
    say ''
    say '   Nothing will be moved yet. This is just a preview.' "$C_CYN"
    say ''
    say '   The first time you run this, macOS may ask whether Terminal'
    say '   can look inside your Downloads folder. Say yes, or this'
    say '   cannot see anything to tidy.' "$C_DIM"

    /bin/zsh "$CORE" --grace-days $GRACE
    rc=$?
    if (( rc == 2 )); then pause_here; exit 2; fi

    say '   ---------------------------------------------'
    say '   STEP 3 of 5   Shall I tidy it up?'
    say '   ---------------------------------------------'
    say ''
    say '   If you say yes, the items listed above move into folders'
    say '   inside your Downloads folder. Nothing leaves Downloads,'
    say '   and nothing is deleted.'
    say ''
    say '   You can undo all of it at any time by double-clicking'
    say '   "Put Everything Back".'

    if ask 'Tidy up my Downloads folder now?'; then break; fi

    say ''
    say '   Nothing has been changed.' "$C_CYN"

    if ask 'Try again with a different number of days?'; then
        say ''
        continue
    fi

    say ''
    say '   No problem - nothing was changed.' "$C_CYN"
    say '   Run this again whenever you like.'
    pause_here
    exit 0
done

/bin/zsh "$CORE" --apply --grace-days $GRACE
rc=$?
if (( rc == 2 )); then
    say '   Nothing was changed.' "$C_YEL"
    pause_here
    exit 2
fi

# ------------------------------------------------ step 3: ask to schedule

say '   ---------------------------------------------'
say '   STEP 4 of 5   Keep it tidy automatically?'
say '   ---------------------------------------------'
say ''
say '   I can do this once a week, quietly in the background,'
say '   every Sunday around midday, and show you a notification'
say '   afterwards so you always know it happened.'
say ''
say '   It will still never delete anything, and it will use the'
say "   same $GRACE days you just chose, so anything newer is left alone."

if ask 'Tidy up automatically once a week?'; then
    if register_weekly; then
        say ''
        say "   Done. Every Sunday around midday, using $GRACE days." "$C_GRN"
        say '   To stop it later, double-click "Remove Downloads Janitor".'
        say '   To change the number of days, just run this again.' "$C_DIM"
    else
        say ''
        say '   I could not set up the weekly schedule on this Mac.' "$C_YEL"
        say '   (Some work machines block this. Nothing else is affected.)'
        say '   Your Downloads folder is still tidied - just run this'
        say '   again whenever you want a clear-out.'
    fi
elif [[ -f $JAN_AGENT_PLIST ]]; then
    say ''
    say '   The weekly tidy-up from an earlier setup is still on, with the' "$C_YEL"
    say '   number of days you chose back then.' "$C_YEL"
    say '   To stop it, double-click "Remove Downloads Janitor".'
else
    say ''
    say '   Fine - no automatic tidying.' "$C_CYN"
    say '   Run this whenever you want a clear-out.'
fi

# -------------------------------------------- step 4: Finder right-click

say ''
say '   ---------------------------------------------'
say '   STEP 5 of 5   Add a Finder shortcut?'
say '   ---------------------------------------------'
say ''
say '   I can add "Tidy My Downloads" to the right-click menu in'
say '   the Finder, under Quick Actions, so you never have to come'
say '   back to this folder to run it.'

if ask 'Add the Finder right-click shortcut?'; then
    if install_quick_action; then
        say ''
        say '   Added. Right-click in any Finder window and look under' "$C_GRN"
        say '   Quick Actions (or the Services submenu).'
        say '   If it is not there yet, log out and back in once.' "$C_DIM"
    else
        say ''
        say '   I could not add the right-click shortcut on this Mac.' "$C_YEL"
        say '   Nothing else is affected.'
    fi
else
    say ''
    say '   No shortcut added.' "$C_CYN"
fi

say ''
say '   ============================================='
say '     All done.' "$C_GRN"
say '   ============================================='
say ''
say '   Open "Where are my files.html" in your Downloads folder'
say '   to see where everything went, with a search box.'
pause_here
exit 0
