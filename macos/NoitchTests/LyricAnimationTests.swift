import QuartzCore
import Testing
@testable import Noitch

struct LyricAnimationTests {
    private func descendants(_ layer: CALayer) -> [CALayer] {
        (layer.sublayers ?? []).flatMap { [$0] + descendants($0) }
    }

    private func pairedText(with layer: CATextLayer, matching value: String) -> CATextLayer? {
        guard let group = layer.superlayer?.superlayer else { return nil }
        let pair = layer.fontSize == 12 ? group.superlayer ?? group : group
        return descendants(pair).compactMap { $0 as? CATextLayer }.first { $0.string as? String == value }
    }

    @Test func readingsTravelWithTheirOriginalLines() throws {
        let scene = HomeScene(layout: HomeLayout(size: IslandGeometry.expandedSize, headerHeight: 38), scale: 2)
        var model = HomeModel()
        model.isOnStage = true
        model.lyricIndex = 0
        model.stageLines = ["", "first", "second", "third"]
        model.stageRomanizations = ["", "first reading", "second reading", "third reading"]
        scene.apply(model)
        let textLayers = descendants(scene.root).compactMap { $0 as? CATextLayer }
        let first = try #require(textLayers.first { $0.string as? String == "first reading" })
        let second = try #require(textLayers.first { $0.string as? String == "second reading" })
        let firstReading = try #require(first.superlayer?.superlayer)
        let firstOriginal = try #require(firstReading.superlayer)
        let secondReading = try #require(second.superlayer?.superlayer)
        let secondOriginal = try #require(secondReading.superlayer)
        #expect(pairedText(with: first, matching: "first") != nil)
        #expect(pairedText(with: second, matching: "second") != nil)
        let previousPosition = firstOriginal.position

        model.lyricIndex = 1
        model.stageLines = ["first", "second", "third", "fourth"]
        model.stageRomanizations = ["first reading", "second reading", "third reading", "fourth reading"]
        scene.apply(model)
        let active = try #require(descendants(scene.root).compactMap { $0 as? CATextLayer }.first { $0.string as? String == "second reading" })
        #expect(pairedText(with: active, matching: "second") != nil)
        #expect(active.opacity == 1)
        #expect(active.superlayer?.superlayer?.opacity == 0.7)
        if !Motion.reduceMotion {
            #expect(firstReading.superlayer === firstOriginal)
            #expect(secondReading.superlayer === secondOriginal)
            #expect(first.string as? String == "first reading")
            #expect(second.string as? String == "second reading")
            #expect(firstOriginal.position.y < previousPosition.y)
            #expect(firstReading.opacity == 0)
            #expect(firstOriginal.animation(forKey: "position") != nil)
            #expect(secondOriginal.animation(forKey: "position") != nil)
            #expect(secondReading.animation(forKey: "opacity")?.duration == secondOriginal.animation(forKey: "position")?.duration)
        }

        // Seeking replaces whole pairs; a Latin-only current line must not inherit the old reading.
        model.lyricIndex = 9
        model.stageLines = ["before", "Latin only", "after", ""]
        model.stageRomanizations = ["", "", "later reading", ""]
        scene.apply(model)
        let current = try #require(descendants(scene.root).compactMap { $0 as? CATextLayer }.first { $0.string as? String == "Latin only" })
        #expect(pairedText(with: current, matching: "") != nil)
    }

    @Test func longStageLyricsKeepTheirSizeAndCanRevealTheirEnd() throws {
        let layout = HomeLayout(size: IslandGeometry.expandedSize, headerHeight: 38)
        let scene = HomeScene(layout: layout, scale: 2)
        let lyric = String(repeating: "君の名前を教えて", count: 8) + "世界"
        let reading = String(repeating: "Kimi no namae o oshiete ", count: 10) + "sekai"
        var model = HomeModel()
        model.isOnStage = true
        model.lyricIndex = 0
        model.stageLines = ["short", lyric, "", ""]
        model.stageRomanizations[1] = reading
        scene.apply(model)

        let layers = descendants(scene.root).compactMap { $0 as? CATextLayer }
        let original = try #require(layers.first { $0.string as? String == lyric })
        let romanization = try #require(layers.first { $0.string as? String == reading })
        let viewport = try #require(original.superlayer)
        #expect(original.fontSize == 20)
        #expect(original.truncationMode == .none)
        #expect(viewport.bounds.width == layout.stageLine(0).width)
        #expect(viewport.masksToBounds)
        #expect(scene.stageOverflow(-1) == 0)
        #expect(scene.stageOverflow(0) > 0)
        #expect(original.frame.minX == 0)

        scene.setStageOffset(scene.stageOverflow(0), slot: 0)
        #expect(original.frame.maxX == viewport.bounds.width)
        #expect(romanization.frame.maxX == viewport.bounds.width)

        model.elapsedText = "0:01"
        scene.apply(model)
        #expect(original.frame.maxX == viewport.bounds.width)
        model.lyricIndex = 1
        scene.apply(model)
        #expect(original.frame.minX == 0)
        #expect(romanization.frame.minX == 0)
    }
}
