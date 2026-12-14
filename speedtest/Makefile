VERSION := $(shell date -u +"%Y%m%d%H%M%S")
export VERSION
ENVIRONMENT ?= staging

.PHONY: build
build:
	docker buildx build \
		--platform linux/arm64,linux/amd64 \
		--build-arg "ENVIRONMENT=$(ENVIRONMENT)" \
		-t speedtest-client:$(VERSION) .

	docker tag speedtest-client:$(VERSION) speedtest-client:latest

.PHONY: push
push: ENVIRONMENT=prod
push: 
	docker buildx build \
		--push \
		--platform linux/arm64,linux/amd64 \
		--build-arg "ENVIRONMENT=$(ENVIRONMENT)" \
		-t registry.radartoolkit.com/speedtest-client:$(VERSION) \
		-t registry.radartoolkit.com/speedtest-client:latest .

deploy: push
	make -C ../../radar-infra/deploy deploy STACK=speedtest-client ENVIRONMENT=production
