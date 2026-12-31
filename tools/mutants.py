#!/usr/bin/env python3
"""Shows that each unit test bites: makes one deliberate change to the code a test guards, runs that test, and restores
the file with git checkout. A mutant the test lets through is a test to strengthen.

  tools/mutants.py [regex]    run the mutants whose test name matches (all by default)

Run from a clean tree (it refuses a file with uncommitted changes). The GPU tests run under tools/vrgpu.
"""
import os, re, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
S, C = 'Sources/StrataCore/', 'Sources/Strata/'

# (test, file, old, new): old must occur exactly once in file.
MUTANTS = [
    # Shader contracts: the CPU side, and the shader side once.
    ('SiegeTests/testEveryBesiegerHasGroundOfHisOwn', S + 'Battle/Siege+Quarters.swift', 'if let p { taken.append(p) }', ''),
    ('PurseTests/testEverythingHasAPrice', S + 'Battle/Purse.swift', '.strikeJet: 82_500_000, ', ''),
    ('PurseTests/testABillIsReadAtAGlance', S + 'Battle/Purse.swift', 'y >= 999.95', 'y >= 1000'),
    ('ShaderFunctionTests/testHashesMatchBitForBit', S + 'World/Provinces.swift', '&* 277803737', '&* 277803739'),
    ('ShaderFunctionTests/testHashesMatchBitForBit', 'Shaders/Noise/Noise.metal', '* 1597334677u ^ pcg(uint(p.y) * 3812015801u ^ s)); }',
     '* 1597334677u ^ pcg(uint(p.y) * 3812015803u ^ s)); }'),
    ('ShaderFunctionTests/testProvincesMatchTheShader', S + 'World/Provinces.swift', 'smoothstep(0.24, 0.32,', 'smoothstep(0.25, 0.32,'),
    ('ShaderFunctionTests/testKeyLightMatchesMakeLight', S + 'Sky/KeyLight.swift', 'max(-sun.y * 0.7, 0.08)', 'max(-sun.y * 0.7, 0.10)'),
    ('ShaderFunctionTests/testKeyLightMatchesMakeLight', S + 'Sky/KeyLight.swift', 'if e > -0.02 { return (simd_normalize(SIMD3(sun.x, 0.05,',
     'if e > -0.02 { return (simd_normalize(SIMD3(sun.x, 0.06,'),
    ('ShaderFunctionTests/testKeyLightMatchesMakeLight', S + 'Sky/KeyLight.swift', 'm > 0.5)', 'm > 1.5)'),
    ('ShaderFunctionTests/testKeyLightMatchesMakeLight', S + 'Sky/KeyLight.swift', 'm > 0.5)', 'm > 0.3)'),
    ('ShaderFunctionTests/testCloudSeaMatchesTheShader', S + 'Sky/SkyClock.swift', 'smoothstep(-0.24, -0.08, e)', 'smoothstep(-0.24, -0.10, e)'),
    ('ShaderFunctionTests/testLitSitesMatchLampLevel', S + 'Camera/FlightCamera+Shots.swift', '% MapLayout.maxLamps) &* 7717)',
     '% MapLayout.maxLamps) &* 7719)'),
    ('ShaderLayoutTests/testConstantsMatchTheShader', S + 'World/MapLayout.swift', 'caveCell = 256.0', 'caveCell = 128.0'),
    ('ShaderLayoutTests/testLayoutsMatchTheShader', C + 'GPU/Frame.swift', '    var lights = SIMD4<Float>()\n    var refs = SIMD4<Int32>()\n',
     '    var refs = SIMD4<Int32>()\n    var lights = SIMD4<Float>()\n'),
    # Bug reports.
    ('BugReportStateTests/testHoldsEveryKeyBugclipReads', C + 'BugReport/BugReport.swift', '"yawDeg": num(r.yaw * d)', '"yaw": num(r.yaw * d)'),
    ('BugReportStateTests/testHoldsEveryKeyBugclipReads', C + 'BugReport/BugReport.swift', 'state["renderScale"] = num(renderScale)\n', ''),
    ('BugReportStateTests/testFramesReplayAsRecorded', C + 'BugReport/BugReport.swift', '"pitchDeg": num(r.pitch * d)', '"pitchDeg": num(r.pitch)'),
    ('BugReportStateTests/testCamHoldsTheRecordedPose', C + 'BugReport/BugRecorder.swift', r'"\(pos.x),\(pos.z),\(pos.y),', r'"\(pos.x),\(pos.y),\(pos.z),'),
    ('BugReportStateTests/testReplayReadsTheMomentsAsTheyWereSeen', C + 'BugReport/BugRecorder.swift', 'sights.compactMap { $0 }.sorted { $0.time < $1.time }', 'sights.compactMap { $0 }'),
    ('BugReportStateTests/testTheMenuReadsWhatTheFixerWrites', 'tools/bugfix/fixer', '"report": last, "folder": folder}', '"report": last}'),
    # The sky clock.
    ('SkyClockTests/testNothingStepsThroughADay', S + 'Sky/SkyClock.swift', '0.9 + 2 * .pi * (phase - floor(phase))',
     '0.9 + 1.9 * .pi * (phase - floor(phase))'),
    ('SkyClockTests/testNothingStepsThroughADay', S + 'Sky/SkyClock.swift', '< 0.25 ? n - 1 : n', '< 0.25 ? n : n'),
    ('SkyClockTests/testNothingStepsThroughADay', S + 'Sky/SkyClock.swift', 'return ph < 0.25 ?', 'return ph < 0.15 ?'),
    # Settings.
    # The powder.
    ('PowderTests/testLayoutsMatchTheShader', C + 'Powder/Studio.swift', 'grain = 16, ink = 8 * 16', 'grain = 16, ink = 7 * 16'),
    ('PowderTests/testThePressureTakesOutWhatPilesUp', 'Shaders/Powder/Air.metal', 'b[k] = s * 0.5;', 'b[k] = s * 2;'),
    ('PowderTests/testAMomentComesBackFromItsSeedAndTick', C + 'Powder/Studio.swift', 'memory = 12 * rate', 'memory = 3 * rate'),
    ('BarrageTests/testNothingAppearsInSightAndTheAirIsNeverEmptyForLong', S + 'Powder/Barrage.swift', '{ born = t - back }', '{ born = t - back + 0.3 }'),
    ('BarrageTests/testNothingAppearsInSightAndTheAirIsNeverEmptyForLong', S + 'Powder/Barrage.swift', 'while t < end - 1.05 {', 'while t < end - 3 {'),
    ('BarrageTests/testThereIsRoomForAllThatIsInTheAir', S + 'Powder/Barrage.swift', 'room = 19_000_000', 'room = 13_000_000'),
    ('BarrageTests/testAnyMomentCanBeComeBackTo', S + 'Powder/Barrage.swift', 'dice = Dice(seed, UInt32(truncatingIfNeeded: number))', 'dice = number == 0 ? Dice(seed, 0) : dice'),
    ('BarrageTests/testColoursThatMeetLivenEachOther', S + 'Powder/Barrage.swift', 'return ring[n - 1].livens(ring[0]) ? ring : nil', 'return ring'),
    # The glass.
    ('GlassTests/testLayoutsMatchTheShader', C + 'Glass/Pane.swift', 'struct Look { var fade: Float, headroom: Float, encoded: UInt32 }', 'struct Look { var headroom: Float, fade: Float, encoded: UInt32 }'),
    ('GlassTests/testLightObeysTheGlass', 'Shaders/Glass/Trace.metal', 'sin(2 * M_PI_F * air * f.gap * out / nm)', 'sin(M_PI_F * air * f.gap * out / nm)'),
    ('GlassTests/testLightObeysTheGlass', 'Shaders/Glass/Trace.metal', 'order * (1 - shut) * 0.001', 'order * 0.001'),
    ('GlassTests/testACrackGivesWayToALampBitByBit', 'Shaders/Glass/Common.metal', 'return smoothstep(0.0, 24.0, gone)', 'return 1'),
    ('GlassTests/testAStripWidensAsItsRaysPart', 'Shaders/Glass/Trace.metal', '2 * f.bend * r.wide', 'f.bend * r.wide'),
    ('GlassTests/testAStripWidensAsItsRaysPart', 'Shaders/Glass/Trace.metal', 'm.y * push * 240 * step', 'push * 240 * step'),
    ('GlassTests/testAMomentComesOutTheSameFromTheSheetThatWasKept', C + 'Glass/Pane.swift', 'Pane.replayed * Pane.rate } ?? past.first', '0 } ?? past.first'),
    ('CracksTests/testASheetPutAwayBreaksOnAsIfItHadStayed', S + 'Glass/Cracks.swift', 'add([dice])', 'add([Dice(1)])'),
    ('CracksTests/testItGoesOnBreakingAndHealing', S + 'Glass/Cracks.swift', 'open -= pieces[i].length', 'open -= 0'),
    ('CracksTests/testNoCrackCrossesAnother', S + 'Glass/Cracks.swift', 'if t * l > 0.02, t <= best', 'if t * l > 2, t <= best'),
    ('CracksTests/testACrackIsOneSmoothCurve', S + 'Glass/Cracks.swift', 'if b > 130, p.open == p.wide { break }', 'if b > 130 { break }'),
    ('CracksTests/testAFewRunFarAndMostHardlyAtAll', S + 'Glass/Cracks.swift', 'let left = long ? (', 'let left = long ? 60 : false ? ('),
    ('SettingsTests/testTheViewsTakeTurns', S + 'Config/Scene.swift', 'Scene.views[(i + 1)...]', 'Scene.views[i...]'),
    ('SettingsTests/testParsesASnapshotCommand', S + 'Config/Settings.swift', 'CGSize(width: p[0], height: p[1])', 'CGSize(width: p[1], height: p[0])'),
    ('SettingsTests/testDefaultsLeaveTheSaversChoices', S + 'Config/Settings.swift', 'package var phase: Double?', 'package var phase: Double? = 0'),
    ('SettingsTests/testDefaultsLeaveTheSaversChoices', S + 'Config/Settings.swift', 'if p.count == 2 {', 'if p.count >= 1, p.count <= 2 {'),
    ('SettingsTests/testBiomeByNameOrNumber', S + 'Config/Biome.swift', '$0.caseInsensitiveCompare(name) == .orderedSame', '$0 == name'),
    ('SettingsTests/testBiomeRoundTripsThroughTheSeed', S + 'Config/Biome.swift', 'UInt32(biome) << 20', 'UInt32(biome) << 19'),
    ('SettingsTests/testSceneAndSlide', S + 'Config/Settings.swift', 's.scene = Scene(rawValue: next())', 's.scene = Scene(rawValue: next()) ?? .flight'),
    ('SettingsTests/testItIsHeardOnlyWhenStartedByHand', S + 'Config/Scene.swift', 'self == .always || self == .started && byHand', 'self != .never'),
    ('VoyageTests/testAFlightComesBackWhereItWas', S + 'Camera/Voyage.swift', 'pitch: pitch, roll: roll, time: time', 'pitch: pitch, roll: 0, time: time'),
    # The microscope.
    ('MicroscopeTests/testLayoutsMatchTheShader', C + 'Microscope/NeuralCulture.swift', 'excite = 300', 'excite = 304'),
    ('MicroscopeTests/testAWorldGrowsTheSameFromItsSeed', C + 'Microscope/DividingCulture.swift', 'dice = Dice(lab.seed)', 'dice = Dice(.random(in: 1...9999))'),
    ('MicroscopeTests/testAWorldPutAwayGrowsOnAsIfItHadStayed', C + 'Microscope/SoupCulture.swift', '[molecules[0], scent[0], strains, freed, copy]', '[molecules[0], strains, freed, copy]'),
    ('MicroscopeTests/testTheSlideChangesAtTheEndOfAWorld', C + 'Microscope/Dish.swift', 'n >= lifetime { change() }', 'n > lifetime + 40 { change() }'),
    # The battlefield.
    ('CommandTests/testABattlePutAwayGoesOnAsIfItHadStayed', S + 'Battle/Command.swift', 'will: will, bled: bled,', 'will: will, bled: will,'),
    ('CommandTests/testAHouseKeepsItsArmsWhenItsLineDiesOut', S + 'Battle/House.swift', 'child.replaceSubrange(Minds.arms, with: houses[h].genome[Minds.arms])', '_ = child'),
    ('CommandTests/testTheRouterFindsTheShortestWays', S + 'Battle/Router.swift', 'let e = d + min(c, 4000)', 'let e = d + min(c, 24)'),
    ('FleetTests/testNoShipIsMovedButByHerOwnWayOrABlow', S + 'Fleet/Seamanship.swift', '* 0.15, 0) * 3, 5) * dt', '* 0.15, 0) * 30, 500) * dt'),
    ('FleetTests/testNobodyIsMusteredOnTopOfAnother', S + 'Fleet/Armada.swift', '130 - 45 * Float(strikes / 2)', '130'),
    ('FleetTests/testEveryFlashIsHeardAsItIsSeen', S + 'Fleet/Armada+Din.swift', '(k >= new || b.born > from + Armada.ahead)', 'k >= new'),
    ('FleetTests/testEveryFlashIsHeardAsItIsSeen', S + 'Fleet/Armada+Din.swift', 'moment: (x.b.born - from) * 30 + opens', 'moment: opens'),
    ('ScoreTests/testWhatIsSeenIsHeardAtItsMoment', C + 'Sound/Score.swift', '(n.moment >= 0 ? n.moment : luck()) * Float(window)', 'luck() * Float(window)'),
    ('FleetTests/testAShipThatLiesInTheWayIsGoneRound', S + 'Fleet/Seamanship.swift', 'ships[i].gone < Armada.under) }', 'ships[i].gone < 0) }'),
    ('ScoreTests/testABallIsHeardToStrikeThoughItIsSmall', C + 'Sound/Score.swift', 'burst && lands ? blow', 'false ? blow'),
    ('BatteryTests/testABatterysShotsAreAllOfOneGun', C + 'Sound/Bank.swift', 'make ?? takes[i].make == takes[i].make', 'true'),
    ('ScoreTests/testWhatThePictureDoesNotShowIsHeardBehindWhatItDoes', C + 'Sound/Score.swift', 'let loud = h.hush * (', 'let loud = ('),
    ('LabelTests/testWhateverIsNamedIsOnTheMap', S + 'Battle/Labels.swift', 'if !s.dull { all.append', 'if !s.dull, !s.road { all.append'),
    ('LabelTests/testWordsFindTheirPlace', S + 'Battle/Labels.swift', '($0.key.count, $0.key) > ($1.key.count, $1.key)', '($0.key.count, $0.key) < ($1.key.count, $1.key)'),
    ('BattleTests/testLayoutsMatchTheShader', C + 'Battle/Battle.swift', 'soldier = 48', 'soldier = 64'),
    ('BattleTests/testABattlePutAwayGoesOnAsIfItHadStayed', C + 'Battle/Battle+Kept.swift', 'heads, numbers, ground.relief', 'heads, ground.relief'),
    ('BattleTests/testNobodyJumpsAsATickEnds', 'Shaders/Battle/Guise.metal', 's.at = s.man.at - s.man.step * (1 - v.part);', 's.at = s.man.at;'),
    ('BattleTests/testNobodyJumpsAsATickEnds', 'Shaders/Battle/Troop.metal', 'if (arm != GUNS) { at += strayOf(s.at, own.xy, v, seen_);', 'if (arm != GUNS) { at += strayOf(a.at, own.xy, v, seen_);'),
    ('BattleTests/testANewBattleFollowsAWonOne', C + 'Battle/Theatre.swift', '            league.settle(contenders, victor: won.side, seed: seed, plans: plans)\n', ''),
    # Table decoders.
    ('MapTablesTests/testSitesDecodeWithTheirLamps', S + 'World/MapTables.swift', 'code / 32 - 16', 'code / 32 - 15'),
    ('MapTablesTests/testGiantsAndCavesDecodeFromTheirSharedBuffer', S + 'World/MapTables.swift', 'p[$0].flags & 1 != 0', 'p[$0].flags & 2 != 0'),
    ('MapTablesTests/testTowersDecodeTheirPackedFields', S + 'World/TowerInfo.swift', 'Double((d.w >> 8) & 255)', 'Double((d.w >> 16) & 255)'),
    ('IslandsTests/testParsesStandingSlots', S + 'Islands/Islands.swift', 'massif: i >= win * win', 'massif: i > win * win + 2'),
    ('IslandsTests/testShadingTableHoldsTheNearestFirst', S + 'Islands/Islands+ShadingTable.swift', '.sorted { simd_length($0.pos - p) < simd_length($1.pos - p) }',
     '.sorted { simd_length($0.pos - p) > simd_length($1.pos - p) }'),
    # The autopilot and the birds.
    ('WildlifeTests/testASeedFliesTheSamePathAndRaisesTheSameBirds', S + 'Camera/FlightCamera+Autopilot.swift',
     'sin(t * 0.0131 * k + 1.3) * 0.5', 'sin(t * 0.0131 * k + 1.3) * 0.5 + Double.random(in: 0..<1e-6)'),
    ('WildlifeTests/testASeedFliesTheSamePathAndRaisesTheSameBirds', S + 'Wildlife/Wildlife.swift', 'return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)',
     'return Double.random(in: 0..<1)'),
    ('WildlifeTests/testUploadWritesEveryBirdWhereTheShaderReadsIt', S + 'Wildlife/Wildlife+Upload.swift',
     'let birds = (Wildlife.maxFlocks + Wildlife.maxClusters) * 2', 'let birds = (Wildlife.maxFlocks + Wildlife.maxClusters) * 2 + 8'),
    # The simulated worlds' clock.
    ('BeatTests/testEveryFrameGetsItsStepOnAScreenThatRunsALittleFastOrSlow', S + 'Math/Beat.swift', ' * 0.98', ''),
    ('BeatTests/testTwoDisplaysShareTheSteps', S + 'Math/Beat.swift', '(debt + 0.5).rounded(.down)', 'debt.rounded(.up)'),
    # Scene tiles and the terrain lookup.
    ('SceneTilesTests/testRectsCoverEveryTileOnce', S + 'Render/SceneTiles.swift', 'rects[i].x1 == x1, rects[i].v == v', 'rects[i].v == v'),
    ('SceneTilesTests/testRectsCoverEveryTileOnce', S + 'Render/SceneTiles.swift', 'tx = x1 + 1', 'tx = x1 + 2'),
    ('TerrainTests/testLooksUpTheColumnUnderAPoint', S + 'World/Terrain.swift', 'return cz * s + cx', 'return cx * s + cz'),
    ('TerrainTests/testLooksUpTheColumnUnderAPoint', S + 'World/Terrain.swift', 'u < 4000 ? u : nil', 'u < 5000 ? u : nil'),
]

GPU = ('ShaderFunctionTests', 'ShaderLayoutTests', 'MicroscopeTests', 'BattleTests', 'PowderTests', 'GlassTests')


def main():
    pick = re.compile(sys.argv[1] if len(sys.argv) > 1 else '')
    caught = missed = 0
    for test, path, old, new in MUTANTS:
        if not pick.search(test):
            continue
        full = os.path.join(ROOT, path)
        if subprocess.run(['git', 'diff', '--quiet', '--', path], cwd=ROOT).returncode:
            sys.exit(f'{path} has uncommitted changes')
        text = open(full).read()
        if text.count(old) != 1:
            print(f'SKIP   {test}: {path}: the original occurs {text.count(old)} times')
            continue
        open(full, 'w').write(text.replace(old, new))
        try:
            cmd = ['swift', 'test', '--filter', test]
            if test.startswith(GPU):
                cmd = ['tools/vrgpu', '--'] + cmd
            r = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True)
        finally:
            subprocess.run(['git', 'checkout', '--', path], cwd=ROOT, check=True)
        out = r.stdout + r.stderr
        # A compiler error carries line and column; a failed assertion only the line.
        built = not re.search(r'\.swift:\d+:\d+: error:', out)
        failed = r.returncode != 0 and built
        caught += failed
        missed += not failed
        why = next((l.split('error: ', 1)[1][:160] for l in out.splitlines() if 'XCTAssert' in l or 'Fatal error' in l), '')
        print(f'{"CAUGHT" if failed else "MISSED" if built else "NOBUILD"} {test}: {path}: {old.strip()[:50]!r} -> {new.strip()[:50]!r}  {why}',
              flush=True)
    print(f'{caught} caught, {missed} not caught')
    sys.exit(1 if missed else 0)


if __name__ == '__main__':
    main()
