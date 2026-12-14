#!/bin/sh
# Makes the SDK from openapi.json, the API's document: scripts/sdk-document.jq writes the document
# it is generated from, openapi-generator 7.17.0 generates the client from that with
# openapi-generator.yaml, and this script stops where the generator wrote what the SDK must not
# have or wrote its classes under other names, and writes ApiVersion.swift from the document's
# info.version and server and the settings' podVersion. Nothing it writes is edited by hand.
# XipDriveClient.swift and the other files of the SDK's own, which name the generated classes, it
# leaves as they are. The generator is openapi-generator-cli on the PATH or, where
# OPENAPI_GENERATOR_JAR names one, that jar run by java. Nothing is fetched.
set -eu
cd "$(dirname "$0")/.."

sources=Sources/XipDriveSDK

generator() {
  if [ -n "${OPENAPI_GENERATOR_JAR:-}" ]; then
    java -jar "$OPENAPI_GENERATOR_JAR" "$@"
  else
    openapi-generator-cli "$@"
  fi
}
have=$(generator version)
if [ "$have" != 7.17.0 ]; then
  echo "openapi-generator is $have, and this SDK is generated with 7.17.0." >&2
  exit 1
fi

if ! version=$(jq -er '.info.version | select(test("^[0-9]{4}-[0-9]{2}-[0-9]{2}$"))' openapi.json); then
  echo "openapi.json's info.version is not a day, as 2026-09-26 is." >&2
  exit 1
fi
if ! origin=$(jq -er '.servers
  | select(length == 1 and (.[0] | keys) == ["url"])
  | .[0].url | select(test("^https://[a-z0-9.-]+$"))' openapi.json); then
  echo "openapi.json's servers aren't one https address." >&2
  exit 1
fi
sdk=$(sed -n 's/^podVersion: //p' openapi-generator.yaml)
if ! printf '%s' "$sdk" | grep -Eq '^[0-9]+[.][0-9]+[.][0-9]+$'; then
  echo "openapi-generator.yaml's podVersion, $sdk, isn't a version, as 0.1.0 is." >&2
  exit 1
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
jq -f scripts/sdk-document.jq openapi.json > "$work/openapi.json"

# The Swift files the last run wrote go first, so that one the document no longer makes doesn't
# stay, and ApiVersion.swift, this script's.
if [ -f .openapi-generator/FILES ]; then
  grep -E '^Sources/XipDriveSDK/([A-Za-z0-9_]+/)*[A-Za-z0-9_]+[.]swift$' .openapi-generator/FILES |
    while IFS= read -r file; do
      rm -f "./$file"
    done
fi
rm -f "$sources/ApiVersion.swift"

generator generate -g swift6 -i "$work/openapi.json" -o . -c openapi-generator.yaml

# The generator's file of requests imports two of Apple's modules and not FoundationNetworking, which
# Linux keeps apart from Foundation, and asks Apple's modules the MIME type of a file it sends in a
# form. The SDK sends JSON and no form, so the two imports give way to that one, and the type is
# answered as that of any bytes.
sessions=$sources/Infrastructure/URLSessionImplementations.swift
if ! jq -Rsj --arg apple '#if !os(macOS)
import MobileCoreServices
#endif
#if canImport(UniformTypeIdentifiers)
import UniformTypeIdentifiers
#endif
' --arg networking '#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
' --arg head '    func mimeType(for url: URL) -> String {
' '
  def parts($text): split($text) | if length >= 2 then . else error("not found") end;
  def once($text): parts($text) | if length == 2 then . else error("found again") end;
  once($apple) | join($networking)
  | once($head)
  | .[0] + $head + "        return \"application/octet-stream\"\n    }\n"
    + (.[1] | parts("\n    }\n") | .[1:] | join("\n    }\n"))
' "$sessions" > "$work/plain.swift"; then
  echo "openapi-generator wrote its requests' imports or mimeType another way: see how Linux should build them." >&2
  exit 1
fi
cat "$work/plain.swift" > "$sessions"

# A completed upload's doc_type_id is sent as null or left out, each meaning its own, and the generator
# has an unset one sent as null, which would take a file's type off unsaid: it is left out unless a
# caller says .encodeNull or gives a value.
model=$sources/Models/CompleteFileUpload.swift
if [ "$(grep -c -F 'docTypeId: NullEncodable<String> = .encodeNull,' "$model")" != 1 ]; then
  echo "openapi-generator wrote CompleteFileUpload's doc_type_id another way: see how to leave it out unless set." >&2
  exit 1
fi
sed 's/docTypeId: NullEncodable<String> = [.]encodeNull,/docTypeId: NullEncodable<String> = .encodeNothing,/' \
  "$model" > "$work/plain.swift"
cat "$work/plain.swift" > "$model"

# The SDK's own files take the generated settings and calls by these names.
if ! grep -q 'class XipDriveSDKAPIConfiguration' "$sources/Infrastructure/APIs.swift" \
  || ! grep -q 'class XipDriveAPI[^A-Za-z]' "$sources/APIs/XipDriveAPI.swift" \
  || ! grep -q 'extension XipDriveClient' "$sources/APIs/XipDriveAPICalls.swift"; then
  echo "openapi-generator wrote XipDriveSDKAPIConfiguration, XipDriveAPI or the client's calls under other names: see what the SDK's own files should take." >&2
  exit 1
fi

# The generator writes a comment's characters as HTML entities: each is written back.
cat > "$work/entities.sed" <<'END'
s/&#39;/'/g
s/&#x60;/`/g
s/&#x3D;/=/g
s/&quot;/"/g
s/&lt;/</g
s/&gt;/>/g
s/&amp;/\&/g
END
grep -E '^Sources/XipDriveSDK/([A-Za-z0-9_]+/)*[A-Za-z0-9_]+[.]swift$' .openapi-generator/FILES |
  while IFS= read -r file; do
    sed -f "$work/entities.sed" "$file" > "$work/plain.swift"
    cat "$work/plain.swift" > "$file"
  done

# The SDK prints nothing and keeps no switch to: a request is never written out whole, the key
# among its headers. It leaves no marker, and no comment holds an HTML entity.
if grep -rn -E '(^|[^A-Za-z0-9_.])(print|debugPrint|dump|NSLog|os_log)[(]|Logger[(]|TODO|FIXME|&(lt|gt|amp|quot|#x?[0-9A-Fa-f]+);' "$sources"; then
  echo "openapi-generator wrote a line that prints, a marker or an HTML entity: see how to leave it out." >&2
  exit 1
fi

cat > "$sources/ApiVersion.swift" <<END
// Written by scripts/generate.sh from openapi.json's info.version and server and the settings'
// podVersion. Do not edit.

/// The version of XipDrive's API this SDK is made from, its own, and where the API answers.
public enum ApiVersion {
    /// The version of the API, which every request names in its Xip-Version header.
    public static let api = "$version"

    /// The version of this SDK, which every request names in its user agent.
    public static let sdk = "$sdk"

    static let origin = "$origin"
}
END
