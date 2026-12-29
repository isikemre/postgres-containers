#!/bin/sh
# Copies every image of _pgee/images.txt from postgresql-ee-testing to postgresql-ee,
# with the same digest, and writes one ClusterImageCatalog per image type and
# distribution to _pgee/catalogs/. The catalogs name the exact image (timestamped tag
# and digest), so a cluster only changes when you apply a new catalog.
set -eu
cd "$(dirname "$0")/../.."
. pgee/ci/buildx.sh

rm -rf _pgee/catalogs
mkdir _pgee/catalogs

while read -r src refs; do
	digest=${src#*@}
	src_repo=${src%@*}
	repo=${src_repo%-testing}
	[ "$repo" != "$src_repo" ] || {
		echo "not a testing image: $src" >&2
		exit 1
	}

	# tags: 17-minimal-noble, 17.12-minimal-noble, 17.12-202612290200-minimal-noble
	set --
	for ref in $refs; do
		tag=${ref##*:}
		set -- "$@" --tag "$repo:$tag"
		case $tag in
		*.*-[0-9]*) exact=$tag ;;
		*.*) ;;
		*) rolling=$tag ;;
		esac
	done
	docker buildx imagetools create "$@" "$src"
	copied=$(docker buildx imagetools inspect "$repo:$exact" --format '{{.Manifest.Digest}}')
	[ "$copied" = "$digest" ] || {
		echo "$repo:$exact has digest $copied, expected $digest" >&2
		exit 1
	}

	major=${rolling%%-*}
	family=${rolling#*-}
	type=${family%%-*}
	os=${family#*-}
	catalog=_pgee/catalogs/postgresql-ee-$family.yaml
	[ -f "$catalog" ] || cat >"$catalog" <<-YAML
		apiVersion: postgresql.cnpg.io/v1
		kind: ClusterImageCatalog
		metadata:
		  name: postgresql-ee-$family
		  labels:
		    images.cnpg.io/family: postgresql-ee
		    images.cnpg.io/type: $type
		    images.cnpg.io/os: $os
		    images.cnpg.io/date: "$(date -u +%Y%m%d)"
		spec:
		  images:
	YAML
	printf '    - major: %s\n      image: %s:%s@%s\n' "$major" "$repo" "$exact" "$digest" >>"$catalog"
done <_pgee/images.txt

cat _pgee/catalogs/*.yaml
