# Remote I/O firmware: check, test, firmware. Missing optional tools are reported, not hidden.
.PHONY: check test firmware vectors format fmt-check lint

check: vectors-check fmt-check lint test

test:
	pio test -e native

firmware:
	pio run -e esp32dev

vectors:
	python3 -I tools/gen_vectors.py

vectors-check:
	python3 -I tools/gen_vectors.py --check

format:
	clang-format -i src/*.c src/*.h lib/remote_io_proto/src/*.c lib/remote_io_proto/include/*.h \
		include/*.h test/test_remote_io_proto/test_remote_io_proto.c

fmt-check:
	@if command -v clang-format >/dev/null 2>&1; then \
		clang-format --dry-run -Werror src/*.c src/*.h lib/remote_io_proto/src/*.c \
			lib/remote_io_proto/include/*.h include/*.h test/test_remote_io_proto/test_remote_io_proto.c \
		&& echo "clang-format: ok"; \
	else echo "SKIPPED: clang-format not installed"; fi

lint:
	@if command -v cppcheck >/dev/null 2>&1; then \
		cppcheck --enable=warning,style,performance,portability --error-exitcode=1 --inline-suppr \
			--suppress=missingIncludeSystem --suppress=unusedFunction --std=c11 -q \
			-I lib/remote_io_proto/include -I include lib/remote_io_proto src \
		&& echo "cppcheck: ok"; \
	else echo "SKIPPED: cppcheck not installed"; fi
