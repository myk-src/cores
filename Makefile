CORE       ?= my.p0
SUITE      ?=
TEST       ?=
MAX_CYCLES ?= 50000
TRACE      ?= 0
VCD        ?= 0
VIEW       ?= all
DIR        ?= auto

RUNNER := python3 tests/runner/run_tests.py

TEST_FLAGS := --core $(CORE) --max-cycles $(MAX_CYCLES)
ifneq ($(SUITE),)
  TEST_FLAGS += --suite $(SUITE)
endif
ifneq ($(TEST),)
  TEST_FLAGS += --test $(TEST)
endif
ifeq ($(TRACE),1)
  TEST_FLAGS += --trace
endif
ifeq ($(VCD),1)
  TEST_FLAGS += --vcd
endif

.PHONY: test lint compare diagram clean

test:
	$(RUNNER) $(TEST_FLAGS)

lint:
	$(RUNNER) --core $(CORE) --lint

compare:
	$(RUNNER) --compare

diagram:
	python3 tools/live_diagram.py --core $(CORE) --view $(VIEW) --direction $(DIR) --watch

clean:
	rm -rf build
