# Set up GitLab

The pipeline in [`.gitlab-ci.yml`](../../.gitlab-ci.yml) needs a self-managed
GitLab, a registry and a runner that allows Docker-in-Docker.

| Trigger | What happens |
|---|---|
| Every night | Merges CNPG, raises the PGEE versions and opens a merge request. It merges itself once the build and the smoke test pass. |
| Merge to the default branch | Builds, tests and copies the images to `postgresql-ee`. |
| Every week | Rebuilds the images with the latest OS updates. |

## 1. Import the repository

Create a project from `https://github.com/isikemre/postgres-containers.git`.
From then on it updates itself directly from CNPG.

Turn on **Settings > Merge requests > Pipelines must succeed**. Without it,
GitLab may merge an update before the test has finished.

## 2. Mirror the job images

Make these available in your registry, for example with a Harbor proxy cache.
Then set the variables to your paths.

| Variable | Image |
|---|---|
| `DOCKER_IMAGE` | `docker:29-cli` |
| `DIND_IMAGE` | `docker:29-dind` |
| `BUILDKIT_IMAGE` | `moby/buildkit:buildx-stable-1` |
| `SBOM_IMAGE` | `docker/buildkit-syft-scanner:stable-1` |
| `SYNC_IMAGE` | `ubuntu:noble` |
| `BASE_IMAGE_PREFIX` | Path in front of `ubuntu:noble`, e.g. `registry.example.com/dockerhub/library/` |

## 3. Set the variables

Under **Settings > CI/CD > Variables**:

| Variable | Type | Value |
|---|---|---|
| `PGEE_REGISTRY` | Variable | e.g. `registry.example.com/db` |
| `REGISTRY_USER`, `REGISTRY_PASSWORD` | Variable | Robot account that may push to `PGEE_REGISTRY` |
| `APT_SOURCES` | File | Your package repository, see [`cybertec.sources`](../examples/cybertec.sources) |
| `APT_AUTH` | File | Its login, see [`auth.conf`](../examples/auth.conf). Optional |
| `APT_KEYRING` | File | Its signing key, if it is not [CYBERTEC's](../cybertec.asc) |
| `PGEE_SYNC_TOKEN` | Variable, masked, protected | Project access token with the role Maintainer and the scope `write_repository` |
| `PGEE_HTTP_PROXY`, `PGEE_HTTPS_PROXY`, `PGEE_NO_PROXY` | Variable | Proxy for APT and for GitHub. Do not put a password in the URL, it ends up in the image metadata |
| `INTERNAL_CA` | File | CA certificate of your registry, if it is an internal one |

Protect only `PGEE_SYNC_TOKEN`. The merge request pipelines cannot read
protected variables.

Optional: `UPSTREAM_URL` points to an internal mirror of CNPG's repository.
`SYNC_AUTO_MERGE=false` leaves the merge to a person.

## 4. Create the schedules

Under **Build > Pipeline schedules**, on the default branch:

| Schedule | Variable |
|---|---|
| `0 2 * * *` | `PGEE_TASK=sync` |
| `0 4 * * 1` | `PGEE_TASK=rebuild` |

Run both once by hand to check the setup.

## 5. Prepare the runner

The `build`, `smoke` and `promote` jobs need a privileged runner. If your
registry uses an internal CA, the Docker-in-Docker service must trust it too:

```toml
[runners.docker]
  privileged = true
  volumes = ["/certs/client", "/etc/docker/certs.d:/etc/docker/certs.d:ro"]
```

If you cannot use privileged runners, run `buildkitd` yourself and set
`BUILDX_CREATE_ARGS`, e.g. `--driver remote tcp://buildkitd.ci:1234`. Then
remove `services` from `.gitlab-ci.yml`.

## 6. Get a mail

Turn on **Settings > Integrations > Pipeline status emails** and add the
recipients. Clear "Notify only broken pipelines" to hear about new images too.

## Roll out a new image

The `promote` job stores a `ClusterImageCatalog` per image type as an artifact.
Apply it, or commit it to your GitOps repository. CNPG then updates the clusters
that use the catalog:

```yaml
spec:
  imageCatalogRef:
    apiGroup: postgresql.cnpg.io
    kind: ClusterImageCatalog
    name: postgresql-ee-minimal-noble
    major: 17
```

## When the update job fails

| Message | What to do |
|---|---|
| `merge conflict with CloudNativePG` | Merge CNPG's `main` by hand. |
| `CNPG changed its Dockerfile` | Adapt [`render.sh`](../ci/render.sh). |
| `the CYBERTEC repository has no postgresql-NNee` | Check your package mirror. |
| `NOTE: PostgreSQL NN is available` | Not an error. Add it to `pgeeVersions` in [`docker-bake.hcl`](../docker-bake.hcl) when you want it. |

The default branch stays as it was, so the weekly rebuild keeps working.
