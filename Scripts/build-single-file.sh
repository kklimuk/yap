#!/bin/sh

set -eu

if [ "$#" -ne 2 ]; then
    echo "usage: $0 <distribution-directory> <output-file>" >&2
    exit 64
fi

distribution_directory=$1
output_file=$2
template_directory=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
template_file="$template_directory/yap-self-contained.sh.in"

if [ ! -x "$distribution_directory/yap" ]; then
    echo "missing executable: $distribution_directory/yap" >&2
    exit 66
fi

if [ ! -d "$distribution_directory/yap_yap.bundle/SpeakerModels" ]; then
    echo "missing resource bundle: $distribution_directory/yap_yap.bundle" >&2
    exit 66
fi

temporary_directory=$(mktemp -d "${TMPDIR:-/tmp}/yap-single-file.XXXXXX")
trap 'rm -rf "$temporary_directory"' EXIT HUP INT TERM

payload="$temporary_directory/payload.tar.gz"
tar -czf "$payload" -C "$distribution_directory" yap yap_yap.bundle

payload_sha256=$(shasum -a 256 "$payload" | awk '{print $1}')
binary_sha256=$(shasum -a 256 "$distribution_directory/yap" | awk '{print $1}')

sed \
    -e "s/@PAYLOAD_SHA256@/$payload_sha256/g" \
    -e "s/@BINARY_SHA256@/$binary_sha256/g" \
    "$template_file" > "$output_file"
printf '\n__YAP_PAYLOAD_BELOW__\n' >> "$output_file"
cat "$payload" >> "$output_file"
chmod 755 "$output_file"

