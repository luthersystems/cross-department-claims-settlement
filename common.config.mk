# Copyright © 2021 Luther Systems, Ltd. All right reserved.

# config.mk
#
# General project configuration that configures make targets and tracks
# dependency versions.

# PROJECT and VERSION are attached to docker images and phylum deployment
# artifacts created during the build process.
PROJECT=cdcs
VERSION=0.1.0-SNAPSHOT
SERVICE_DIR=portal

# The makefiles use docker images to build artifacts in this project.  These
# variables configure the images used for builds.
# https://github.com/luthersystems/buildenv
BUILDENV_TAG=v0.0.92

# These variables control the version numbers for parts of the Luther platform
# and should be kept up-to-date to leverage the latest platform features.
# See release notes: https://docs.luthersystems.com/luther/platform/release-notes
# v2.252.0 or later: the claim flow is a defflow (phylum/claim.lisp).
# From v2.266.1 on, substrate keeps connector requests in a private data
# collection of their own, connectorhub, so three versions move together:
# connectorhub v0.0.32 or later reads it, and fabric-network-builder v0.1.4 or
# later adds it to a new network. A network made by an older builder lacks it,
# and each connector request on it fails. To replace it, run make down,
# make -C fabric clean-generated and make up.
SUBSTRATE_VERSION=v2.266.1
CC_VERSION=${SUBSTRATE_VERSION}
CHAINCODE_VERSION=${CC_VERSION}
VERSION_SUBSTRATE=${CC_VERSION} # is this needed
SHIROCLIENT_VERSION=${SUBSTRATE_VERSION}
# v0.0.29.SNAPSHOT.13 or later: the hub must read substrate's luther:ev:N
# event keys (connectorhub#229), the SQL steps send bound args, which older
# hubs drop (connectorhub#296), and the Zoho and ServiceNow steps call
# create_invoice and create_incident, which older hubs refuse (connectorhub#298).
CONNECTORHUB_VERSION=v0.0.32
SHIROTESTER_VERSION=${SUBSTRATE_VERSION}
# https://github.com/luthersystems/fabric-network-builder
NETWORK_BUILDER_VERSION=v0.1.4
MARTIN_VERSION=v0.1.0

# A golang module proxy server can greatly help speed up docker builds but the
# official proxy at https://proxy.golang.org only works for public modules.
# When your application needs private go module dependencies consider running a
# local athens-proxy server with an ssh/http configuration which can access
# private source repositories, otherwise set GOPRIVATE (or GONOPROXY and
# GONOSUMDB) if private modules are needed.  Though be aware that GOPRIVATE
# requires credentials (e.g. for github ssh) be available during builds which
# complicates things considerably.
# 		https://docs.gomods.io/
# 		https://golang.org/ref/mod#private-modules
GOPROXY ?= https://proxy.golang.org
GOPRIVATE ?=
GONOPROXY ?= ${GOPRIVATE}
GONOSUMDB ?= ${GOPRIVATE}

# These variables configure the Hyperledger Fabric image versions for running
# the full test network.
FABRIC_IMAGE_TAG=2.5.13
FABRIC_CA_IMAGE_TAG=1.5.12
BASE_IMAGE_TAG=0.4.22
