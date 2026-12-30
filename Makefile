.PHONY: extended desktop consumer check test safety fuzz examples interop bench verify
check:
	blood check
	blood lint

test:
	blood test --dev
	blood test --release

safety:
	blood test --guard
	blood test --guard=underflow
	blood test --asan
	blood test --ubsan
	blood test --tsan

FUZZ ?= 5000
fuzz:
	blood test --skip-tag socket-seeds --fuzz $(FUZZ)
	blood test --tag socket-seeds --engine native --seeds $(FUZZ)

examples:
	scripts/examples.sh --release

desktop: examples
	bin/desktop

interop: examples
	scripts/interop.sh

bench:
	scripts/examples.sh --bench --samples 20 --min-ms 25

consumer:
	scripts/consumer.sh

extended: examples
	timeout 20 /usr/bin/python3 scripts/broker.py
	timeout 15 /usr/bin/python3 scripts/tcp-daemon.py

verify: consumer check test safety fuzz interop bench
