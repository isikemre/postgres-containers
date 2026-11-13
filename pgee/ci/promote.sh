#!/bin/sh
# Copies every image of images.txt from postgresql-ee-testing to postgresql-ee
# with the same digest (skopeo), then writes one ClusterImageCatalog per image
# type and distribution to catalogs/. The catalogs reference the timestamped
# tag plus digest, so a cluster only changes when the catalog does.
set -eu

tls=
if [ -n "${INTERNAL_CA:-}" ]; then
	certs=$(mktemp -d)
	cp "$INTERNAL_CA" "$certs/ca.crt"
	tls="--src-cert-dir $certs --dest-cert-dir $certs"
fi
creds="${REGISTRY_USER:?}:${REGISTRY_PASSWORD:?}"

rm -rf catalogs
mkdir -p catalogs
date=$(date -u +%Y%m%d)

while read -r src refs; do
	digest=${src#*@}
	catalog_ref=
	for ref in $refs; do
		dst=$(printf '%s' "$ref" | sed 's|/postgresql-ee-testing:|/postgresql-ee:|')
		[ "$dst" != "$ref" ] || {
			echo "not a postgresql-ee-testing image: $ref" >&2
			exit 1
		}
		echo "copy $src -> $dst"
		# shellcheck disable=SC2086 # tls is a list of arguments
		skopeo copy --quiet --all --preserve-digests $tls \
			--src-creds "$creds" --dest-creds "$creds" "docker://$src" "docker://$dst"
		# The timestamped tag, e.g. 17.11-202611130200-minimal-noble
		case ${dst##*:} in
		*.*-[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]-*) catalog_ref=$dst ;;
		esac
	done

	# Rolling tag 17-minimal-noble: major, type, distribution
	set -- $refs
	tag=${1##*:}
	major=${tag%%-*}
	rest=${tag#*-}
	type=${rest%%-*}
	os=${rest#*-}
	f=catalogs/postgresql-ee-$type-$os.yaml
	if [ ! -f "$f" ]; then
		cat >"$f" <<-EOF
			apiVersion: postgresql.cnpg.io/v1
			kind: ClusterImageCatalog
			metadata:
			  name: postgresql-ee-$type-$os
			  labels:
			    images.cnpg.io/family: postgresql-ee
			    images.cnpg.io/type: $type
			    images.cnpg.io/os: $os
			    images.cnpg.io/date: "$date"
			spec:
			  images:
		EOF
	fi
	printf '    - major: %s\n      image: %s@%s\n' "$major" "${catalog_ref:?no timestamped tag for $src}" "$digest" >>"$f"
done <images.txt

for f in catalogs/*.yaml; do
	echo "--- $f"
	cat "$f"
done
