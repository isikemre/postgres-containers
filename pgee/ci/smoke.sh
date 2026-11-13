#!/bin/sh
# Runs pgee/test/smoke-local.sh in every image of images.txt, by digest.
# The test is a RUN step in BuildKit: it needs no Docker daemon that trusts
# the registry, and it pulls exactly like the build did.
set -eu
. pgee/ci/buildx-setup.sh

platform=${PLATFORMS:-linux/amd64}
platform=${platform%%,*}

while read -r image _; do
	echo "== $image"
	printf '%s\n' \
		"FROM $image" \
		'RUN --mount=type=bind,source=pgee/test,target=/t \' \
		'    od -An -tx1 -N32 /dev/urandom | tr -d " \n" >/tmp/dek.hex && \' \
		'    TDE_KEY_SOURCE=file TDE_KEY_FILE=/tmp/dek.hex sh /t/smoke-local.sh' |
		docker buildx build --progress=plain --no-cache --platform "$platform" \
			--output type=cacheonly -f - .
done <images.txt
