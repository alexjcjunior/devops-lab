SHELL := /bin/bash
.DEFAULT_GOAL := test

LOCAL_AWS := env -i PATH=/usr/local/bin:/usr/bin:/bin HOME=/nonexistent AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test AWS_EC2_METADATA_DISABLED=true AWS_ENDPOINT_URL=http://127.0.0.1:4566 NO_PROXY=127.0.0.1
TF := $(LOCAL_AWS) CHECKPOINT_DISABLE=1 TF_IN_AUTOMATION=1 terraform
S3 := $(LOCAL_AWS) aws --no-cli-pager --region us-east-1 --endpoint-url http://127.0.0.1:4566 s3api

.PHONY: init fmt fmt-check validate smoke-s3 test plan-migration plan-services

init:
	$(TF) -chdir=terraform init -backend=false -input=false -lockfile=readonly
	$(TF) -chdir=terraform/services init -backend=false -input=false -lockfile=readonly -plugin-dir="$(CURDIR)/terraform/.terraform/providers"

fmt:
	$(TF) fmt -recursive terraform

fmt-check:
	$(TF) fmt -check -recursive terraform

validate: fmt-check
	$(TF) -chdir=terraform validate -no-color
	$(TF) -chdir=terraform/services validate -no-color

smoke-s3:
	$(S3) head-bucket --bucket devops-lab-relatorios
	test "$$($(S3) get-bucket-versioning --bucket devops-lab-relatorios --query Status --output text)" = Enabled

test: validate smoke-s3

plan-migration:
	$(TF) -chdir=terraform plan -input=false -no-color

plan-services:
	$(TF) -chdir=terraform/services plan -input=false -no-color

.PHONY: test-compat

test-compat:
	bash scripts/test-ministack-compat.sh

.PHONY: app-build app-up app-stop app-test app-integration

APP := docker compose -f app/compose.yml

app-build:
	$(APP) build api worker

app-up:
	$(APP) up -d --no-build api worker

app-stop:
	$(APP) stop api worker

app-test:
	$(APP) build tests
	$(APP) run --rm --no-deps tests

app-integration:
	bash scripts/test-reports-integration.sh

.PHONY: k8s-install k8s-cluster k8s-images k8s-validate k8s-deploy k8s-diagnose k8s-test

k8s-install:
	bash scripts/install-kubernetes-tools.sh

k8s-cluster:
	bash scripts/kubernetes.sh cluster

k8s-images:
	bash scripts/kubernetes.sh images

k8s-validate:
	bash scripts/kubernetes.sh validate

k8s-deploy:
	bash scripts/kubernetes.sh deploy

k8s-diagnose:
	bash scripts/kubernetes.sh diagnose

k8s-test:
	bash scripts/test-kubernetes.sh

.PHONY: trivy-install ci-validate ci-unit ci-integration ci-build ci-security ci-local

trivy-install:
	bash scripts/install-trivy.sh

ci-validate:
	python3 scripts/check-ci.py
	bash scripts/ci.sh validate
	bash scripts/ci.sh secrets

ci-unit:
	bash scripts/ci.sh unit

ci-integration:
	bash scripts/ci.sh integration

ci-build:
	bash scripts/ci.sh build api
	bash scripts/ci.sh build worker

ci-security:
	bash scripts/ci.sh security

ci-local:
	$(MAKE) ci-validate
	$(MAKE) ci-unit
	$(MAKE) ci-integration
	$(MAKE) ci-build
	$(MAKE) ci-security
