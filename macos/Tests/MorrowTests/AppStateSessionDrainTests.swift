import XCTest
@testable import Morrow
import MorrowCore

@MainActor
final class AppStateSessionDrainTests: XCTestCase {
    private var appState: AppState!
    private var pendingTasks: [Task<Data, Never>] = []

    override func setUp() async throws {
        try await super.setUp()
        pendingTasks = []
        appState = AppState()
    }

    override func tearDown() async throws {
        let waiters = appState.permissionQueue.map(\.event) + appState.questionQueue.map(\.event)
        for event in waiters {
            appState.handlePeerDisconnect(sessionId: event.sessionId ?? "default", agentId: event.agentId)
        }
        for task in pendingTasks {
            _ = try? await awaitValue(of: task)
        }
        appState = nil
        try await super.tearDown()
    }

    // MARK: - #12: Companion answers for Codex App Server wizard questions

    func testAnswerCompanionQuestionResolvesSingleQuestionCodexAppServerItem() throws {
        var resolvedAnswers: [String: [String]]?
        let sessionId = "codexapp:thread-single"
        var snapshot = SessionSnapshot(startTime: Date())
        snapshot.status = .waitingQuestion
        appState.sessions[sessionId] = snapshot

        let item = AskUserQuestionItem(
            payload: QuestionPayload(question: "Choose a branch", options: ["main", "dev"]),
            answerKey: "branch_key",
            multiSelect: false
        )
        let request = QuestionRequest(
            event: AppState.makeCodexAppServerQuestionEvent(sessionId: sessionId),
            question: item.payload,
            resolution: .codexAppServer { resolvedAnswers = $0 },
            isFromPermission: false,
            askUserQuestionState: AskUserQuestionState(items: [item], answers: [:])
        )
        appState.questionQueue.append(request)

        appState.answerCompanionQuestion("main", expectedSessionId: sessionId)

        XCTAssertTrue(appState.questionQueue.isEmpty)
        XCTAssertEqual(resolvedAnswers, ["branch_key": ["main"]])
        XCTAssertEqual(appState.sessions[sessionId]?.status, .processing)
    }

    func testAnswerCompanionQuestionResolvesMultiQuestionCodexAppServerItem() throws {
        var resolvedAnswers: [String: [String]]?
        let sessionId = "codexapp:thread-multi"
        var snapshot = SessionSnapshot(startTime: Date())
        snapshot.status = .waitingQuestion
        appState.sessions[sessionId] = snapshot

        let item1 = AskUserQuestionItem(
            payload: QuestionPayload(question: "Target environment?", options: ["staging", "prod"]),
            answerKey: "env_key",
            multiSelect: false
        )
        let item2 = AskUserQuestionItem(
            payload: QuestionPayload(question: "Run migrations?", options: ["yes", "no"]),
            answerKey: "migrate_key",
            multiSelect: false
        )
        let request = QuestionRequest(
            event: AppState.makeCodexAppServerQuestionEvent(sessionId: sessionId),
            question: item1.payload,
            resolution: .codexAppServer { resolvedAnswers = $0 },
            isFromPermission: false,
            askUserQuestionState: AskUserQuestionState(items: [item1, item2], answers: [:])
        )
        appState.questionQueue.append(request)

        appState.answerCompanionQuestion("staging", expectedSessionId: sessionId)
        XCTAssertEqual(appState.questionQueue.count, 1, "First answer must not resolve before second question is answered")
        XCTAssertNil(resolvedAnswers)
        XCTAssertEqual(appState.questionQueue.first?.askUserQuestionState?.answers["env_key"], "staging")

        appState.answerCompanionQuestion("yes", expectedSessionId: sessionId)
        XCTAssertTrue(appState.questionQueue.isEmpty)
        XCTAssertEqual(resolvedAnswers, [
            "env_key": ["staging"],
            "migrate_key": ["yes"],
        ])
        XCTAssertEqual(appState.sessions[sessionId]?.status, .processing)
    }

    // MARK: - #13: nil sessionId -> "default" normalization in drains and predicates

    func testHandlePeerDisconnectDefaultSessionDrainsNilSessionIdRequestsAndResumesContinuations() async throws {
        let permEvent = try makeEvent([
            "hook_event_name": "PermissionRequest",
            "agent_id": "perm-agent",
            "tool_name": "Bash",
            "tool_input": ["command": "ls"],
        ])
        XCTAssertNil(permEvent.sessionId)
        let permTask = await startHookRequest { [appState] in
            appState!.handlePermissionRequest(permEvent, continuation: $0)
        }
        pendingTasks.append(permTask)

        let questionEvent = try makeEvent([
            "hook_event_name": "PermissionRequest",
            "agent_id": "q-agent",
            "tool_name": "AskUserQuestion",
            "tool_input": ["questions": [["question": "Proceed?", "options": [["label": "Yes"], ["label": "No"]]]]],
        ])
        XCTAssertNil(questionEvent.sessionId)
        let questionTask = await startHookRequest { [appState] in
            appState!.handleAskUserQuestion(questionEvent, continuation: $0)
        }
        pendingTasks.append(questionTask)

        XCTAssertEqual(appState.permissionQueue.count, 1)
        XCTAssertEqual(appState.questionQueue.count, 1)
        XCTAssertEqual(appState.sessions["default"]?.status, .waitingQuestion)

        appState.handlePeerDisconnect(sessionId: "default", agentId: "perm-agent")

        XCTAssertTrue(appState.permissionQueue.isEmpty)
        XCTAssertEqual(appState.questionQueue.count, 1)
        XCTAssertEqual(appState.sessions["default"]?.status, .waitingQuestion)
        let permData = try await awaitValue(of: permTask)
        XCTAssertEqual(permData, AppState.noDecisionAnswer)

        appState.handlePeerDisconnect(sessionId: "default", agentId: "q-agent")

        XCTAssertTrue(appState.questionQueue.isEmpty)
        XCTAssertEqual(appState.sessions["default"]?.status, .processing)
        let questionData = try await awaitValue(of: questionTask)
        XCTAssertEqual(questionData, AppState.noDecisionAnswer)
    }

    func testSettleAfterWaitEndedPreservesWaitingStateForRemainingNilSessionIdItems() async throws {
        let connPerm1 = UUID()
        let connPerm2 = UUID()
        let connQuestion = UUID()

        let permEvent1 = try makeEvent(["hook_event_name": "PermissionRequest", "tool_name": "Bash", "tool_input": ["command": "echo 1"]])
        let permEvent2 = try makeEvent(["hook_event_name": "PermissionRequest", "tool_name": "Bash", "tool_input": ["command": "echo 2"]])
        let questionEvent = try makeEvent([
            "hook_event_name": "PermissionRequest",
            "agent_id": "q-agent",
            "tool_name": "AskUserQuestion",
            "tool_input": ["questions": [["question": "Which?", "options": [["label": "A"]]]]],
        ])

        let t1 = await startHookRequest { [appState] in
            appState!.handlePermissionRequest(permEvent1, continuation: $0, hookConnectionId: connPerm1)
        }
        let t2 = await startHookRequest { [appState] in
            appState!.handlePermissionRequest(permEvent2, continuation: $0, hookConnectionId: connPerm2)
        }
        let t3 = await startHookRequest { [appState] in
            appState!.handleAskUserQuestion(questionEvent, continuation: $0, hookConnectionId: connQuestion)
        }
        pendingTasks.append(contentsOf: [t1, t2, t3])

        // Drop first permission via hookGone -> second nil-sessionId permission still remains -> .waitingApproval
        appState.handleHookGone(connectionId: connPerm1)
        _ = try await awaitValue(of: t1)
        XCTAssertEqual(appState.permissionQueue.count, 1)
        XCTAssertEqual(appState.sessions["default"]?.status, .waitingApproval)

        // Drop second permission via hookGone -> nil-sessionId question still remains -> .waitingQuestion
        appState.handleHookGone(connectionId: connPerm2)
        _ = try await awaitValue(of: t2)
        XCTAssertTrue(appState.permissionQueue.isEmpty)
        XCTAssertEqual(appState.questionQueue.count, 1)
        XCTAssertEqual(appState.sessions["default"]?.status, .waitingQuestion)

        // Drop remaining question via hookGone -> nothing left -> .processing
        appState.handleHookGone(connectionId: connQuestion)
        _ = try await awaitValue(of: t3)
        XCTAssertTrue(appState.questionQueue.isEmpty)
        XCTAssertEqual(appState.sessions["default"]?.status, .processing)
    }

    func testWasWaitingEventForDefaultSessionDrainsNilSessionIdQuestionAndKeepsNilSessionIdPermission() async throws {
        let questionEvent = try makeEvent([
            "hook_event_name": "PermissionRequest",
            "tool_name": "AskUserQuestion",
            "tool_input": ["questions": [["question": "Continue?", "options": [["label": "Yes"]]]]],
        ])
        let questionTask = await startHookRequest { [appState] in
            appState!.handleAskUserQuestion(questionEvent, continuation: $0)
        }
        pendingTasks.append(questionTask)

        let permEvent = try makeEvent([
            "hook_event_name": "PermissionRequest",
            "agent_id": "bg-agent",
            "tool_name": "Bash",
            "tool_input": ["command": "pwd"],
        ])
        let permTask = await startHookRequest { [appState] in
            appState!.handlePermissionRequest(permEvent, continuation: $0)
        }
        pendingTasks.append(permTask)

        XCTAssertEqual(appState.sessions["default"]?.status, .waitingApproval)

        // A non-Notification/SessionStart/SessionEnd/PreCompact event for the default session
        // triggers blanket question drain + stillHasPermission check.
        let postToolEvent = try makeEvent(["hook_event_name": "PostToolUse", "tool_name": "Read"])
        XCTAssertNil(postToolEvent.sessionId)
        appState.handleEvent(postToolEvent)

        _ = try await awaitValue(of: questionTask)
        XCTAssertTrue(appState.questionQueue.isEmpty)
        XCTAssertEqual(appState.permissionQueue.count, 1)
    }

    // MARK: - Helpers

    private func makeEvent(_ payload: [String: Any]) throws -> HookEvent {
        try XCTUnwrap(HookEvent(from: try JSONSerialization.data(withJSONObject: payload)))
    }
}
