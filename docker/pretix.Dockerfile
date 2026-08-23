# Multi-arch pretix image (amd64 + arm64), built from the official pretix
# PyPI package, because pretix/standalone on Docker Hub is amd64-only.
# See docs/00-architecture-decisions.md section A.
FROM python:3.12-slim-bookworm

ARG PRETIX_VERSION=2026.7.0

RUN apt-get update && apt-get install -y --no-install-recommends \
      curl \
      build-essential \
      libpq-dev \
      libjpeg-dev \
      libopenjp2-7-dev \
      libxml2-dev \
      libxslt1-dev \
      libffi-dev \
      zlib1g-dev \
      libssl-dev \
      gettext \
    && rm -rf /var/lib/apt/lists/*

# Don't pin redis/celery separately — pretix already depends on kombu[redis]
# at a specific version, and an independent `redis`/`celery[redis]` install
# here conflicts with pip's resolver (confirmed by an actual build failure:
# ResolutionImpossible on kombu[redis] vs a standalone `redis` package).
# Trust pretix's own transitive pins for both.
RUN pip install --no-cache-dir \
      "pretix==${PRETIX_VERSION}" \
      gunicorn \
      psycopg2

RUN groupadd -g 1500 pretix \
    && useradd -u 1500 -g pretix -m -d /var/lib/pretix -s /usr/sbin/nologin pretix \
    && mkdir -p /data /etc/pretix \
    && chown -R pretix:pretix /data /etc/pretix /var/lib/pretix

# `pretix rebuild` (run at container startup, not build time, since it's
# part of the official wrapper's "upgrade" semantics we're reproducing)
# compiles .mo language files IN PLACE inside each package's own
# site-packages/*/locale dir (e.g. django_countries, django_filters) — pip
# installed those as root, so the non-root runtime user below needs write
# access to them or compilemessages fails with "Permission denied".
# Confirmed by an actual failure during testing, not a guess.
RUN chown -R pretix:pretix /usr/local/lib/python3.12/site-packages

COPY docker/entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

VOLUME ["/data"]
EXPOSE 80
USER pretix

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["web"]
