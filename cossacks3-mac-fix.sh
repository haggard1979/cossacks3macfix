#!/bin/bash
# =============================================================================
#  Cossacks 3 – Mac fix (CrossOver / Wine on macOS)
#  https://github.com/haggard1979/cossacks3macfix
#
#  Fixes two long-standing rendering bugs when running the Windows (Steam)
#  version of Cossacks 3 through CrossOver/Wine on macOS:
#
#   1. Black units, buildings and trees (WineHQ bug 44560)
#      -> a few GLSL shaders divide a float by an int uniform, which Apple's
#         strict OpenGL compiler rejects. We add the missing float() casts.
#
#   2. Empty / transparent minimap (WineHQ bug 45252)
#      -> the minimap reads its render target back through a Pixel Buffer
#         Object (PBO); on macOS the texture ends up filled with unrelated
#         buffer data. We patch one tiny getter in cossacks.exe so the
#         minimap skips the PBO path (6 bytes, used only by the minimap).
#
#  Usage:
#     ./cossacks3-mac-fix.sh                     # auto-detect game folder
#     ./cossacks3-mac-fix.sh "/path/to/Cossacks 3"
#     ./cossacks3-mac-fix.sh --restore ["/path/to/Cossacks 3"]
#
#  A backup of every changed file is written to
#     <game folder>/_mac_fix_backup_<date>/
#  before anything is modified. The script is safe to run more than once.
#
#  No game files are included in this script – it only edits your own copy.
#  Use at your own risk. Single-player recommended with the patched exe.
# =============================================================================

set -u

# --- exe patch definition ----------------------------------------------------
# Getter TXMiniMap.GetPBOEnable:  mov eax,[GLPBOSupport]; mov al,[eax]; ret
# followed by the first bytes of the next function (to make the match unique).
EXE_ORIG_HEX="a1ecc38f008a00c384d27408"
# Replacement:                    xor eax,eax; ret; nop x4; ret
EXE_FIX_HEX="31c0c390909090c384d27408"

# --- helpers -----------------------------------------------------------------
info()  { printf '  %s\n' "$*"; }
ok()    { printf '  \xe2\x9c\x94 %s\n' "$*"; }
warn()  { printf '  ! %s\n' "$*"; }
die()   { printf '\n  \xe2\x9c\x98 %s\n\n' "$*" >&2; exit 1; }

command -v perl >/dev/null 2>&1 || die "perl not found (it normally ships with macOS)."

# Count non-overlapping occurrences of a hex byte pattern in a file.
count_hex() {
    perl -e '
        my ($file, $hex) = @ARGV;
        open(my $fh, "<:raw", $file) or die "cannot open $file\n";
        local $/; my $d = <$fh>; close $fh;
        my $p = pack("H*", $hex);
        my $n = () = $d =~ /\Q$p\E/g;
        print $n;
    ' "$1" "$2"
}

# Replace a hex byte pattern (must occur exactly once) in a file, in place.
replace_hex() {
    perl -e '
        my ($file, $from, $to) = @ARGV;
        open(my $fh, "<:raw", $file) or die "cannot open $file\n";
        local $/; my $d = <$fh>; close $fh;
        my ($f, $t) = (pack("H*", $from), pack("H*", $to));
        my $n = ($d =~ s/\Q$f\E/$t/g);
        die "expected exactly 1 match, found $n\n" unless $n == 1;
        open($fh, ">:raw", $file) or die "cannot write $file\n";
        print $fh $d; close $fh;
    ' "$1" "$2" "$3"
}

find_game_dir() {
    local base="$HOME/Library/Application Support/CrossOver/Bottles"
    local d
    for d in "$base"/*/"drive_c/Program Files (x86)/Steam/steamapps/common/Cossacks 3" \
             "$base"/*/"drive_c/Program Files/Steam/steamapps/common/Cossacks 3" \
             "$base"/*/"drive_c/GOG Games/Cossacks 3"; do
        if [ -f "$d/cossacks.exe" ]; then
            printf '%s\n' "$d"
            return 0
        fi
    done
    return 1
}

# --- arguments ---------------------------------------------------------------
MODE="fix"
if [ "${1:-}" = "--restore" ]; then MODE="restore"; shift; fi
if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
    sed -n '3,29p' "$0" | sed 's/^# \{0,1\}//'
    exit 0
fi

GAME="${1:-}"
if [ -z "$GAME" ]; then
    GAME="$(find_game_dir)" || die "Could not find Cossacks 3 automatically.
     Run the script again with the game folder as argument, e.g.
     ./cossacks3-mac-fix.sh \"/path/to/Cossacks 3\"
     (Tip: type the command, a space, then drag the folder into Terminal.)"
fi
GAME="${GAME%/}"

echo
echo "  Cossacks 3 – Mac fix"
echo "  Game folder: $GAME"
echo

[ -f "$GAME/cossacks.exe" ]  || die "cossacks.exe not found in this folder."
[ -d "$GAME/data/shaders" ]  || die "data/shaders not found in this folder."

# --- restore -----------------------------------------------------------------
if [ "$MODE" = "restore" ]; then
    LATEST="$(ls -1d "$GAME"/_mac_fix_backup_* 2>/dev/null | sort | tail -n 1)"
    [ -n "$LATEST" ] || die "No backup folder (_mac_fix_backup_*) found."
    info "Restoring from: $(basename "$LATEST")"
    ( cd "$LATEST" && find . -type f ) | while IFS= read -r rel; do
        rel="${rel#./}"
        cp -p "$LATEST/$rel" "$GAME/$rel" && ok "restored $rel"
    done
    echo
    ok "Done. The game is back to its original state."
    echo
    exit 0
fi

# --- fix ---------------------------------------------------------------------
STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP="$GAME/_mac_fix_backup_$STAMP"
BACKED_UP=0

backup_file() {   # $1 = path relative to $GAME
    mkdir -p "$BACKUP/$(dirname "$1")" || die "cannot create backup folder"
    cp -p "$GAME/$1" "$BACKUP/$1"     || die "backup of $1 failed – nothing changed"
    BACKED_UP=$((BACKED_UP + 1))
}

# 1) Shaders ------------------------------------------------------------------
echo "  [1/2] Shaders (black units, buildings, trees)"

# Perl substitutions: add explicit float() casts where an int uniform is used
# in float arithmetic. Each pattern only matches the unfixed form, so running
# the script twice changes nothing.
SHADER_PERL='
    s#1\.0/shadowSize\b#1.0/float(shadowSize)#g;
    s#int\(randValue\*randMax\)#int(randValue*float(randMax))#g;
    s#/hmapW\b#/float(hmapW)#g;
    s#/hmapH\b#/float(hmapH)#g;
    s#\(hmapW/128\.0\)#(float(hmapW)/128.0)#g;
'

SHADERS_CHANGED=0
TMP="$(mktemp "${TMPDIR:-/tmp}/c3fix.XXXXXX")" || die "mktemp failed"
while IFS= read -r f; do
    rel="${f#"$GAME"/}"
    perl -pe "$SHADER_PERL" "$f" > "$TMP" || die "perl failed on $rel"
    if ! cmp -s "$f" "$TMP"; then
        backup_file "$rel"
        cat "$TMP" > "$f" || die "could not write $rel"
        SHADERS_CHANGED=$((SHADERS_CHANGED + 1))
    fi
done <<EOF
$(find "$GAME/data/shaders" -type f \( -name '*.frag' -o -name '*.vert' \))
EOF
rm -f "$TMP"

if [ "$SHADERS_CHANGED" -gt 0 ]; then
    ok "$SHADERS_CHANGED shader files fixed"
else
    ok "shaders already fixed (nothing to do)"
fi

# 2) Minimap (cossacks.exe) ---------------------------------------------------
echo
echo "  [2/2] Minimap (cossacks.exe)"
EXE="$GAME/cossacks.exe"
N_ORIG="$(count_hex "$EXE" "$EXE_ORIG_HEX")"
N_FIX="$(count_hex "$EXE" "$EXE_FIX_HEX")"

if [ "$N_FIX" = "1" ] && [ "$N_ORIG" = "0" ]; then
    ok "cossacks.exe already patched (nothing to do)"
elif [ "$N_ORIG" = "1" ]; then
    backup_file "cossacks.exe"
    replace_hex "$EXE" "$EXE_ORIG_HEX" "$EXE_FIX_HEX" || die "patching cossacks.exe failed"
    ok "cossacks.exe patched (6 bytes changed)"
else
    warn "Could not find the expected code in cossacks.exe (found $N_ORIG matches)."
    warn "Your game version is probably different from the one this fix was made for."
    warn "The shader fix was still applied; the minimap fix was skipped."
fi

# --- summary -----------------------------------------------------------------
echo
if [ "$BACKED_UP" -gt 0 ]; then
    info "Backup of $BACKED_UP original file(s): $(basename "$BACKUP")"
    info "To undo:  ./cossacks3-mac-fix.sh --restore \"$GAME\""
fi
echo
info "Note: a Steam update or \"Verify integrity of game files\" will undo the"
info "fix. Just run this script again afterwards."
echo
