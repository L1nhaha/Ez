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
	open "build/Ez易压.app"

samples:
	./scripts/make-samples.sh

icon:
	python3 scripts/make-icon.py

test:
	@echo "==> Engine diagnostics"
	./build/Ez易压.app/Contents/MacOS/Ez易压 --test "Samples/设计资料.zip"
	./build/Ez易压.app/Contents/MacOS/Ez易压 --list "Samples/设计资料.zip" | head -12
	@rm -rf /tmp/ez-make-test
	./build/Ez易压.app/Contents/MacOS/Ez易压 --extract "Samples/设计资料.zip" /tmp/ez-make-test "设计资料/界面稿"
	@find /tmp/ez-make-test -type f
	./build/Ez易压.app/Contents/MacOS/Ez易压 --test-temp-archive
	./build/Ez易压.app/Contents/MacOS/Ez易压 --test-clipboard "Samples/设计资料.zip" "设计资料/说明.txt"
	./build/Ez易压.app/Contents/MacOS/Ez易压 --window-diagnostic "Samples/设计资料.zip" "Samples/项目备份.7z"
	@rm -rf /tmp/ez-make-export && mkdir -p /tmp/ez-make-export
	./build/Ez易压.app/Contents/MacOS/Ez易压 --export-entry "Samples/设计资料.zip" "设计资料/界面稿" /tmp/ez-make-export/界面稿
	@test -f "/tmp/ez-make-export/界面稿/按钮文案.txt"

clean:
	rm -rf build .build/AppIcon.iconset
