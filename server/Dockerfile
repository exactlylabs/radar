# syntax = docker/dockerfile:1
# Make sure RUBY_VERSION matches the Ruby version in .ruby-version and Gemfile
ARG RUBY_VERSION=3.2.11
FROM  registry.docker.com/library/ruby:$RUBY_VERSION-slim as base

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
  apt-get install --no-install-recommends -y curl libpq-dev libvips imagemagick && \
  rm -rf /var/lib/apt/lists /var/cache/apt/archives

RUN apt upgrade -y

RUN useradd rails --create-home --shell /bin/bash


FROM base as build

RUN apt-get update -qq && \
  apt-get install --no-install-recommends -y build-essential git libpq-dev libvips pkg-config libgeos-dev


RUN curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.39.7/install.sh | bash

ENV NODE_VERSION=16.15.0

ENV NVM_DIR=/root/.nvm
RUN . "$NVM_DIR/nvm.sh" && nvm install $NODE_VERSION
RUN . "$NVM_DIR/nvm.sh" && nvm use v$NODE_VERSION
RUN . "$NVM_DIR/nvm.sh" && nvm alias default v$NODE_VERSION
ENV PATH="/root/.nvm/versions/node/v$NODE_VERSION/bin/:${PATH}"
RUN node --version
RUN npm --version

RUN npm install --global yarn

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

RUN apt-get update && apt-get install unzip libjemalloc2 libgeos-dev -y

COPY --from=build /usr/local/bundle /usr/local/bundle
COPY --from=build /var/cache/bootsnap /var/cache/bootsnap
COPY --from=build /rails /rails

USER rails:rails

ENV BOOTSNAP_READONLY="1"

ENV LD_PRELOAD="libjemalloc.so.2" \
  MALLOC_CONF="dirty_decay_ms:1000,narenas:2,background_thread:true"

ENTRYPOINT ["/rails/bin/docker-entrypoint"]

EXPOSE 3000
CMD ["./bin/rails", "server"]
