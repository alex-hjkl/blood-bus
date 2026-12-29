.PHONY: desktop consumer check test safety fuzz examples interop bench verify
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
	blood test --fuzz $(FUZZ)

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

verify: consumer check test safety fuzz interop bench
