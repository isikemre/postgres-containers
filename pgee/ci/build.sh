#!/bin/sh
# Builds the PGEE images and pushes them to <PGEE_REGISTRY>/postgresql-ee-testing.
# Writes _pgee/images.txt for smoke.sh and promote.sh, one line per image:
#
#   <repository>@<digest> <tag reference> <tag reference> ...
#
# Variables: see buildx.sh and pgee/docker-bake.hcl, plus
#
#   PLATFORMS      default linux/amd64
#   BAKE_TARGETS   default pgee, i.e. all images
set -eu
cd "$(dirname "$0")/../.."
: "${APT_SOURCES:?file with the CYBERTEC repository, see pgee/examples/cybertec.sources}"
. pgee/ci/buildx.sh

# Pin the base images to their current digest, so the images record exactly
# what they were built from.
bases=
for base in $(printf '%s' "${PGEE_BASE_IMAGES:-ubuntu:noble}" | tr ',' ' '); do
	case $base in
	*@sha256:*) ;;
	*) base="$base@$(docker buildx imagetools inspect "${BASE_IMAGE_PREFIX:-}$base" --format '{{.Manifest.Digest}}')" ;;
	esac
	bases="${bases:+$bases,}$base"
done
export PGEE_BASE_IMAGES="$bases"
echo "Base images: $bases"

mkdir -p _pgee
rm -f _pgee/images.txt
export revision="${CI_COMMIT_SHA:-$(git rev-parse HEAD 2>/dev/null || true)}"
# The APT files may lie outside the repository.
export BUILDX_BAKE_ENTITLEMENTS_FS=0
# shellcheck disable=SC2086 # a list of targets
docker buildx bake -f docker-bake.hcl -f pgee/docker-bake.hcl --push --metadata-file _pgee/metadata.json \
	--set "*.platform=${PLATFORMS:-linux/amd64}" ${BAKE_TARGETS:-pgee}

# One object per target, with "containerimage.digest" and "image.name"
# (comma-separated tag references). awk, because the docker image has no jq.
awk '
	/^  "[^"]+": \{/ { digest = ""; names = "" }
	/^    "containerimage\.digest": / { digest = $2; gsub(/[",]/, "", digest) }
	/^    "image\.name": / { names = $2; gsub(/"/, "", names); gsub(/,$/, "", names) }
	/^  \}/ {
		if (digest == "" || names == "") { print "no digest or name in _pgee/metadata.json" >"/dev/stderr"; exit 1 }
		repo = names; sub(/,.*/, "", repo); sub(/:[^:\/]*$/, "", repo)
		gsub(/,/, " ", names)
		print repo "@" digest, names
	}
' _pgee/metadata.json >_pgee/images.txt
cat _pgee/images.txt
