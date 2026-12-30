#!/usr/bin/env bash

# NOTE(fork): Google Lens for a screen region. The capture goes straight to Google's own image
# upload, so no third-party image host is involved. It is the browser that uploads it, from a page
# made here that sends itself off: Google only shows a picture to whoever uploaded it, so a link
# from an upload made with curl opens on results with no picture and nothing found.
#
# lens.google.com/v3/upload is the address to use. The older www.google.com/searchbyimage/upload
# answers a browser with the cookie consent page, whatever has been agreed to before.
#
# The first argument is the capture of the region, which the shell picks with its own region
# picker (see modules/areapicker/AreaPicker.qml). Any further arguments are the browser command to
# open the result in (Nexus → Apps → Web browser); with none, the desktop's default browser is used.

image=$1
shift
[ -f "$image" ] || exit 0

# Google goes by where the computer is otherwise, unless signed in
lang=${LC_ALL:-${LC_MESSAGES:-$LANG}}
lang=${lang%%[_.@]*}
[[ $lang =~ ^[a-z]{2,3}$ ]] || lang=en

# Only readable by the user, as the capture is in it
page=$(mktemp --suffix=.html "${XDG_RUNTIME_DIR:-/tmp}/caelestia-lens-XXXXXX") || exit 1

{
    cat <<EOF
<!doctype html>
<meta charset="utf-8">
<meta name="referrer" content="no-referrer">
<title>Google Lens</title>
<style>body { background: #1f1f23 }</style>
<form method="post" enctype="multipart/form-data" action="https://lens.google.com/v3/upload?hl=$lang"><input type="file" name="encoded_image" hidden></form>
<script>
const data = Uint8Array.from(atob(\`
EOF
    base64 -- "$image"
    cat <<'EOF'
`), c => c.charCodeAt(0));
const files = new DataTransfer();
files.items.add(new File([data], "region.png", { type: "image/png" }));
document.querySelector("input").files = files.files;
document.forms[0].submit();
</script>
EOF
} >"$page"

if [ $# -gt 0 ]; then
    setsid -f "$@" "$page" >/dev/null 2>&1
else
    # By its desktop file: xdg-open would go by what opens HTML files, which can be a text editor
    browser=$(xdg-settings get default-web-browser 2>/dev/null)
    { [ -n "$browser" ] && gtk-launch "$browser" "$page" >/dev/null 2>&1; } || xdg-open "$page" >/dev/null 2>&1
fi
notify-send -a caelestia-shell "Google Lens" "Analysis opened in your browser"

# Long enough for a browser that still has to start
sleep 60
rm -f -- "$page"
