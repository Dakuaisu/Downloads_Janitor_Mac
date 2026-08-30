#!/bin/zsh
# Put Everything Back - double-click this file to undo the last tidy-up.

emulate -L zsh
typeset HERE=${0:A:h}
typeset SCRIPT="$HERE/tool/janitor-undo.zsh"

if [[ ! -r $SCRIPT ]]; then
    print -r --
    print -r -- '   The tool files are missing.'
    print -r --
    print -r -- '   This usually happens when the folder is opened straight from'
    print -r -- '   inside the zip file. macOS will not run it from there.'
    print -r --
    print -r -- '   Please do this instead:'
    print -r -- '     1. Double-click the zip file to unpack it'
    print -r -- '     2. Open the folder that appears'
    print -r -- '     3. Double-click this file again'
    print -r --
    print -n -- '   Press Return to close this window...'
    typeset dummy=''
    read -r dummy 2>/dev/null
    exit 1
fi

/bin/zsh "$SCRIPT"
print -r --
print -n -- '   Press Return to close this window...'
typeset dummy=''
read -r dummy 2>/dev/null
exit 0
