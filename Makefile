APP      := build/VoxelReverie.app
BIN      := $(APP)/Contents/MacOS/voxelreverie
RES      := $(APP)/Contents/Resources
SOURCES  := $(shell find Sources -name '*.swift') Package.swift
SCOPE    := $(shell find Shaders/Microscope -name '*.metal')
WAR      := $(shell find Shaders/Battle -name '*.metal')
DUST     := $(shell find Shaders/Powder -name '*.metal')
SHEET    := $(shell find Shaders/Glass -name '*.metal')
# What the three of them share, with each other and with the flight.
SHARED   := Shaders/Common/Random.metal Shaders/Common/Light.metal Shaders/Common/Color.metal Shaders/Common/Pressed.metal Shaders/Passes/Capture.metal
SHADERS  := $(filter-out $(SCOPE) $(WAR) $(DUST) $(SHEET) Shaders/Common/Random.metal Shaders/Common/Light.metal Shaders/Common/Pressed.metal,$(shell find Shaders -name '*.metal'))

# Recordings of the sounds of war, where tools/sound/gather.py has made a bank of them. They may be used but not published, so they are never in git, and without
# them the battles are heard as the synthesizer makes them.
SOUNDS   := $(patsubst build/sounds/%,$(RES)/Sounds/%,$(wildcard build/sounds/bank.*))

all: $(BIN) $(RES)/Saver.metallib $(RES)/Microscope.metallib $(RES)/Battle.metallib $(RES)/BattleCamera.metallib $(RES)/Powder.metallib $(RES)/Glass.metallib $(RES)/fixer $(APP)/Contents/Info.plist $(SOUNDS)

# Run from the installed app, which stays where it is.
$(RES)/fixer: tools/bugfix/fixer
	@mkdir -p "$(dir $@)"
	cp "$<" "$@"

$(RES)/Sounds/%: build/sounds/%
	@mkdir -p "$(dir $@)"
	cp "$<" "$@"

# Copied to a new file and moved over the old: the kernel kills a signed binary rewritten in place.
$(BIN): $(SOURCES)
	@mkdir -p "$(dir $@)"
	swift build -c release --product voxelreverie
	cp "$$(swift build -c release --show-bin-path)/voxelreverie" "$@.new"
	mv -f "$@.new" "$@"

# Written beside it and then moved: whoever runs with the old one still reads from it.
$(RES)/Saver.metallib: $(SHADERS)
	@mkdir -p "$(RES)"
	xcrun metal -O3 -std=metal3.1 Shaders/Saver.metal -o "$(@D)/new-$(@F)"
	mv -f "$(@D)/new-$(@F)" "$@"

# The workbench has one of its own: the app's must match the app's binary.
$(RES)/Microscope.metallib build/microscope/Microscope.metallib: $(SCOPE) $(SHARED)
	@mkdir -p "$(dir $@)"
	xcrun metal -O3 -std=metal3.1 Shaders/Microscope/Microscope.metal -o "$(@D)/new-$(@F)"
	mv -f "$(@D)/new-$(@F)" "$@"

$(RES)/Battle.metallib build/battle/Battle.metallib: $(WAR) $(SHARED)
	@mkdir -p "$(dir $@)"
	xcrun metal -O3 -std=metal3.1 Shaders/Battle/Battle.metal -o "$(@D)/new-$(@F)"
	mv -f "$(@D)/new-$(@F)" "$@"

$(RES)/BattleCamera.metallib build/battle/BattleCamera.metallib: $(WAR) $(SHARED)
	@mkdir -p "$(dir $@)"
	xcrun metal -O3 -std=metal3.1 -DCAMERA Shaders/Battle/Battle.metal -o "$(@D)/new-$(@F)"
	mv -f "$(@D)/new-$(@F)" "$@"

$(RES)/Powder.metallib build/powder/Powder.metallib: $(DUST) $(SHARED)
	@mkdir -p "$(dir $@)"
	xcrun metal -O3 -std=metal3.1 Shaders/Powder/Powder.metal -o "$(@D)/new-$(@F)"
	mv -f "$(@D)/new-$(@F)" "$@"

$(RES)/Glass.metallib build/glass/Glass.metallib: $(SHEET) $(SHARED)
	@mkdir -p "$(dir $@)"
	xcrun metal -O3 -std=metal3.1 Shaders/Glass/Glass.metal -o "$(@D)/new-$(@F)"
	mv -f "$(@D)/new-$(@F)" "$@"

# With the commit it is made from, which a bug report names; written anew only when that has changed.
COMMIT   := $(shell git describe --always --dirty --abbrev=12 --exclude='*' 2>/dev/null)
$(APP)/Contents/Info.plist: FORCE
	@mkdir -p "$(dir $@)"
	@sed "s/STRATA_COMMIT/$(COMMIT)/" Info.plist > build/Info.plist
	@cmp -s build/Info.plist "$@" || cp build/Info.plist "$@"
FORCE:

# The microscope's workbench, beside its shaders: tools/vrgpu -- build/microscope/culture
culture: build/microscope/Microscope.metallib
	swift build -c release --product culture
	cp "$$(swift build -c release --show-bin-path)/culture" build/microscope/culture.new
	mv -f build/microscope/culture.new build/microscope/culture

# The battle's, likewise: tools/vrgpu -- build/battle/battle
battle: build/battle/Battle.metallib build/battle/BattleCamera.metallib
	swift build -c release --product battle
	cp "$$(swift build -c release --show-bin-path)/battle" build/battle/battle.new
	mv -f build/battle/battle.new build/battle/battle

# The powder's: tools/vrgpu -- build/powder/powder
powder: build/powder/Powder.metallib
	swift build -c release --product powder
	cp "$$(swift build -c release --show-bin-path)/powder" build/powder/powder.new
	mv -f build/powder/powder.new build/powder/powder

# The glass's: tools/vrgpu -- build/glass/glass
glass: build/glass/Glass.metallib
	swift build -c release --product glass
	cp "$$(swift build -c release --show-bin-path)/glass" build/glass/glass.new
	mv -f build/glass/glass.new build/glass/glass

# The unit tests run a few small kernels, so under the GPU lock; golden.sh renders through vrr, which takes it itself.
test: all
	tools/vrgpu -- swift test
	tools/golden.sh

# Unused shader code: clang warns only in the main file, which the split leaves as an include list.
lint:
	tools/lint.sh

clean:
	trash build .build

.PHONY: all culture battle powder glass test lint clean
