.PHONY: dsl unit test functional check demo clean

POSITIVE     = tests/deadlock/positive/*.dsl demo/positive/*.dsl demo/termination/*.dsl
NEGATIVE     = tests/deadlock/negative/*.dsl demo/negative/*.dsl
CONSERVATIVE = tests/deadlock/conservative/*.dsl demo/conservative/*.dsl
FUNCTIONAL   = tests/functional/*.dsl demo/positive/*.dsl

# Remove the old binary before copying: overwriting a running/signed binary
# in place can get it killed by macOS.
# The leading @ keeps make from echoing these commands; errors are still shown.
dsl:
	@dune build ./bin/main.exe
	@rm -f dsl
	@cp _build/default/bin/main.exe dsl
	@chmod u+w dsl

# OCaml unit tests, one executable per module (tests/validation/)
unit:
	@dune build 2>&1
	@dune test --force

# positive/*.dsl     : must be accepted AND have no deadlock in any schedule
# negative/*.dsl     : must be rejected by the type checker (exit 1)
#                      AND really deadlock in some schedule (exit 3 without type check)
# conservative/*.dsl : must be rejected (exit 1) although no schedule deadlocks (exit 0)
test: dsl
	@fail=0; for f in $(POSITIVE); do \
	  [ -e "$$f" ] || continue; \
	  if ./dsl --explore "$$f" > /dev/null 2>&1; then echo "OK:     $$f"; \
	  else fail=1; echo "FAILED: $$f (should be accepted and deadlock-free)"; fi; \
	done; [ $$fail -eq 0 ]
	@fail=0; for f in $(NEGATIVE); do \
	  [ -e "$$f" ] || continue; \
	  ./dsl --check "$$f" > /dev/null 2>&1; rc=$$?; \
	  ./dsl --deadlocks "$$f" > /dev/null 2>&1; dl=$$?; \
	  if [ $$rc -eq 1 ] && [ $$dl -eq 3 ]; then echo "OK:     $$f"; \
	  else fail=1; echo "FAILED: $$f (should be rejected [got $$rc] and deadlock [got $$dl])"; fi; \
	done; [ $$fail -eq 0 ]
	@fail=0; for f in $(CONSERVATIVE); do \
	  [ -e "$$f" ] || continue; \
	  ./dsl --check "$$f" > /dev/null 2>&1; rc=$$?; \
	  ./dsl --deadlocks "$$f" > /dev/null 2>&1; dl=$$?; \
	  if [ $$rc -eq 1 ] && [ $$dl -eq 0 ]; then echo "OK:     $$f"; \
	  else fail=1; echo "FAILED: $$f (should be rejected [got $$rc] and deadlock-free [got $$dl])"; fi; \
	done; [ $$fail -eq 0 ]

# every name.dsl that has a name.expected is run once and compared
functional: dsl
	@fail=0; for f in $(FUNCTIONAL); do \
	  exp="$${f%.dsl}.expected"; \
	  [ -e "$$exp" ] || continue; \
	  if ./dsl "$$f" 2>&1 | diff -q - "$$exp" > /dev/null; \
	  then echo "OK:     $$f"; \
	  else fail=1; echo "FAILED: $$f (output differs from $$exp)"; fi; \
	done; [ $$fail -eq 0 ]

# all test suites
check: unit test functional

# the demo: every program in demo/, with the tool's full output
demo: dsl
	@for f in demo/positive/*.dsl demo/race/*.dsl demo/termination/*.dsl; do \
	  echo "=================== ./dsl --explore $$f"; ./dsl --explore "$$f"; echo; \
	done; \
	for f in demo/negative/*.dsl demo/conservative/*.dsl; do \
	  echo "=================== ./dsl --check $$f"; ./dsl --check "$$f"; \
	  echo "=================== ./dsl --deadlocks $$f"; ./dsl --deadlocks "$$f"; echo; \
	done; true

clean:
	dune clean
	rm -f dsl
