import XCTest
@testable import SeeSayAI

final class SeeSayAITests: XCTestCase {
    @MainActor
    func testEverySceneHasDistinctMaterialAndThreeQuestions() {
        XCTAssertEqual(Set(DemoScene.allCases.map(\.fileName)).count, 3)
        for scene in DemoScene.allCases {
            XCTAssertFalse(scene.context.isEmpty)
            XCTAssertEqual(scene.suggestions.count, 3)
            XCTAssertEqual(Set(scene.suggestions).count, 3)
        }
    }

    @MainActor
    func testEveryPresetReplyHasVisibleProvenance() {
        for scene in DemoScene.allCases {
            for question in scene.suggestions {
                let reply = OfflineDemo.reply(question: question, scene: scene, hasExternalAttachments: false, turn: 1)
                XCTAssertTrue(reply.source.contains("预置回答"))
                XCTAssertTrue(reply.source.contains(scene.title))
                XCTAssertFalse(reply.body.isEmpty)
            }
        }
    }

    @MainActor
    func testRealAttachmentsNeverReceiveSampleAnalysis() {
        for scene in DemoScene.allCases {
            let reply = OfflineDemo.reply(question: "请翻译我的私人文件", scene: scene, hasExternalAttachments: true, turn: 2)
            XCTAssertTrue(reply.source.contains("未分析真实内容"))
            XCTAssertTrue(reply.body.contains("不会调用 AI"))
            XCTAssertFalse(reply.source.contains(scene.title))
        }
    }

    @MainActor
    func testTextOnlyConversationDoesNotPretendToUseAI() {
        let reply = OfflineDemo.reply(question: "你好", scene: nil, hasExternalAttachments: false, turn: 1)
        XCTAssertTrue(reply.source.contains("未分析真实内容"))
        XCTAssertTrue(reply.body.contains("离线预置演示模式"))
    }

    @MainActor
    func testResearchFollowUpAddsDesignImplications() {
        let first = OfflineDemo.reply(question: "总结这段内容", scene: .research, hasExternalAttachments: false, turn: 1)
        let next = OfflineDemo.reply(question: "继续", scene: .research, hasExternalAttachments: false, turn: 2)
        XCTAssertNotEqual(first.body, next.body)
        XCTAssertTrue(next.body.contains("设计原则"))
    }

    @MainActor
    func testBilingualComparisonRetainsSourceText() {
        let reply = OfflineDemo.reply(question: "给我一版中英对照", scene: .translation, hasExternalAttachments: false, turn: 1)
        XCTAssertTrue(reply.body.contains("Good tools get out of the way."))
        XCTAssertTrue(reply.body.contains("好的工具"))
    }

    @MainActor
    func testComparisonDoesNotInventMeasuredResults() {
        let reply = OfflineDemo.reply(question: "比较两种工作流", scene: .comparison, hasExternalAttachments: false, turn: 1)
        XCTAssertTrue(reply.body.contains("尚无实测"))
    }

    @MainActor
    func testPresentationScriptDisclosesOfflineMode() {
        let reply = OfflineDemo.reply(question: "整理成演示讲稿", scene: .research, hasExternalAttachments: false, turn: 3)
        XCTAssertTrue(reply.body.contains("离线交互演示"))
        XCTAssertTrue(reply.body.contains("预置资料"))
    }
}
