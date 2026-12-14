SHELL := /bin/bash
.PHONY: all build debug install run samples icon test clean

all: build

build:
	./scripts/build.sh release

debug:
	./scripts/build.sh debug

install: build
	./scripts/install.sh --no-build

run:
	open "build/ArchiveX.app"

samples:
	./scripts/make-samples.sh

icon:
	python3 scripts/make-icon.py

test:
	@echo "==> Engine diagnostics"
	./build/ArchiveX.app/Contents/MacOS/ArchiveX --test "Samples/设计资料.zip"
	./build/ArchiveX.app/Contents/MacOS/ArchiveX --list "Samples/设计资料.zip" | head -12
	@rm -rf /tmp/archivex-make-test
	./build/ArchiveX.app/Contents/MacOS/ArchiveX --extract "Samples/设计资料.zip" /tmp/archivex-make-test "设计资料/界面稿"
	@find /tmp/archivex-make-test -type f

clean:
	rm -rf build .build/AppIcon.iconset
