#!/bin/sh
# Kanko plugin for Devin: print the copied prompt and the image paths of the latest ended round.
#
# Kanko 1.2.3 or newer writes two files at each round end: latest-round.json in its Application Support
# folder, and copied-prompt.md in the round folder. This script reads them and checks them against round.json.
# It reads local files only. It writes no file, opens no network connection, and never builds prompt text.
# The pointer is trusted as a file that Kanko wrote for this user. The checks below find a stale or damaged
# pointer. They do not defend against another program of the same user that writes a false pointer.

set -u

SUPPORTED_SCHEMA=1
MINIMUM_VERSION=1.2.3
MAX_POINTER_BYTES=1048576
MAX_PROMPT_BYTES=4194304
SITE='https://getkanko.com/?utm_source=agent-plugin&utm_campaign=kanko-agent-plugin'
AGAIN='End a round in Kanko, then run /kanko:round again.'

# Prints one message for the person, then ends the script.
stop() {
  printf '%s\n\n' 'Kanko did not load a round. Show the person the message below, then stop. Do not search for round files, and do not build a prompt from other files.'
  printf '%s\n' "$@"
  exit 1
}

# True when version $1 is plain digits and dots and is lower than the minimum.
is_older() {
  case $1 in
    '' | *[!0-9.]*) return 1 ;;
  esac
  printf '%s %s\n' "$1" "$MINIMUM_VERSION" | /usr/bin/awk '{
    if ($1 !~ /^[0-9]+(\.[0-9]+)*$/) exit 1
    split($1, a, "."); split($2, b, ".")
    for (i = 1; i <= 3; i++) { if (a[i] + 0 < b[i] + 0) exit 0; if (a[i] + 0 > b[i] + 0) exit 1 }
    exit 1
  }'
}

# Byte count of a file.
size_of() { wc -c < "$1" | tr -d ' '; }

[ "$(uname -s)" = Darwin ] || [ -n "${KANKO_PLUGIN_SUPPORT_FOLDER:-}" ] ||
  stop 'Kanko runs on a Mac only. Run this command in Devin Local on the Mac that saved the round.'
home=${HOME:-}
[ -n "$home" ] || stop 'The HOME folder is not set, so the Kanko folder cannot be found.'

support=${KANKO_PLUGIN_SUPPORT_FOLDER:-$home/Library/Application Support/Kanko}
support=${support%/}
case $support in
  /*) ;;
  *) stop 'KANKO_PLUGIN_SUPPORT_FOLDER must be an absolute path.' ;;
esac
app_store='This plugin reads rounds from the direct download of Kanko only. It does not support the Mac App Store copy yet.'
case $support/ in
  */Library/Containers/*) stop "$app_store" "Direct download: $SITE" ;;
esac
pointer=$support/latest-round.json

jq=/usr/bin/jq
[ -x "$jq" ] || jq=$(command -v jq 2>/dev/null) || jq=
[ -n "$jq" ] || stop 'This plugin needs the jq tool, which macOS 15 and newer include at /usr/bin/jq. Kanko needs macOS 26 or newer.'

# No pointer is a normal state: Kanko removes it when no ended round has a prompt file, for example while a round
# is open again. An empty file means the same: Kanko empties the file when it cannot remove it.
absent=no
if [ ! -e "$pointer" ] && [ ! -L "$pointer" ]; then
  absent=yes
elif [ ! -L "$pointer" ] && [ -f "$pointer" ] && [ ! -s "$pointer" ]; then
  absent=yes
fi
if [ "$absent" = yes ]; then
  app=${KANKO_PLUGIN_APP:-}
  if [ -z "$app" ]; then
    name=${support##*/}
    for candidate in "/Applications/$name.app" "$home/Applications/$name.app"; do
      if [ -d "$candidate" ]; then
        app=$candidate
        break
      fi
    done
  fi
  version=
  if [ -n "$app" ] && [ -f "$app/Contents/Info.plist" ]; then
    version=$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - "$app/Contents/Info.plist" 2>/dev/null) || version=
  else
    app=
  fi
  store_note=
  [ -d "$home/Library/Containers/com.drewschulz.kanko" ] && store_note=$app_store
  if [ -n "$version" ] && is_older "$version"; then
    stop "Kanko $version is on this Mac. This plugin needs Kanko $MINIMUM_VERSION or newer." \
      "Update Kanko. $AGAIN" "Download: $SITE" ${store_note:+"$store_note"}
  fi
  if [ -z "$app" ] && [ ! -d "$support" ]; then
    stop 'Kanko is not on this Mac, or it has not run yet.' 'Requires Kanko for Mac. Free trial.' \
      "Download: $SITE" ${store_note:+"$store_note"}
  fi
  stop 'Kanko has no ended round to load.' "$AGAIN" \
    'If you ended a round a moment ago, run the command again.' \
    "This plugin needs Kanko $MINIMUM_VERSION or newer." ${store_note:+"$store_note"}
fi

damaged="The file latest-round.json in the Kanko folder is damaged. $AGAIN"
[ -L "$pointer" ] && stop "The file latest-round.json in the Kanko folder is a link, so the plugin does not read it. $AGAIN"
[ -f "$pointer" ] || stop "$damaged"
[ -r "$pointer" ] || stop 'The file latest-round.json in the Kanko folder cannot be read. Check its permissions.'
[ "$(size_of "$pointer")" -le "$MAX_POINTER_BYTES" ] || stop "$damaged"

# One closed object: schemaVersion, roundID, endedAt, roundFolder, promptFile, images. No control character in a value.
verdict=$("$jq" -r -s --argjson supported "$SUPPORTED_SCHEMA" '
  def text: type == "string" and length > 0 and (explode | all(. >= 32 and . != 127));
  if length != 1 or (.[0] | type) != "object" then "damaged"
  else .[0]
    | if (.schemaVersion | type) != "number" then "damaged"
      elif .schemaVersion != $supported then
        (if .schemaVersion > $supported and (.schemaVersion | floor) == .schemaVersion
         then "newer \(.schemaVersion)" else "damaged" end)
      elif (keys - ["endedAt", "images", "promptFile", "roundFolder", "roundID", "schemaVersion"] | length) > 0
        then "unknown-key"
      elif ([.roundID, .endedAt, .roundFolder, .promptFile] | all(text) | not) then "damaged"
      elif (.images | type) != "array" or (.images | length) == 0 or (.images | all(text) | not) then "damaged"
      else "ok" end
  end' "$pointer" 2>/dev/null) || verdict=damaged
case $verdict in
  ok) ;;
  newer\ *)
    stop "Kanko wrote a newer round format (version ${verdict#newer }) than this plugin reads (version $SUPPORTED_SCHEMA)." \
      'Update the Kanko plugin, then run /kanko:round again.'
    ;;
  unknown-key)
    stop 'Kanko wrote a round format that this plugin does not know.' \
      'Update the Kanko plugin, then run /kanko:round again.'
    ;;
  *) stop "$damaged" ;;
esac

round_id=$("$jq" -r '.roundID' "$pointer")
round_folder=$("$jq" -r '.roundFolder' "$pointer")
prompt_file=$("$jq" -r '.promptFile' "$pointer")
images=$("$jq" -r '.images[]' "$pointer")

round_folder=${round_folder%/}
case $round_folder in
  /*) ;;
  *) stop "$damaged" ;;
esac
case $round_folder/ in
  */../* | */./* | *//*) stop "$damaged" ;;
  */Library/Containers/*) stop "$app_store" "Direct download: $SITE" ;;
esac
[ "$prompt_file" = "$round_folder/copied-prompt.md" ] || stop "$damaged"

[ -L "$round_folder" ] && stop "The round folder is a link, so the plugin does not read it: $round_folder" "$AGAIN"
if [ ! -d "$round_folder" ]; then
  stop "Kanko's latest round names a folder that is missing: $round_folder" \
    'The rounds were moved or deleted, or their drive is not connected.' "$AGAIN"
fi

# The pointer can name a round that was resumed after Kanko wrote the prompt file. round.json must say that the
# round is ended, and its id must equal the roundID of the pointer. The endedAt values are not compared: Kanko can
# set endedAt again on an ended round, so a different value does not mean that the prompt file is old.
record=$round_folder/round.json
unsure="The plugin cannot confirm that the round is ended, because round.json is missing or damaged in $round_folder"
[ -L "$record" ] && stop "$unsure" "$AGAIN"
[ -f "$record" ] || stop "$unsure" "$AGAIN"
[ -r "$record" ] || stop "$unsure" "$AGAIN"
state=$("$jq" -r 'if type == "object" and (.state | type) == "string" then .state else "" end' "$record" 2>/dev/null) || state=
record_id=$("$jq" -r 'if type == "object" and (.id | type) == "string" then .id else "" end' "$record" 2>/dev/null) || record_id=
case $state in
  active) stop 'The latest round is open again in Kanko, so its saved prompt is old.' "$AGAIN" ;;
  ended) ;;
  *) stop "$unsure" "$AGAIN" ;;
esac
if [ "$record_id" != "$round_id" ]; then
  stop 'The round folder holds another round than the one that Kanko saved as the latest round.' "$AGAIN"
fi

[ -L "$prompt_file" ] && stop "The prompt file of the round is a link, so the plugin does not read it. $AGAIN"
[ -f "$prompt_file" ] || stop "The prompt file of the round is missing: $prompt_file" "$AGAIN"
unreadable="The prompt file of the round cannot be read: $prompt_file"
[ -r "$prompt_file" ] || stop "$unreadable" "$AGAIN"
prompt_bytes=$(size_of "$prompt_file")
[ "$prompt_bytes" -gt 0 ] || stop "The prompt file of the round is empty. $AGAIN"
[ "$prompt_bytes" -le "$MAX_PROMPT_BYTES" ] || stop 'The prompt file of the round is larger than 4 MiB, so the plugin does not read it.'

# The folder of each image must be the round folder or a folder inside it, with links resolved.
real_folder=$(cd -P "$round_folder" 2>/dev/null && pwd -P) || stop "$unsure" "$AGAIN"

# Split the image list on line breaks only. No value holds a control character (checked above).
old_ifs=$IFS
IFS='
'
set -f
# shellcheck disable=SC2086
set -- $images
set +f
IFS=$old_ifs
for image in "$@"; do
  case $image in
    "$round_folder"/*) ;;
    *) stop "$damaged" ;;
  esac
  case $image/ in
    */../* | */./* | *//*) stop "$damaged" ;;
  esac
  [ -L "$image" ] && stop "An image of the round is a link, so the plugin does not read it: $image"
  [ -f "$image" ] || stop "An image of the round is missing: $image" "$AGAIN"
  [ -r "$image" ] || stop 'An image of the round cannot be read. Check its permissions.'
  image_folder=$(cd -P "${image%/*}" 2>/dev/null && pwd -P) || image_folder=
  case $image_folder/ in
    "$real_folder"/*) ;;
    *) stop "An image of the round is reached through a link, so the plugin does not read it: $image" ;;
  esac
done

# The prompt, byte for byte as Kanko copied it, then the absolute image paths in prompt order.
cat "$prompt_file" || stop "$unreadable" "$AGAIN"
printf '\n\n%s\n' 'Image files of this round, in prompt order:'
for image in "$@"; do
  printf '%s\n' "$image"
done
exit 0
