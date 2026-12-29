// CYBERTEC PGEE images. Used together with CNPG's docker-bake.hcl, which
// provides the extension list and the helper functions:
//
//   docker buildx bake -f docker-bake.hcl -f pgee/docker-bake.hcl pgee
//
// pgee/ci/build.sh does this for you. All variables come from the environment.

// PGEE versions to build, one per major. pgee/ci/update.sh keeps them at the
// newest build in the CYBERTEC repository. Add a new major by hand.
pgeeVersions = [
  "17.12ee1.4.9",
  "18.7ee1.5.5"
]

// Registry and project the images are pushed to
variable "PGEE_REGISTRY" {
  default = "localhost:5000"
}

// Comma-separated base images, optionally with a digest
variable "PGEE_BASE_IMAGES" {
  default = "ubuntu:noble"
}

// Registry mirror for the base images, e.g. "registry.example.com/dockerhub/library/"
variable "BASE_IMAGE_PREFIX" {
  default = ""
}

// Image that writes the SBOM
variable "SBOM_IMAGE" {
  default = "docker/buildkit-syft-scanner:stable-1"
}

// The CYBERTEC repository, see pgee/examples. Paths to files.
variable "APT_SOURCES" {
  default = ""
}
variable "APT_AUTH" {
  default = ""
}
variable "APT_KEYRING" {
  default = "pgee/cybertec.asc"
}

// Accept PGEE demo packages. For tests only.
variable "PGEE_ALLOW_DEMO" {
  default = "false"
}

// HTTP proxy inside the build
variable "PGEE_HTTP_PROXY" {
  default = ""
}
variable "PGEE_HTTPS_PROXY" {
  default = ""
}
variable "PGEE_NO_PROXY" {
  default = ""
}

target "pgee" {
  matrix = {
    type = ["minimal", "standard"]
    version = pgeeVersions
    base = split(",", PGEE_BASE_IMAGES)
  }
  name = "pgee-${getMajor(version)}-${type}-${distroVersion(base)}"
  context = "."
  dockerfile = "pgee/Dockerfile"
  target = type
  platforms = ["linux/amd64"]
  tags = [
    for v in [getMajor(version), pgVersion(version), "${pgVersion(version)}-${formatdate("YYYYMMDDhhmm", now)}"] :
    "${PGEE_REGISTRY}/postgresql-ee-testing:${v}-${type}-${distroVersion(base)}"
  ]
  args = merge({
    BASE = "${BASE_IMAGE_PREFIX}${base}"
    PG_MAJOR = getMajor(version)
    PG_VERSION = version
    PGEE_ALLOW_DEMO = PGEE_ALLOW_DEMO
    EXTENSIONS = getExtensionsString(version, extensions)
    // CNPG's list with PGEE names: postgresql-18-jit -> postgresql-18ee-jit
    STANDARD_ADDITIONAL_POSTGRES_PACKAGES = replace(
      getStandardAdditionalPostgresPackagesPerMajorVersion(getMajor(version)),
      "postgresql-${getMajor(version)}-", "postgresql-${getMajor(version)}ee-")
  },
  PGEE_HTTP_PROXY == "" ? {} : { http_proxy = PGEE_HTTP_PROXY },
  PGEE_HTTPS_PROXY == "" ? {} : { https_proxy = PGEE_HTTPS_PROXY },
  PGEE_NO_PROXY == "" ? {} : { no_proxy = PGEE_NO_PROXY })
  secret = compact([
    APT_SOURCES == "" ? "" : "id=apt_sources,src=${APT_SOURCES}",
    APT_AUTH == "" ? "" : "id=apt_auth,src=${APT_AUTH}",
    APT_KEYRING == "" ? "" : "id=apt_keyring,src=${APT_KEYRING}",
  ])
  output = ["type=image,oci-mediatypes=true,oci-artifact=true"]
  attest = ["type=provenance,mode=max", "type=sbom,generator=${SBOM_IMAGE}"]
  labels = pgeeLabels(version, type, base)
  annotations = [for k, v in pgeeLabels(version, type, base) : "index,manifest:${k}=${v}"]
}

// "17.12ee1.4.9" -> "17.12"
function pgVersion {
  params = [version]
  result = index(split("ee", version), 0)
}

function pgeeLabels {
  params = [version, type, base]
  result = {
    "org.opencontainers.image.created" = now
    "org.opencontainers.image.source" = "https://github.com/isikemre/postgres-containers"
    "org.opencontainers.image.revision" = revision
    "org.opencontainers.image.version" = version
    "org.opencontainers.image.title" = "CYBERTEC PGEE ${version} ${type} for CloudNativePG"
    "org.opencontainers.image.description" = "PostgreSQL Enterprise Edition with Transparent Data Encryption"
    "org.opencontainers.image.base.name" = "docker.io/library/${index(split("@", base), 0)}"
    "org.opencontainers.image.base.digest" = length(split("@", base)) > 1 ? digest(base) : ""
  }
}
