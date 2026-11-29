# SPDX-FileCopyrightText: 2026 CoreTensor Inc.
# SPDX-License-Identifier: CERN-OHL-P-2.0
#
# common build and test rules

CT_GROUP := common

include sources.mk
include tests/skip.mk
include tests/tests.mk

COMMON_VHDL_ALL := $(COMMON_PKGS) $(PCI_PKGS) $(PCI_RTL) $(COMMON_AXI_BRAM)

$(eval $(call GROUP_RULES,common,COMMON,tests))

check: check-common
lint: lint-common
analyze: analyze-common
unit-tests: unit-tests-common

clean: clean-work

help::
	@echo "common targets:"
	@echo "  check              Lint (--warn-error) + unit tests"
	@echo "  lint               Lint only"
	@echo "  unit-tests         Unit tests only"
	@echo ""

.PHONY: check lint analyze unit-tests clean
