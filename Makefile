SHELL := bash
.DEFAULT_GOAL := help

IOS := mobile/ios/Cinemacore
ANDROID := mobile/android
RELEASE_DIR := $(CURDIR)/release

.PHONY: help version check fmt tag changelog build build-all build-changed \
	test test-all test-changed test-go test-swift test-android \
	dev-ios dev-android \
	ios-xtool ios-ipa ios-xcode ios-release android android-apk android-release \
	tag-release release release-dry-run web \
	desktop-deps desktop-test desktop-build desktop-release desktop-run

help:
	@printf '%s\n' \
	  'Cinemacore builds (artifacts land in release/, gitignored)' \
	  '' \
	  '  make version                 generate iOS xcconfig + CI plist from VERSION' \
	  '  make check                   validate VERSION, tag format and gofmt' \
	  '  make changelog               preview the section the next release records' \
	  '  make tag                     tag the current commit with VERSION (local)' \
	  '  make build                   versioned Go build + versioned debug APK' \
	  '  make build-changed           build only surfaces changed since upstream/last commit' \
	  '  make build-all               build Go + Android + Desktop release artifacts' \
	  '  make test                    alias for make test-all' \
	  '  make test-changed            run only tests for changed surfaces' \
	  '  make test-all                Go race suite + Swift core + Android + Desktop tests' \
	  '' \
	  'Devices' \
	  '  make dev-ios ARGS="--usb"    build, install and run on a connected iPhone' \
	  '  make dev-android             build and install the debug APK on a device/emulator' \
	  '' \
	  'iOS' \
	  '  make ios-xtool ARGS="..."    xtool build with the real version embedded' \
	  '  make ios-ipa ARGS="..."      unsigned device .ipa via xtool -> release/' \
	  '  make ios-xcode               unsigned simulator build via xcodebuild' \
	  '  make ios-test                iOS unit tests on a simulator' \
	  '  make ios-release             exact CI pipeline: unsigned .ipa + simulator .app.zip' \
	  '' \
	  'Android' \
	  '  make android                 debug APK' \
	  '  make android-apk             debug APK alias' \
	  '  make android-release         installable release APK (debug-signed without a keystore)' \
	  '' \
	  'Desktop' \
	  '  make desktop-deps            install GTK/WebKitGTK/libmpv build dependencies' \
	  '  make desktop-test [FILE=...] flutter analyze + desktop tests (or one file)' \
	  '  make desktop-build ARGS=debug   Go sidecar + Linux bundle (debug or release)' \
	  '  make desktop-release         release Linux bundle + tarball -> release/' \
	  '  make desktop-run             run the debug Linux bundle' \
	  '' \
	  'Releases' \
	  '  make release-dry-run ARGS="patch --channel beta"' \
	  '  make release ARGS="patch --channel beta"' \
	  '' \
	  'Docs: docs/BUILDING.md, RELEASING.md, docs/IOS-CI.md, desktop/README.md'

version:
	./scripts/generate-version

# CI's first Go gate (ci.yml Format). Run it here so whitespace drift never
# reaches the remote.
fmt:
	@test -z "$$(gofmt -l .)" || { echo "gofmt needed: $$(gofmt -l .)"; exit 1; }

check: fmt
	./scripts/version --check

# Tag the version already in VERSION; `make release` bumps and tags in one go.
tag:
	./scripts/tag

# Read-only: what scripts/release would prepend to CHANGELOG.md from the
# Conventional Commits since the last reachable tag. The file itself is written
# only by a real release, so an increment is recorded exactly once.
changelog:
	@range=$$(git describe --tags --abbrev=0 --match 'v*' 2>/dev/null || true); \
	./scripts/changelog --version "$$(cat VERSION)" $${range:+--range "$$range"}

build: version
	go build ./...
	$(MAKE) android

build-all: version
	go build ./...
	$(MAKE) android-release
	$(MAKE) desktop-release

build-changed:
	@surfaces=$$(node scripts/changed-surfaces); \
	echo "Changed surfaces: $${surfaces:-none}"; \
	for s in $$surfaces; do \
	  case "$$s" in \
	    go) go build ./... ;; \
	    android) $(MAKE) android ;; \
	    desktop) $(MAKE) desktop-build ARGS=debug ;; \
	  esac; \
	done

test: test-all

test-all: test-go test-swift test-android desktop-test

test-changed:
	@surfaces=$$(node scripts/changed-surfaces); \
	echo "Changed surfaces: $${surfaces:-none}"; \
	for s in $$surfaces; do \
	  case "$$s" in \
	    go) $(MAKE) test-go ;; \
	    ios) $(MAKE) test-swift ;; \
	    android) $(MAKE) test-android ;; \
	    desktop) $(MAKE) desktop-test ;; \
	  esac; \
	done

test-go:
	GOWORK=off go test $(or $(PKG),./core/... ./server/...) -race

test-swift:
	cd mobile/ios/CinemacoreCore && swift test $(if $(FILTER),--filter "$(FILTER)",)

test-android:
	cd $(ANDROID) && ./gradlew :app:testDebugUnitTest

dev-ios:
	./scripts/xtool dev run $(ARGS)

dev-android:
	@set -a; source <(./scripts/version --env); set +a; \
	cd $(ANDROID) && ./gradlew :app:installDebug

# xtool cannot expand $(BUILD_SETTINGS); the wrapper swaps in a concrete
# Info.plist for the build and restores the committed dev fallback afterwards.
ios-xtool:
	./scripts/xtool dev build $(ARGS)

ios-ipa:
	@set -a; source <(./scripts/version --env); set +a; \
	./scripts/xtool dev build --configuration release --ipa $(ARGS) && \
	mkdir -p $(RELEASE_DIR) && \
	cp $(IOS)/xtool/Cinemacore.ipa $(RELEASE_DIR)/Cinemacore-$$APP_TAG-unsigned.ipa

# Committed project, Xcode only. Ad-hoc signing for the simulator: an unsigned
# arm64 simulator app is not launchable.
ios-xcode:
	cd $(IOS) && xcodebuild \
	  -project Cinemacore.xcodeproj \
	  -scheme $${IOS_SCHEME:-Cinemacore} \
	  -configuration Release \
	  -destination 'generic/platform=iOS Simulator' \
	  -derivedDataPath .build/DerivedData \
	  CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="-" \
	  build

# The Darwin lane: the same tests, on a simulator, against the iOS SDK. CI runs
# this on tags only; `make test-swift` is the gate.
ios-test:
	./scripts/ios-test

ios-release:
	./scripts/ios-build

android android-apk:
	@set -a; source <(./scripts/version --env); set +a; \
	cd $(ANDROID) && ./gradlew :app:assembleDebug && \
	mkdir -p $(RELEASE_DIR) && \
	cp app/build/outputs/apk/debug/app-debug.apk \
	  $(RELEASE_DIR)/Cinemacore-$$APP_TAG-debug.apk

# Without CINEMACORE_KEYSTORE* Gradle signs with the debug key so the APK
# installs; set those vars for a real production signature.
android-release:
	@set -a; source <(./scripts/version --env); set +a; \
	cd $(ANDROID) && ./gradlew :app:assembleRelease && \
	mkdir -p $(RELEASE_DIR) && \
	cp app/build/outputs/apk/release/app-release.apk \
	  $(RELEASE_DIR)/Cinemacore-$$APP_TAG.apk

release-dry-run:
	./scripts/release $(ARGS) --dry-run

release:
	./scripts/release $(ARGS)

web:
	@echo "No web app yet. Future web surfaces live in web/ — see web/README.md."

desktop-deps:
	./desktop/scripts/linux-deps.sh $(ARGS)

desktop-test:
	cd desktop && flutter analyze && flutter test $(FILE)

desktop-build:
	./desktop/scripts/build-linux.sh $(or $(ARGS),debug)

desktop-release:
	@set -a; source <(./scripts/version --env); set +a; \
	DESKTOP_VERSION=$$(tr -d '[:space:]' < desktop/VERSION); \
	./desktop/scripts/build-linux.sh release && \
	cp contracts/openapi.yaml desktop/build/linux/x64/release/bundle/openapi.yaml && \
	mkdir -p $(RELEASE_DIR) && \
	tar -C desktop/build/linux/x64/release/bundle -czf \
	  "$(RELEASE_DIR)/Cinemacore-desktop-v$${DESKTOP_VERSION}-$${APP_TAG}-linux-x64.tar.gz" .

desktop-run:
	./desktop/scripts/run-linux.sh $(ARGS)
