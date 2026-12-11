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
  BUNDLE_WITHOUT="development"

# Must match BUNDLED WITH in Gemfile.lock: bin/bundle refuses to run with any other version
RUN gem install bundler -v 4.0.22 --no-document

RUN apt-get update -qq && \
  apt-get install --no-install-recommends -y curl libpq-dev libvips imagemagick && \
  rm -rf /var/lib/apt/lists /var/cache/apt/archives

RUN apt upgrade -y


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


RUN bundle install && \
  rm -rf ~/.bundle/ "${BUNDLE_PATH}"/ruby/*/cache "${BUNDLE_PATH}"/ruby/*/bundler/gems/*/.git && \
  bundle exec bootsnap precompile --gemfile

COPY . .

RUN bundle exec bootsnap precompile app/ lib/

RUN echo "Building Assets using Node version $(node --version)"
RUN SECRET_KEY_BASE=1 RAILS_LOG_TO_STDOUT=1 ./bin/rails assets:precompile && \
  rm -rf node_modules tmp/cache/assets tmp/cache/webpacker


FROM base

RUN apt-get update && apt-get install unzip libjemalloc2 libgeos-dev -y

COPY --from=build /usr/local/bundle /usr/local/bundle
COPY --from=build /rails /rails

# Run and own only the runtime files as a non-root user for security
RUN useradd rails --create-home --shell /bin/bash && \
  chown -R rails:rails db log storage tmp public app

# wicked_pdf was throwing permission denied error when generating a PDF. This may be the cause.
RUN chmod -R 777 /rails/tmp
RUN chown -R rails:rails /usr/local/bundle/ruby/*/gems/

USER rails:rails

ENV LD_PRELOAD="libjemalloc.so.2" \
  MALLOC_CONF="dirty_decay_ms:1000,narenas:2,background_thread:true"

ENTRYPOINT ["/rails/bin/docker-entrypoint"]

EXPOSE 3000
CMD ["./bin/rails", "server"]
