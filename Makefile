APP      := build/VoxelReverie.app
BIN      := $(APP)/Contents/MacOS/voxelreverie
RES      := $(APP)/Contents/Resources
SOURCES  := $(shell find Sources -name '*.swift') Package.swift
SCOPE    := $(shell find Shaders/Microscope -name '*.metal')
SHADERS  := $(filter-out $(SCOPE),$(shell find Shaders -name '*.metal'))

all: $(BIN) $(RES)/Saver.metallib $(RES)/Microscope.metallib $(APP)/Contents/Info.plist

# Copied to a new file and moved over the old: the kernel kills a signed binary rewritten in place.
$(BIN): $(SOURCES)
	@mkdir -p "$(dir $@)"
	swift build -c release --product voxelreverie
	cp "$$(swift build -c release --show-bin-path)/voxelreverie" "$@.new"
	mv -f "$@.new" "$@"

$(RES)/Saver.metallib: $(SHADERS)
	@mkdir -p "$(RES)"
	xcrun metal -O3 -std=metal3.1 Shaders/Saver.metal -o "$@"

# With the two files it shares with the flight. The workbench has one of its own: the app's must match the app's binary.
$(RES)/Microscope.metallib build/microscope/Microscope.metallib: $(SCOPE) Shaders/Common/Color.metal Shaders/Passes/Capture.metal
	@mkdir -p "$(dir $@)"
	xcrun metal -O3 -std=metal3.1 Shaders/Microscope/Microscope.metal -o "$@"

$(APP)/Contents/Info.plist: Info.plist
	@mkdir -p "$(dir $@)"
	cp Info.plist "$@"

# The microscope's workbench, beside its shaders: tools/vrgpu -- build/microscope/culture
culture: build/microscope/Microscope.metallib
	swift build -c release --product culture
	cp "$$(swift build -c release --show-bin-path)/culture" build/microscope/culture.new
	mv -f build/microscope/culture.new build/microscope/culture

# The unit tests run a few small kernels, so under the GPU lock; golden.sh renders through vrr, which takes it itself.
test: all
	tools/vrgpu -- swift test
	tools/golden.sh

# Unused shader code: clang warns only in the main file, which the split leaves as an include list.
lint:
	tools/lint.sh

clean:
	trash build .build

.PHONY: all culture test lint clean
