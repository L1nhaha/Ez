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
	open "build/Ez.app"

samples:
	./scripts/make-samples.sh

icon:
	python3 scripts/make-icon.py

test:
	@echo "==> Engine diagnostics"
	./build/Ez.app/Contents/MacOS/Ez --test "Samples/设计资料.zip"
	./build/Ez.app/Contents/MacOS/Ez --list "Samples/设计资料.zip" | head -12
	@rm -rf /tmp/ez-make-test
	./build/Ez.app/Contents/MacOS/Ez --extract "Samples/设计资料.zip" /tmp/ez-make-test "设计资料/界面稿"
	@find /tmp/ez-make-test -type f
	./build/Ez.app/Contents/MacOS/Ez --test-temp-archive
	./build/Ez.app/Contents/MacOS/Ez --test-clipboard "Samples/设计资料.zip" "设计资料/说明.txt"
	./build/Ez.app/Contents/MacOS/Ez --window-diagnostic "Samples/设计资料.zip" "Samples/项目备份.7z"
	@rm -rf /tmp/ez-make-export && mkdir -p /tmp/ez-make-export
	./build/Ez.app/Contents/MacOS/Ez --export-entry "Samples/设计资料.zip" "设计资料/界面稿" /tmp/ez-make-export/界面稿
	@test -f "/tmp/ez-make-export/界面稿/按钮文案.txt"

clean:
	rm -rf build .build/AppIcon.iconset
