# Multi-stage build for TimescaleDB (TSL) + TimescaleDB Toolkit on CloudNativePG.
#
# Targets:
#   - operand   (default): full PostgreSQL operand image based on official CNPG images
#   - extension          : FROM scratch OCI image volume for CNPG 1.29+ / PG 18+ / K8s 1.33+

ARG PG_MAJOR=17
ARG PG_FLAVOR=standard
ARG OS_CODENAME=bookworm

# Stage 1: Install TimescaleDB + Toolkit and retain recent previous versions for upgrades.
FROM ghcr.io/cloudnative-pg/postgresql:${PG_MAJOR}-${PG_FLAVOR}-${OS_CODENAME} AS builder

ARG PG_MAJOR
ARG TS_VERSION=""
ARG TS_TOOLKIT_VERSION=""
ARG KEEP_PREV_VERSIONS=3

USER root

RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        gnupg \
        lsb-release; \
    install -d -m 0755 /usr/share/keyrings; \
    curl -fsSL https://packagecloud.io/timescale/timescaledb/gpgkey \
        | gpg --dearmor -o /usr/share/keyrings/timescaledb.gpg; \
    echo "deb [signed-by=/usr/share/keyrings/timescaledb.gpg] https://packagecloud.io/timescale/timescaledb/debian/ $(lsb_release -cs) main" \
        > /etc/apt/sources.list.d/timescaledb.list; \
    rm -rf /var/lib/apt/lists/*

RUN set -eux; \
    apt-get update; \
    ts_pkgs="timescaledb-2-postgresql-${PG_MAJOR}"; \
    if [ -n "${TS_VERSION}" ]; then \
        ts_pkgs="timescaledb-2-postgresql-${PG_MAJOR}=${TS_VERSION} timescaledb-2-loader-postgresql-${PG_MAJOR}=${TS_VERSION}"; \
    fi; \
    toolkit_pkg="timescaledb-toolkit-postgresql-${PG_MAJOR}"; \
    if [ -n "${TS_TOOLKIT_VERSION}" ]; then \
        toolkit_pkg="${toolkit_pkg}=${TS_TOOLKIT_VERSION}"; \
    fi; \
    apt-get install -y --no-install-recommends ${ts_pkgs} ${toolkit_pkg}; \
    # Keep .so and .sql files from recent releases for both extensions so rolling updates
    # can restart existing clusters cleanly before ALTER EXTENSION ... UPDATE runs.
    if [ "${KEEP_PREV_VERSIONS}" -gt 0 ]; then \
        mkdir -p /tmp/ts-prev; \
        cd /tmp/ts-prev; \
        for pkg in "timescaledb-2-postgresql-${PG_MAJOR}" "timescaledb-toolkit-postgresql-${PG_MAJOR}"; do \
            installed_ver="$(dpkg-query -W -f='${Version}' "${pkg}")"; \
            count=0; \
            for ver in $(apt-cache madison "${pkg}" | awk '!seen[$3]++ {print $3}'); do \
                if dpkg --compare-versions "$ver" lt "$installed_ver"; then \
                    if apt-get -o APT::Sandbox::User=root download "${pkg}=${ver}"; then \
                        dpkg-deb -x "${pkg}_"*.deb /tmp/ts-prev/extracted; \
                        for f in /tmp/ts-prev/extracted/usr/lib/postgresql/${PG_MAJOR}/lib/timescaledb*.so; do \
                            [ -e "$f" ] || continue; \
                            dst="/usr/lib/postgresql/${PG_MAJOR}/lib/$(basename "$f")"; \
                            [ -e "$dst" ] || cp -a "$f" "$dst"; \
                        done; \
                        for f in /tmp/ts-prev/extracted/usr/share/postgresql/${PG_MAJOR}/extension/timescaledb*.sql; do \
                            [ -e "$f" ] || continue; \
                            dst="/usr/share/postgresql/${PG_MAJOR}/extension/$(basename "$f")"; \
                            [ -e "$dst" ] || cp -a "$f" "$dst"; \
                        done; \
                        rm -rf /tmp/ts-prev/extracted *.deb; \
                        count=$((count + 1)); \
                        if [ "$count" -ge "${KEEP_PREV_VERSIONS}" ]; then \
                            break; \
                        fi; \
                    fi; \
                fi; \
            done; \
        done; \
        cd /; \
        rm -rf /tmp/ts-prev; \
    fi; \
    # Stage CNPG Image Volume layout (/lib, /share/extension, /licenses).
    # Strip hardcoded '$libdir/' prefixes so PG 18+ resolves libraries via dynamic_library_path.
    mkdir -p /ext-staging/lib /ext-staging/share/extension /ext-staging/licenses; \
    cp -a /usr/lib/postgresql/${PG_MAJOR}/lib/timescaledb*.so /ext-staging/lib/; \
    cp -a /usr/share/postgresql/${PG_MAJOR}/extension/timescaledb*.sql /ext-staging/share/extension/; \
    cp -a /usr/share/postgresql/${PG_MAJOR}/extension/timescaledb*.control /ext-staging/share/extension/; \
    sed -i "s|'\$libdir/|'|g" \
        /ext-staging/share/extension/*.sql \
        /ext-staging/share/extension/*.control; \
    for docdir in /usr/share/doc/timescaledb*; do \
        [ -f "${docdir}/copyright" ] || continue; \
        cp -a "${docdir}/copyright" "/ext-staging/licenses/$(basename "${docdir}").copyright"; \
    done; \
    printf '%s\n' \
        "This image contains TimescaleDB (Timescale License / Apache-2.0) and TimescaleDB Toolkit (Timescale License / Apache-2.0)." \
        "See https://github.com/timescale/timescaledb/blob/main/tsl/LICENSE-TIMESCALE and https://github.com/timescale/timescaledb-toolkit/blob/main/LICENSE." \
        > /ext-staging/licenses/NOTICE; \
    rm -rf /var/lib/apt/lists/*

# Stage 2: Standalone OCI Image Volume for CloudNativePG (PG 18+ / K8s 1.33+ / CNPG 1.29+).
FROM scratch AS extension

ARG PG_MAJOR
ARG OS_CODENAME

COPY --from=builder /ext-staging/lib/ /lib/
COPY --from=builder /ext-staging/share/extension/ /share/extension/
COPY --from=builder /ext-staging/licenses/ /licenses/

LABEL org.opencontainers.image.title="CloudNativePG TimescaleDB Extension Volume (PG ${PG_MAJOR} - ${OS_CODENAME})"
LABEL org.opencontainers.image.description="TimescaleDB (TSL) and TimescaleDB Toolkit packaged as a CloudNativePG OCI Image Volume for PostgreSQL ${PG_MAJOR}"
LABEL org.opencontainers.image.source="https://github.com/Fabienjulio/CloudNativePG-TimescaleDB"
LABEL org.opencontainers.image.licenses="Apache-2.0 AND LicenseRef-Timescale-TSL"

# Stage 3: Full CNPG operand image (default target).
FROM ghcr.io/cloudnative-pg/postgresql:${PG_MAJOR}-${PG_FLAVOR}-${OS_CODENAME} AS operand

ARG PG_MAJOR
ARG PG_FLAVOR
ARG OS_CODENAME

USER root

COPY --from=builder \
    /usr/lib/postgresql/${PG_MAJOR}/lib/timescaledb*.so \
    /usr/lib/postgresql/${PG_MAJOR}/lib/
COPY --from=builder \
    /usr/share/postgresql/${PG_MAJOR}/extension/timescaledb*.sql \
    /usr/share/postgresql/${PG_MAJOR}/extension/
COPY --from=builder \
    /usr/share/postgresql/${PG_MAJOR}/extension/timescaledb*.control \
    /usr/share/postgresql/${PG_MAJOR}/extension/
COPY --from=builder \
    /ext-staging/licenses/ \
    /usr/share/doc/timescaledb-licenses/

USER 26

LABEL org.opencontainers.image.title="CloudNativePG TimescaleDB (PG ${PG_MAJOR} ${PG_FLAVOR} - ${OS_CODENAME})"
LABEL org.opencontainers.image.description="PostgreSQL ${PG_MAJOR} (${PG_FLAVOR}) with TimescaleDB (TSL) and TimescaleDB Toolkit for CloudNativePG"
LABEL org.opencontainers.image.source="https://github.com/Fabienjulio/CloudNativePG-TimescaleDB"
LABEL org.opencontainers.image.licenses="Apache-2.0 AND LicenseRef-Timescale-TSL"
