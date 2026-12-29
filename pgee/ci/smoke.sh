#!/bin/sh
# Runs pgee/test/image.sh in every image of _pgee/images.txt, by digest. The test is
# a RUN step in BuildKit, so it pulls the images exactly like the build does.
set -eu
cd "$(dirname "$0")/../.."
. pgee/ci/buildx.sh

platforms=${PLATFORMS:-linux/amd64}
while read -r image _; do
	echo "== $image"
	printf '%s\n' \
		"FROM $image" \
		'RUN --mount=type=bind,source=pgee/test,target=/t \' \
		'    od -An -tx1 -N32 /dev/urandom | tr -d " \n" >/tmp/dek.hex && \' \
		'    TDE_KEY_SOURCE=file TDE_KEY_FILE=/tmp/dek.hex sh /t/image.sh' |
		docker buildx build --progress=plain --no-cache --platform "${platforms%%,*}" \
			--output type=cacheonly -f - .
done <_pgee/images.txt
