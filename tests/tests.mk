# SPDX-FileCopyrightText: 2026 CoreTensor Inc.
# SPDX-License-Identifier: CERN-OHL-P-2.0
#
# common test discovery
# Auto-discover tests from tests/vunit/

COMMON_TESTS_ALL := $(patsubst tests/vunit/tb_%.vhd,%,$(wildcard tests/vunit/tb_*.vhd))
COMMON_TESTS_ENABLED := $(filter-out $(BROKEN_COMMON) $(QUIRKS_COMMON),$(COMMON_TESTS_ALL))
