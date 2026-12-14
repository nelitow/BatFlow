#!/usr/bin/env bash
# Writes a signed Sparkle appcast with one item for the given update archive.
#
#   scripts/make-appcast.sh <version> <archive> <archive-url> <release-page-url> <out.xml>
#
# Needs SPARKLE_BIN (folder with sign_update) and SPARKLE_KEY_FILE (private key,
# as exported by `generate_keys -x`).
set -euo pipefail

version="${1#v}"
archive="$2"
archive_url="$3"
release_url="$4"
out="$5"
: "${SPARKLE_BIN:?set SPARKLE_BIN to the folder that holds sign_update}"
: "${SPARKLE_KEY_FILE:?set SPARKLE_KEY_FILE to the EdDSA private key file}"

# Prints: sparkle:edSignature="..." length="..."
enclosure_attrs="$("$SPARKLE_BIN/sign_update" --ed-key-file "$SPARKLE_KEY_FILE" "$archive")"
pub_date="$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')"

cat > "$out" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>BatFlow</title>
    <link>https://github.com/nelitow/BatFlow</link>
    <description>BatFlow updates</description>
    <language>en</language>
    <item>
      <title>BatFlow ${version}</title>
      <pubDate>${pub_date}</pubDate>
      <sparkle:version>${version}</sparkle:version>
      <sparkle:shortVersionString>${version}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>${release_url}</sparkle:fullReleaseNotesLink>
      <description><![CDATA[<p>BatFlow ${version} is available. <a href="${release_url}">Read the release notes</a>.</p>]]></description>
      <enclosure url="${archive_url}" type="application/octet-stream" ${enclosure_attrs} />
    </item>
  </channel>
</rss>
XML

# Signs the feed itself (Info.plist sets SURequireSignedFeed).
"$SPARKLE_BIN/sign_update" --ed-key-file "$SPARKLE_KEY_FILE" "$out" >/dev/null
"$SPARKLE_BIN/sign_update" --verify --ed-key-file "$SPARKLE_KEY_FILE" "$out"
echo "Wrote $out"
