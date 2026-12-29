# Generated from ../Dockerfile by pgee/ci/render.sh. Do not edit.
ARG BASE=debian:trixie-slim@sha256:9b6ccd28f4913155f35e10ecd4437347d86ebce4ecf5853b3568141468faec56
FROM $BASE AS minimal

ARG PG_VERSION
ARG PG_MAJOR

ENV PATH=$PATH:/usr/lib/postgresql/$PG_MAJOR/bin

ARG PGEE_ALLOW_DEMO=false
RUN --mount=type=bind,source=pgee/image,target=/run/pgee \
    --mount=type=secret,id=apt_sources,required=true \
    --mount=type=secret,id=apt_auth,target=/etc/apt/auth.conf.d/pgee.conf \
    --mount=type=secret,id=apt_keyring,target=/etc/apt/keyrings/custom.asc,mode=0444 \
    sh /run/pgee/add-repo.sh && \
    apt-get update && \
    apt-get upgrade -y && \
    apt-get install -y --no-install-recommends postgresql-common ca-certificates gnupg \
      # systemd-standalone-* stop postgresql-common from pulling in the full systemd
      # See https://bugs.debian.org/1141909
      systemd-standalone-sysusers systemd-standalone-tmpfiles && \
    apt-get install -y --no-install-recommends -o Dpkg::::="--force-confdef" -o Dpkg::::="--force-confold" postgresql-common && \
    sed -ri 's/#(create_main_cluster) .*$/\1 = false/' /etc/postgresql-common/createcluster.conf && \
    apt-get install -y --no-install-recommends \
      libsasl2-modules libldap-common \
      -o Dpkg::::="--force-confdef" -o Dpkg::::="--force-confold" "postgresql-${PG_MAJOR}ee=${PG_VERSION}*" pgee-key-manager && \
    sh /run/pgee/setup.sh && \
    apt-get purge -y --auto-remove -o APT::AutoRemove::RecommendsImportant=false && \
    rm -rf /var/lib/apt/lists/* /var/cache/* /var/log/* /etc/apt/sources.list.d/pgee.sources

RUN usermod -u 26 postgres
USER 26


FROM minimal AS standard
ARG EXTENSIONS
ARG STANDARD_ADDITIONAL_POSTGRES_PACKAGES
USER root
ARG PGEE_ALLOW_DEMO=false
RUN --mount=type=bind,source=pgee/image,target=/run/pgee \
    --mount=type=secret,id=apt_sources,required=true \
    --mount=type=secret,id=apt_auth,target=/etc/apt/auth.conf.d/pgee.conf \
    --mount=type=secret,id=apt_keyring,target=/etc/apt/keyrings/custom.asc,mode=0444 \
    sh /run/pgee/add-repo.sh && \
    apt-get update && \
    apt-get install -y --no-install-recommends locales-all ${STANDARD_ADDITIONAL_POSTGRES_PACKAGES} ${EXTENSIONS} && \
    apt-get purge -y --auto-remove -o APT::AutoRemove::RecommendsImportant=false && \
    rm -rf /var/lib/apt/lists/* /var/cache/* /var/log/* /etc/apt/sources.list.d/pgee.sources

USER 26

