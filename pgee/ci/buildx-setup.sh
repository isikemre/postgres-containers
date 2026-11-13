# Sourced by build.sh and smoke.sh. Writes the registry credentials, trusts the
# internal CA and creates the buildx builder "pgee".
#
#   PGEE_REGISTRY      registry/project for the images, e.g. registry.example.com/db
#   REGISTRY_USER      robot account with push rights on PGEE_REGISTRY
#   REGISTRY_PASSWORD
#   INTERNAL_CA        optional file: CA of the registry (and of BASE_IMAGE_PREFIX)
#   BUILDKIT_IMAGE     BuildKit image for the docker-container driver
#   BUILDX_CREATE_ARGS optional: replaces the driver arguments, e.g.
#                      "--driver remote tcp://buildkitd.ci:1234"

: "${PGEE_REGISTRY:?set PGEE_REGISTRY, e.g. registry.example.com/db}"

registry_host=${PGEE_REGISTRY%%/*}
prefix=${BASE_IMAGE_PREFIX:-}
hosts=$(printf '%s\n' "$registry_host" "${prefix%%/*}" | grep . | sort -u)

# Written directly instead of "docker login": that would make the Docker
# daemon contact the registry, and the daemon may not trust INTERNAL_CA.
mkdir -p ~/.docker
if [ -n "${REGISTRY_USER:-}" ]; then
	auth=$(printf '%s:%s' "$REGISTRY_USER" "${REGISTRY_PASSWORD:?}" | base64 | tr -d '\n')
	printf '{"auths":{"%s":{"auth":"%s"}}}\n' "$registry_host" "$auth" >~/.docker/config.json
fi

buildkitd_toml=$(mktemp)
if [ -n "${INTERNAL_CA:-}" ]; then
	# Client side (imagetools) uses the system pool, BuildKit its own config.
	cat "$INTERNAL_CA" >>/etc/ssl/certs/ca-certificates.crt
	for h in $hosts; do
		mkdir -p "/etc/docker/certs.d/$h"
		cp "$INTERNAL_CA" "/etc/docker/certs.d/$h/ca.crt"
		printf '[registry."%s"]\n  ca = ["%s"]\n' "$h" "$INTERNAL_CA" >>"$buildkitd_toml"
	done
fi

if [ -n "${BUILDX_CREATE_ARGS:-}" ]; then
	# shellcheck disable=SC2086 # a list of arguments
	docker buildx create --name pgee --use $BUILDX_CREATE_ARGS
else
	docker buildx create --name pgee --use --driver docker-container \
		--driver-opt "image=${BUILDKIT_IMAGE:-moby/buildkit:buildx-stable-1}" \
		--buildkitd-config "$buildkitd_toml"
fi
docker buildx inspect --bootstrap >/dev/null
