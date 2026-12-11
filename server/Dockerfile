# syntax = docker/dockerfile:1
FROM registry.docker.com/library/ruby:3.2.11-slim@sha256:84184c9e2c368885a1d0c93ad1953c33d81081058d274b87b4aa6f3e209e5d16 as base

ARG BUILDPLATFORM
ARG TARGETPLATFORM
RUN echo "I am running on ${BUILDPLATFORM}, building for ${TARGETPLATFORM}"

WORKDIR /rails

ENV RAILS_ENV="production" \
  BUNDLE_DEPLOYMENT="1" \
  BUNDLE_PATH="/usr/local/bundle" \
  BUNDLE_WITHOUT="development:test" \
  BOOTSNAP_CACHE_DIR="/var/cache"

# The ruby image leaves the gem folder world-writable
RUN chmod go-w "${BUNDLE_PATH}"

RUN apt-get update -qq && \
  apt-get upgrade -y && \
  apt-get install --no-install-recommends -y curl libpq5 libvips imagemagick libjemalloc2 libgeos-c1t64 && \
  rm -rf /var/lib/apt/lists /var/cache/apt/archives

RUN useradd rails --no-create-home --shell /bin/bash


FROM base as build

RUN apt-get update -qq && \
  apt-get install --no-install-recommends -y build-essential git libpq-dev pkg-config libgeos-dev xz-utils

# Checksums from https://nodejs.org/dist/v16.20.2/SHASUMS256.txt
RUN arch="$(dpkg --print-architecture)" && \
  case "$arch" in \
    amd64) node_arch=x64; node_sha256=874463523f26ed528634580247f403d200ba17a31adf2de98a7b124c6eb33d87 ;; \
    arm64) node_arch=arm64; node_sha256=e88d86154d1ce53dc52fd74d79d4bfdf0b05f58c0bb2639adfa36e9378b770c4 ;; \
    *) echo "No Node 16.20.2 checksum for architecture $arch" >&2; exit 1 ;; \
  esac && \
  curl -fsSLo /tmp/node.tar.xz "https://nodejs.org/dist/v16.20.2/node-v16.20.2-linux-${node_arch}.tar.xz" && \
  echo "${node_sha256}  /tmp/node.tar.xz" | sha256sum --check && \
  tar -xJf /tmp/node.tar.xz -C /usr/local --strip-components=1 --no-same-owner && \
  rm /tmp/node.tar.xz && \
  npm install --global yarn@1.22.22

COPY Gemfile Gemfile.lock ./

RUN bundler_version="$(awk '/^BUNDLED WITH$/ { getline; print $1 }' Gemfile.lock)" && \
  gem install bundler -v "${bundler_version:?no BUNDLED WITH version in Gemfile.lock}" --no-document && \
  bundle install && \
  rm -rf ~/.bundle/ "${BUNDLE_PATH}"/ruby/*/cache "${BUNDLE_PATH}"/ruby/*/bundler/gems/*/.git && \
  chmod -R go-w "${BUNDLE_PATH}" && \
  bundle exec bootsnap precompile --gemfile

COPY . .

RUN bundle exec bootsnap precompile app/ lib/

RUN echo "Building Assets using Node version $(node --version)"
RUN SECRET_KEY_BASE=1 RAILS_LOG_TO_STDOUT=1 ./bin/rails assets:precompile && \
  rm -rf node_modules tmp/cache/assets tmp/cache/webpacker

RUN chown -R rails:rails log storage tmp


FROM base

COPY --from=build /usr/local/bundle /usr/local/bundle
COPY --from=build /var/cache/bootsnap /var/cache/bootsnap
COPY --from=build /rails /rails
COPY config/imagemagick/policy.xml /etc/ImageMagick-7/policy.xml

USER rails:rails

ENV BOOTSNAP_READONLY="1" \
  BUNDLE_USER_HOME="/home/rails/.bundle"

ENV LD_PRELOAD="libjemalloc.so.2" \
  MALLOC_CONF="dirty_decay_ms:1000,narenas:2,background_thread:true"

ENTRYPOINT ["/rails/bin/docker-entrypoint"]

EXPOSE 3000
CMD ["./bin/rails", "server"]
