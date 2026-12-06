# SPDX-License-Identifier: GPL-3.0-or-later
#
# Orchestration only: ordering and "already done" tracking. Every step is a
# script in scripts/ (runnable by hand, idempotent); versions live in
# versions.conf; shared paths in scripts/common.sh. To add a dependency: write
# scripts/dep-X.sh and add it to DEPS (OpenFOAM needs it) or EXTRA_DEPS (only
# the plugins need it, so it does not invalidate the OpenFOAM chain).
#
# Paths and tags are read from the environment by the scripts (FOAM_TREE,
# EXT_PREFIX, PLUGINS_DIR, FOAM_TAG, WM_NCOMPPROCS, EXTRA_APPS, ...).

# Everything the build creates lives under BUILD_ROOT (git-ignored). `make where`
# shows where and how big. `make install` is the only step that writes outside.
BUILD_ROOT ?= $(CURDIR)/build
STAMPS     ?= $(BUILD_ROOT)/stamps
PREFIX     ?= /opt/aeroelast-cfd
# PREFIX is deliberately NOT exported: conda's pkg-config reads $PREFIX to
# relocate its search path, which hides the whole conda environment from
# configure. Only install.sh needs it, and gets it on its own command line.
export BUILD_ROOT

DEPS = dep-openmpi dep-scotch dep-metis dep-fftw
# Needed only by the adapter plugin, so it does not invalidate the OpenFOAM
# chain when it is added or rebuilt.
EXTRA_DEPS = dep-boost dep-eigen dep-libxml2 dep-petsc dep-slepc dep-precice

.DEFAULT_GOAL := help
.PHONY: help all dev release base check configure reconfigure deps src apps plugins \
        verify package install where clean distclean status

help:
	@echo "make dev        native build up to verified plugins (no package)"
	@echo "make release    everything from source, then the tarball (PREFER=source)"
	@echo "make base       everything the plugins build on (deps + OpenFOAM), no plugins: the base image"
	@echo "steps:          check configure deps src apps plugins verify package"
	@echo "make reconfigure   redo the system-vs-source decision (drops dependent stamps)"
	@echo "make install    copy the staged package to PREFIX (default /opt/aeroelast-cfd)"
	@echo "make where      BUILD_ROOT and the space it uses    make status   steps done"
	@echo "make clean      wipe OpenFOAM build products"
	@echo "variables:      BUILD_ROOT PREFIX PLUGINS_REF PLUGINS_DIR FOAM_TAG PREFER WITH_SCOTCH WITH_BOOST WITH_PRECICE ..."
	@echo "docs:           docs/dependencies.md"

dev all: verify

# check and configure are cheap and informational: asking for them by name always
# reruns them. A rerun of configure also reruns everything that depends on it.
check:
	rm -f $(STAMPS)/check
	$(MAKE) $(STAMPS)/check
configure:
	rm -f $(STAMPS)/configure
	$(MAKE) $(STAMPS)/configure
deps:      $(STAMPS)/deps-site $(addprefix $(STAMPS)/,$(EXTRA_DEPS))
src:       $(STAMPS)/openfoam-src
apps:      $(STAMPS)/openfoam-apps
plugins:   $(STAMPS)/plugins
verify:    $(STAMPS)/verify
package:   $(STAMPS)/package
install:   $(STAMPS)/package
	PREFIX=$(PREFIX) scripts/install.sh

$(STAMPS)/configure:                         $(STAMPS)/check
$(addprefix $(STAMPS)/,$(DEPS)):             $(STAMPS)/configure
$(addprefix $(STAMPS)/,$(EXTRA_DEPS)):       $(STAMPS)/configure
# ptscotch compiles against MPI, so MPI comes first. preCICE needs MPI, PETSc
# and its own build dependencies; PETSc needs MPI too.
$(STAMPS)/dep-scotch:                         $(STAMPS)/dep-openmpi
$(STAMPS)/dep-petsc:                          $(STAMPS)/dep-openmpi
$(STAMPS)/dep-slepc:                          $(STAMPS)/dep-petsc
$(STAMPS)/dep-precice:                        $(STAMPS)/dep-openmpi \
                                             $(STAMPS)/dep-boost $(STAMPS)/dep-eigen \
                                             $(STAMPS)/dep-libxml2 $(STAMPS)/dep-petsc
$(STAMPS)/openfoam-clone:                    $(STAMPS)/check
$(STAMPS)/plugins-clone:                     $(STAMPS)/check
$(STAMPS)/deps-site:                         $(addprefix $(STAMPS)/,$(DEPS)) $(STAMPS)/openfoam-clone
$(STAMPS)/openfoam-src:                      $(STAMPS)/deps-site
$(STAMPS)/openfoam-apps:                     $(STAMPS)/openfoam-src
# Every extra dep is a prerequisite of plugins (the adapter links libprecice;
# the structural solvers will link SLEPc), so `make package` ships them all.
$(STAMPS)/plugins:                           $(STAMPS)/openfoam-apps \
                                             $(addprefix $(STAMPS)/,$(EXTRA_DEPS)) \
                                             $(STAMPS)/plugins-clone
$(STAMPS)/verify:                            $(STAMPS)/plugins
$(STAMPS)/package:                           $(STAMPS)/verify

# One rule for every step: stamp name == script name. A step reruns when a
# prerequisite stamp is newer (e.g. new deps => openfoam-src rebuilds
# incrementally).
$(STAMPS)/%:
	@mkdir -p $(STAMPS)
	scripts/$*.sh
	@touch $@

release:
	$(MAKE) PREFER=source reconfigure
	$(MAKE) PREFER=source package

# What the base image carries: configured deps, OpenFOAM src/ and apps. The
# release then only runs plugins-clone, plugins, verify and package on top.
# PREFER comes from the caller (source for the standalone flavour).
base:
	$(MAKE) reconfigure
	$(MAKE) $(STAMPS)/openfoam-apps $(addprefix $(STAMPS)/,$(EXTRA_DEPS))

reconfigure:
	rm -f $(STAMPS)/configure $(addprefix $(STAMPS)/,$(DEPS)) \
	      $(addprefix $(STAMPS)/,$(EXTRA_DEPS)) $(STAMPS)/deps-site

clean:
	scripts/clean.sh
	rm -f $(STAMPS)/openfoam-src $(STAMPS)/openfoam-apps $(STAMPS)/plugins $(STAMPS)/verify $(STAMPS)/package

distclean:
	rm -rf $(BUILD_ROOT)

where:
	@echo "BUILD_ROOT = $(BUILD_ROOT)"
	@du -sh $(BUILD_ROOT)/* 2>/dev/null || echo "(empty)"
	@du -sh $(BUILD_ROOT) 2>/dev/null; df -h $(BUILD_ROOT) 2>/dev/null | tail -1 || true

status:
	@for s in check configure $(DEPS) $(EXTRA_DEPS) openfoam-clone plugins-clone deps-site openfoam-src openfoam-apps plugins verify package; do \
	    if [ -f $(STAMPS)/$$s ]; then echo "  done  $$s"; else echo "  ----  $$s"; fi; done
