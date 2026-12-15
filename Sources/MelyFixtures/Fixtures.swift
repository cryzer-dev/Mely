import AppKit
import SwiftUI
import MelyCore
import MelyUI

/// Sample data and island builders shared by the snapshots and the layout checks.
@MainActor
public enum Fixtures {
    // MARK: Screens

    public struct Screen: Sendable {
        public let name: String
        public let geometry: IslandScreenGeometry
    }

    public static let macBook14 = Screen(name: "MacBook14", geometry: IslandScreenGeometry(
        screenWidth: 1512, safeAreaTop: 32, auxiliaryLeftWidth: 660, auxiliaryRightWidth: 660, menuBarHeight: 32))
    /// A taller menu bar and a wider notch.
    public static let macBook16 = Screen(name: "MacBook16", geometry: IslandScreenGeometry(
        screenWidth: 1728, safeAreaTop: 38, auxiliaryLeftWidth: 762, auxiliaryRightWidth: 762, menuBarHeight: 38))
    public static let external = Screen(name: "External", geometry: IslandScreenGeometry(
        screenWidth: 2560, safeAreaTop: 0, auxiliaryLeftWidth: nil, auxiliaryRightWidth: nil, menuBarHeight: 25))
    public static let screens = [macBook14, macBook16, external]

    // MARK: The island

    /// The expanded island as the app lays it out: the header level with the notch, the big
    /// Mely left, the section right (tasks 7.9, 7.10).
    public static func expandedApp<C: View>(_ tab: IslandTabs.Tab, geometry: IslandScreenGeometry? = nil,
                                            held: Bool = false, showsUsage: Bool = false, pose: CharacterPose = .idle,
                                            usage: PlanUsageStore? = nil, agents: AgentsModel? = nil, updateAvailable: Bool = false,
                                            focus: FocusTimer? = nil, backdrop: Color = Color(white: 0.85),
                                            @ViewBuilder content: () -> C) -> some View {
        let p = IslandPresentation(geometry: geometry ?? macBook14.geometry)
        p.mode = .expanded
        let body = content()
        return IslandRootView(presentation: p, compactLeading: { EmptyView() }, compactTrailing: AnyView(EmptyView()),
                              expanded: {
                                  HStack(alignment: .top, spacing: 12) {
                                      MelyStage(pose: pose)
                                          .underMely(focus: focus.map { AnyView(FocusCard(timer: $0, now: Date(), actions: FocusActions())) },
                                                     update: updateAvailable ? "1.4.0" : nil) {}
                                          .frame(width: MelyStage.columnWidth).padding(.top, 2)
                                      body
                                  }
                              },
                              header: { header(selected: tab, held: held, showsUsage: showsUsage,
                                               updateAvailable: updateAvailable, usage: usage ?? self.usage(.header), agents: agents) })
            .background(backdrop)
    }

    /// The expanded island's header, as the app builds it (task 7.9).
    public static func header(selected: IslandTabs.Tab, held: Bool = false, showsUsage: Bool = false,
                              updateAvailable: Bool = false, usage: PlanUsageStore? = nil, agents: AgentsModel? = nil) -> IslandHeader {
        let tabs = IslandTabs()
        tabs.selected = selected
        return IslandHeader(tabs: tabs, items: [
            .init(.sessions, icon: "house.fill", title: "Агенты"),
            .init(.chat, icon: "bubble.left.fill", title: "Чат"),
            .init(.today, icon: "calendar", title: "Сегодня"),
            .init(.tasks, icon: "checklist", title: "Задачи"),
            .init(.music, icon: "music.note", title: "Музыка"),
            .init(.notifications, icon: "bell.fill", title: "Уведомления", badge: 3),
            .init(.authenticator, icon: "key.fill", title: "Коды 2FA"),
        ], usage: usage ?? self.usage(.header), agents: agents, soundOn: true, heldOpen: held, updateAvailable: updateAvailable,
           showsUsage: showsUsage, toggleSound: {}, openSettings: {}, close: {})
    }

    /// The compact island: Mely (and a cover) left, the status right.
    public static func compact(_ geometry: IslandScreenGeometry, store: SessionStore, usage: PlanUsageStore?,
                               agents: AgentsModel? = nil,
                               music: NowPlayingModel?, focus: FocusTimer? = nil, pose: CharacterPose = .idle,
                               backdrop: Color = Color(white: 0.85)) -> some View {
        let p = IslandPresentation(geometry: geometry)
        p.mode = .compact
        return IslandRootView(presentation: p, compactLeading: { CompactLeading(music: music ?? NowPlayingModel(), pose: pose, focus: focus.map { FocusModel(timer: $0) }) },
                              compactTrailing: AnyView(CompactSessionStatus(store: store, usage: usage, agents: agents, music: music)),
                              expanded: { EmptyView() })
            .background(backdrop)
    }

    /// Any preview under the notch.
    public static func peek(_ content: PeekContent, geometry: IslandScreenGeometry? = nil,
                            backdrop: Color = Color(white: 0.85)) -> some View {
        let p = IslandPresentation(geometry: geometry ?? macBook14.geometry)
        p.peek = content
        p.mode = .peek
        p.dismissPeek = {}
        return IslandRootView(presentation: p, compactLeading: { EmptyView() }, compactTrailing: AnyView(EmptyView()),
                              expanded: { EmptyView() })
            .background(backdrop)
    }

    // MARK: Focus

    public enum Focus: String, CaseIterable, Sendable {
        case working, paused, onBreak, finished, breakOver
    }

    /// A 40-minute session 21:18 in (18:42 left), on «Отчёт по релизу» unless `task` is nil.
    public static func focus(_ phase: Focus, task: String? = "Отчёт по релизу", now: Date = Date()) -> FocusTimer {
        var t = FocusTimer()
        let start = now.addingTimeInterval(-(21 * 60 + 18))
        t.start(now: start, duration: 40 * 60, task: task.map { FocusTaskRef(id: "t1", title: $0) })
        switch phase {
        case .working:
            break
        case .paused:
            t.pause(now: now)
        case .onBreak:
            t.tick(now: start.addingTimeInterval(40 * 60), idleSeconds: 0)
            t.takeBreak(now: now.addingTimeInterval(-48))
        case .finished:
            t.tick(now: start.addingTimeInterval(40 * 60), idleSeconds: 0)
        case .breakOver:
            t.tick(now: start.addingTimeInterval(40 * 60), idleSeconds: 0)
            t.takeBreak(now: now.addingTimeInterval(-5 * 60))
            t.tick(now: now, idleSeconds: 0)
        }
        return t
    }

    /// «Фокус» in the tabs: the picker does nothing.
    public static func focusLauncher(running: FocusTimer? = nil) -> FocusLauncher {
        FocusLauncher(running: running, choices: [25, 30, 40, 50]) { _, _, _ in }
    }

    /// Sessions logged today (minutes), on the ordinary tasks' ids where given.
    public static func focusRecords(_ sessions: [(minutes: Double, task: String?)], now: Date = Date()) -> [FocusRecord] {
        sessions.enumerated().map { i, s in
            FocusRecord(id: "r\(i)", taskId: s.task, start: now.addingTimeInterval(-Double(sessions.count - i) * 1800),
                        worked: s.minutes * 60)
        }
    }

    /// «ушло»: past the estimate on «Отчёт по релизу» (40 + 30 of ~45), under it on the call,
    /// two hours on «1 ч+», some on a task without an estimate.
    public static func tasksFocus() -> TasksFocus {
        // The long tasks get hours too: the widest «ушло» beside long tags.
        var sessions: [(minutes: Double, task: String?)] = [(40, "t3"), (30, "t3"), (20, "t2"), (120, "t7"), (25, "t8"), (0.5, "t6")]
        for i in 0..<14 { sessions.append((Double(65 + i * 7), "l\(i)")) }
        let records = focusRecords(sessions)
        return TasksFocus(launcher: focusLauncher(), spent: FocusStats.spentByTask(records: records))
    }

    // MARK: Plan limits

    public enum Usage: String, CaseIterable, Sendable {
        /// Nothing yet: no session answered since install.
        case none
        /// What the header snapshots always showed.
        case header
        case normal
        case onlyWeek
        case fiveSpent
        case weekSpent
        /// Last reported two hours ago.
        case stale
    }

    public static func usage(_ sample: Usage) -> PlanUsageStore {
        let suite = "mely-fixtures-usage-\(sample.rawValue)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let store = PlanUsageStore(defaults: defaults)
        let now = Date().timeIntervalSince1970
        func window(_ percent: Double, _ resetIn: TimeInterval) -> [String: Any] {
            ["used_percentage": percent, "resets_at": now + resetIn]
        }
        let hours = 3600.0, days = 86400.0
        switch sample {
        case .none:
            break
        case .header:
            store.update(rateLimits: ["five_hour": window(56, 2 * hours + 840), "seven_day": window(86, 3 * days + 4 * hours)])
        case .normal:
            store.update(rateLimits: ["five_hour": window(42, 2 * hours + 14 * 60), "seven_day": window(86, 3 * days + 4 * hours)])
        case .onlyWeek:
            store.update(rateLimits: ["seven_day": window(70, 2 * days)])
        case .fiveSpent:
            store.update(rateLimits: ["five_hour": window(100, 80 * 60), "seven_day": window(70, 2 * days)])
        case .weekSpent:
            store.update(rateLimits: ["five_hour": window(10, 4 * hours), "seven_day": window(100, 2 * days + 5 * hours)])
        case .stale:
            store.update(rateLimits: ["five_hour": window(64, 3 * hours), "seven_day": window(91, 5 * days)],
                         now: Date().addingTimeInterval(-2 * hours))
        }
        return store
    }

    // MARK: Sessions

    public static func origin(_ id: String, _ cwd: String, host: String = "com.jetbrains.WebStorm") -> HookOrigin {
        HookOrigin(["session_id": id, "cwd": cwd, "host_bundle_id": host])
    }

    /// A Codex CLI session in Terminal.
    public static func codexOrigin(_ id: String, _ cwd: String) -> HookOrigin {
        HookOrigin(["session_id": id, "cwd": cwd, "host_bundle_id": "com.apple.Terminal", HookWire.agentKey: "codex"])
    }

    // MARK: Agents

    /// Claude Code and Codex as the app has them: which are on, the pin, the tab's choice.
    public static func agents(_ enabled: [Agent] = [.claude, .codex], pinned: Agent? = nil, selected: Agent? = nil,
                              claude: Usage = .normal, codex: Bool = true) -> AgentsModel {
        let suite = "mely-fixtures-agents"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let model = AgentsModel(usage: [.claude: usage(claude), .codex: codexUsage(codex)], defaults: defaults) { enabled.contains($0) }
        model.pinned = pinned
        model.selected = selected
        return model
    }

    /// Codex's limits as its app server reports them, or none (signed out).
    public static func codexUsage(_ hasData: Bool = true) -> PlanUsageStore {
        let suite = "mely-fixtures-usage-codex"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let store = PlanUsageStore(agent: .codex, defaults: defaults)
        if hasData {
            let now = Date()
            store.set(PlanUsage(fiveHour: PlanWindow(usedPercent: 23, resetsAt: now.addingTimeInterval(3 * 3600 + 20 * 60)),
                                sevenDay: PlanWindow(usedPercent: 61, resetsAt: now.addingTimeInterval(4 * 86400)),
                                updatedAt: now, plan: "plus", resetCredits: 1))
        } else {
            store.problem = "Нет данных: войди в Codex через ChatGPT"
        }
        return store
    }

    /// Two Claude Code sessions and one of Codex; Codex's asks with `codexWaits`.
    public static func agentSessions(claude: Int = 2, codex: Int = 1) -> SessionStore {
        let store = sessions(claude)
        for name in ["api", "infra"].prefix(codex) {
            store.apply(.toolStarted(tool: "apply_patch", input: JSONObject(["input": "*** Begin Patch\n*** Update File: src/\(name).rs\n"])),
                        origin: codexOrigin("x-\(name)", "/w/\(name)"))
        }
        return store
    }

    /// A Codex session waiting for an approval, in `store`.
    public static func codexWaits(_ store: SessionStore) -> ApprovalQueue {
        let queue = ApprovalQueue()
        let event: HookEvent = .permissionRequest(tool: "shell", input: JSONObject(["command": ["bash", "-lc", "cargo test"]]),
                                                  suggestions: JSONObject([:]))
        queue.enqueue(event, session: store.apply(event, origin: codexOrigin("x-api", "/w/api"))!, responder: SampleResponder.make())
        return queue
    }

    /// `count` sessions working on files.
    public static func sessions(_ count: Int) -> SessionStore {
        let store = SessionStore()
        let names = ["shop", "admin", "api", "docs", "mobile", "billing", "infra"]
        for name in names.prefix(count) {
            store.apply(.toolStarted(tool: "Edit", input: JSONObject(["file_path": "/w/\(name)/index.ts"])),
                        origin: origin(name, "/w/\(name)"))
        }
        return store
    }

    /// A session waiting for an approval.
    public static func waitingSessions() -> SessionStore {
        let store = SessionStore()
        store.apply(.permissionRequest(tool: "Bash", input: JSONObject(["command": "npm test"]), suggestions: JSONObject([:])),
                    origin: origin("a", "/w/shop"))
        return store
    }

    /// Long names and texts everywhere: nothing may push the layout (task 7.10).
    public static func longSessions() -> SessionStore {
        let store = SessionStore()
        let long = origin("a", "/w/очень-длинное-название-проекта-для-проверки-вёрстки-челки")
        store.apply(.userPrompt("x"), origin: long)
        store.apply(.toolStarted(tool: "Bash", input: JSONObject(["command": "npm run build && npm run test -- --coverage --reporter=verbose --runInBand --detectOpenHandles"])), origin: long)
        let other = HookOrigin(["session_id": "b", "cwd": "/w/api", "term_program": "iTerm.app"])
        store.apply(.stop(lastMessage: "Готово: эндпоинт /orders теперь возвращает пагинацию, фильтры по статусу и дате, а ещё я переписал все тесты на новый формат и обновил документацию в README."), origin: other)
        return store
    }

    /// Claude ended its turn with a question (rested since), next to a working session.
    public static func replySessions(long: Bool = false) -> SessionStore {
        let store = SessionStore()
        let shop = origin("a", "/w/shop")
        store.apply(.userPrompt("какой формат даты взять для API заказов?"), origin: shop)
        let tail = long ? String(repeating: "\n\nЕщё одна деталь про часовые пояса, миграцию старых записей и обратную совместимость клиентов.", count: 6) : ""
        store.apply(.stop(lastMessage: "Нашёл два места, где даты форматируются по-разному. Есть два варианта:\n1. **ISO 8601** везде — проще для клиентов\n2. Локальный формат — как сейчас в админке" + tail + "\n\nКакой выбрать?"),
                    origin: shop)
        store.settle("a")
        store.apply(.toolStarted(tool: "Edit", input: JSONObject(["file_path": "/w/api/orders.ts"])), origin: origin("b", "/w/api"))
        return store
    }

    public static func sessionsPage(_ store: SessionStore, usage: PlanUsageStore? = nil, agents: AgentsModel? = nil,
                                    queue: ApprovalQueue = ApprovalQueue(), expanded: String? = nil) -> some View {
        Group {
            if let expanded, let session = store.session(expanded) {
                // An unfolded answer: the row as the list shows it, opened.
                VStack(spacing: 6) {
                    SessionRow(session: session, expanded: true) {}
                    ForEach(store.sessions.filter { $0.id != expanded }) { SessionRow(session: $0) {} }
                }
                .layoutProbe("sessions.list", inside: "content", scrolls: true)
                .frame(maxHeight: .infinity, alignment: .top)
            } else {
                ClaudeOverview(store: store, queue: queue, usage: usage, agents: agents, tabs: IslandTabs(),
                               open: { _ in }, decide: { _, _ in }, answerInTerminal: { _ in })
            }
        }
    }

    /// A WebStorm session asking, with a second request queued behind it.
    public static func requestPage(question: Bool, scrolledToEnd: Bool = false, agent: Agent = .claude,
                                   agents: AgentsModel? = nil) -> some View {
        let store = SessionStore()
        let queue = ApprovalQueue()
        let ws = agent == .codex ? codexOrigin("a", "/w/shop") : origin("a", "/w/shop")
        let event: HookEvent = question
            ? .question(input: JSONObject(["questions": [
                ["question": "Какую библиотеку валидации взять?", "header": "Библиотека", "multiSelect": false,
                 "options": [["label": "zod", "description": "Типы выводятся из схем"],
                             ["label": "yup", "description": "Уже есть в admin"]]],
                ["question": "Что покрыть тестами?", "header": "Тесты", "multiSelect": true,
                 "options": [["label": "Корзину"], ["label": "Оплату"], ["label": "Доставку"]]],
            ]]))
            : .permissionRequest(tool: "Bash", input: JSONObject(["command": "npm run build && npm run test -- --coverage"]),
                                 suggestions: JSONObject(["items": [["type": "addRules"]]]))
        queue.enqueue(event, session: store.apply(event, origin: ws)!, responder: SampleResponder.make())
        let admin = HookOrigin(["session_id": "b", "cwd": "/w/admin", "term_program": "iTerm.app"])
        let second: HookEvent = .permissionRequest(tool: "Edit", input: JSONObject(["file_path": "/w/admin/app.ts"]),
                                                   suggestions: JSONObject([:]))
        queue.enqueue(second, session: store.apply(second, origin: admin)!, responder: SampleResponder.make())
        return Group {
            if scrolledToEnd, let current = queue.current {
                // The card as the island shows it, its list scrolled down to the own answer.
                RequestCard(request: current, position: 1, total: queue.requests.count, scrolledToEnd: true,
                            decide: { _ in }, answerInTerminal: {})
            } else {
                ClaudeOverview(store: store, queue: queue, agents: agents, open: { _ in }, decide: { _, _ in }, answerInTerminal: { _ in })
            }
        }
    }

    // MARK: The chat

    public static func chatPreferences() -> ChatPreferences {
        let defaults = UserDefaults(suiteName: "mely-fixtures-chat")!
        defaults.removePersistentDomain(forName: "mely-fixtures-chat")
        let preferences = ChatPreferences(defaults: defaults)
        preferences.claudeFound = true
        return preferences
    }

    public static func conversation(_ transport: ChatTransport = SampleChatTransport(), hasKey: Bool = true) -> ChatConversation {
        ChatConversation(transport: transport, apiKey: { hasKey ? "k" : nil }, model: { .opus })
    }

    /// Sends and lets the answer arrive.
    public static func ask(_ conversation: ChatConversation, _ text: String) async {
        conversation.send(text)
        try? await Task.sleep(for: .milliseconds(150))
    }

    public static func chatPage(_ conversation: ChatConversation, openInClaude: Bool = false) -> some View {
        let tabs = IslandTabs()
        tabs.selected = .chat
        return ClaudeOverview(store: SessionStore(), queue: ApprovalQueue(), tabs: tabs,
                              chat: AnyView(ChatView(conversation: conversation, preferences: chatPreferences(), tabs: tabs,
                                                     openSettings: {}, openInClaude: openInClaude ? {} : nil)),
                              open: { _ in }, decide: { _, _ in }, answerInTerminal: { _ in })
    }

    /// A long answer with every Markdown block.
    public static let longAnswer = """
        ## Почему копейки не сходятся

        Скидка считается **до** округления, а цены позиций — после. На корзине из десяти позиций набегает до пяти копеек.

        1. Округлять цену позиции в `CartItem.total`
        2. Скидку применять к сумме корзины, а не к каждой позиции
        3. Итог округлять один раз, в самом конце

        ```ts
        const total = round(items.reduce((s, i) => s + i.total, 0) * (1 - discount))
        ```

        > Банковское округление здесь не нужно: чеки печатаются с обычным.

        - Проверить на корзине из одной позиции
        - Проверить на корзине со скидкой 100%
        - Проверить возврат части позиций

        Если хотите, могу написать тесты на все три случая и прогнать их на текущих данных корзины.
        """

    // MARK: Calendar, messages, music

    public static func agenda(_ events: Int, long: Bool = false) -> Agenda {
        let now = Date()
        let telemost = MeetingLink(service: .telemost, url: URL(string: "https://telemost.yandex.ru/j/5512")!)
        let titles = ["Стендап", "Синк по корзине", "Интервью фронтенд", "Обед", "Ревью дизайна", "Планирование",
                      "Созвон с партнёрами", "Демо", "Ретро", "1:1", "Разбор инцидента", "Кофе"]
        var today: [CalendarEvent] = [CalendarEvent(id: "d", title: long ? "Дежурство по релизу и разбор всех входящих обращений поддержки за неделю" : "Дежурство по релизу",
                                                    start: now.addingTimeInterval(-600 * 60), end: now.addingTimeInterval(800 * 60),
                                                    isAllDay: true, location: nil, meeting: nil)]
        for i in 0..<events {
            let title = titles[i % titles.count] + (long ? " — очень длинное название встречи, которое не помещается в строку" : "")
            today.append(CalendarEvent(id: "e\(i)", title: title, start: now.addingTimeInterval(Double(i * 50 - 60) * 60),
                                       end: now.addingTimeInterval(Double(i * 50 - 15) * 60), isAllDay: false,
                                       location: i % 3 == 1 ? (long ? "Переговорная «Большая» на седьмом этаже, корпус Б" : "Кафе") : nil,
                                       meeting: i % 3 == 0 ? telemost : nil))
        }
        return Agenda(today: events == 0 ? [] : today, tomorrow: [])
    }

    /// Meetings with a link in 12 and 20 minutes under long dotted names: a known service
    /// and a site Mely does not know.
    public static func soonMeeting() -> Agenda {
        let now = Date()
        let telemost = MeetingLink(service: .telemost, url: URL(string: "https://telemost.yandex.ru/j/5512")!)
        let jitsi = MeetingLink(service: .other, url: URL(string: "https://meet.jit.si/payments-sync")!)
        return Agenda(today: [CalendarEvent(id: "soon", title: "Shared.Пополнение баланса — синк команды платежей и разбор инцидентов",
                                            start: now.addingTimeInterval(12 * 60 + 20), end: now.addingTimeInterval(57 * 60),
                                            isAllDay: false, meeting: telemost),
                              CalendarEvent(id: "link", title: "Shared.Списания — ретро команды платежей за квартал",
                                            start: now.addingTimeInterval(20 * 60 + 20), end: now.addingTimeInterval(65 * 60),
                                            isAllDay: false, meeting: jitsi)],
                      tomorrow: [])
    }

    // MARK: Tasks

    public enum TaskSample: String, CaseIterable, Sendable {
        /// Overdue, timed and untimed today, one done.
        case ordinary
        /// Long titles, many tags, every group.
        case long
        /// Forty tasks over every group and list, most without an estimate; several done.
        case crowded
        case empty
    }

    public static let taskLists = [TaskList(id: "work", title: "Работа"), TaskList(id: "home", title: "Дом"),
                                   TaskList(id: "long", title: "Очень длинное название списка напоминаний семьи")]

    public static func tasks(_ sample: TaskSample, now: Date = Date()) -> [TaskItem] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        func day(_ d: Int) -> TaskDue { .day(of: cal.date(byAdding: .day, value: d, to: today)!, calendar: cal) }
        func at(_ h: Int, _ m: Int = 0, day d: Int = 0) -> TaskDue {
            .time(cal.date(bySettingHour: h, minute: m, second: 0, of: cal.date(byAdding: .day, value: d, to: today)!)!)
        }
        func task(_ id: String, _ title: String, _ due: TaskDue?, _ p: TaskPriority = .none, tags: [String] = [],
                  estimate: TaskEstimate? = nil, list: String = "work", done: Bool = false) -> TaskItem {
            TaskItem(id: id, title: title, due: due, priority: p, marks: TaskMarks(tags: tags, estimate: estimate), listId: list,
                     listTitle: taskLists.first { $0.id == list }!.title, completedAt: done ? now.addingTimeInterval(-1800) : nil)
        }
        switch sample {
        case .empty:
            return []
        case .ordinary:
            return [
                task("t1", "Оплатить интернет", day(-2), list: "home"),
                task("t2", "Созвон с бухгалтером", at(15), .high, tags: ["финансы"], estimate: .m30),
                task("t3", "Отчёт по релизу", day(0), .medium, tags: ["работа"], estimate: .m45),
                task("t4", "Купить корм", day(0), list: "home"),
                task("t5", "Ответить на ревью", day(0), tags: ["работа"], estimate: .m15, done: true),
                task("t6", "Записаться к стоматологу", day(1), list: "home"),
                task("t7", "Переезд на новый сервер", day(3), tags: ["работа"], estimate: .overHour),
                task("t8", "Прочитать статью про EventKit", nil, .low),
            ]
        case .crowded:
            let lists = ["work", "home", "long"]
            return (0..<40).map { i in
                task("c\(i)", "Дело номер \(i + 1)", i % 5 == 0 ? day(-(i % 3) - 1) : i % 5 == 4 ? nil : i % 2 == 0 ? at(8 + i % 12, 15, day: i % 8) : day(i % 8),
                     TaskPriority(rawValue: i % 4)!, tags: i % 3 == 0 ? ["дом"] : [],
                     estimate: i % 4 == 0 ? .overHour : i % 7 == 0 ? .m45 : nil, list: lists[i % 3], done: i % 9 == 0)
            }
        case .long:
            let long = " — очень длинное название задачи, которое точно не помещается в одну строку челки"
            return (0..<14).map { i in
                task("l\(i)", "Задача \(i + 1)" + long, i % 4 == 0 ? day(-1) : i % 4 == 1 ? at(9 + i, 30) : i % 4 == 2 ? day(i) : nil,
                     TaskPriority(rawValue: i % 4)!, tags: ["работа", "релиз", "очень-длинный-тег-\(i)"],
                     estimate: TaskEstimate.allCases[i % 5], list: i % 2 == 0 ? "work" : "long", done: i % 5 == 0)
            }
        }
    }

    /// The "Задачи" tab with a filter, an open task or something typed in «+ Задача».
    public static func tasksPage(_ items: [TaskItem], period: TaskFilter.Period = .today, listId: String? = nil, tag: String? = nil,
                                 openTask: String? = nil, typed: String? = nil, chosenList: String? = nil,
                                 hasLoaded: Bool = true, showsDone: Bool = false, deleted: String? = nil,
                                 focus: TasksFocus? = nil) -> some View {
        let tabs = IslandTabs()
        tabs.selected = .tasks
        tabs.openTask = openTask
        let settings = TaskSettings(defaults: UserDefaults(suiteName: "dev.mely.fixtures.tasks") ?? .standard)
        settings.filter = TaskFilter(period: period, listId: listId, tag: tag)
        var draft = QuickTaskDraft()
        if let typed { draft.setText(typed) }
        if let chosenList { draft.setList(chosenList) }
        return ClaudeOverview(store: SessionStore(), queue: ApprovalQueue(), tabs: tabs,
                              tasks: AnyView(TasksView(items: items, lists: taskLists, hasLoaded: hasLoaded, settings: settings,
                                                       tabs: tabs, draft: draft, showsDone: showsDone, deleted: deleted,
                                                       focus: focus, actions: TasksActions())),
                              open: { _ in }, decide: { _, _ in }, answerInTerminal: { _ in })
    }

    /// 10:30 on a working day: calls at 11:00 and 13:00, a task at 12:00 between them,
    /// one at 15:30, one done at 9:00, one overdue, two without a time.
    public static func mixedDay() -> (now: Date, agenda: Agenda, tasks: [TaskItem]) {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        func at(_ h: Int, _ m: Int = 0) -> Date { cal.date(bySettingHour: h, minute: m, second: 0, of: today)! }
        let telemost = MeetingLink(service: .telemost, url: URL(string: "https://telemost.yandex.ru/j/5512")!)
        let agenda = Agenda(today: [
            CalendarEvent(id: "m1", title: "Созвон с командой", start: at(11), end: at(11, 45), isAllDay: false, location: nil,
                          meeting: telemost),
            CalendarEvent(id: "m2", title: "Демо заказчику", start: at(13), end: at(14), isAllDay: false, location: nil, meeting: telemost),
        ], tomorrow: [])
        func task(_ id: String, _ title: String, _ due: TaskDue?, _ p: TaskPriority = .none, estimate: TaskEstimate? = nil,
                  done: Date? = nil) -> TaskItem {
            TaskItem(id: id, title: title, due: due, priority: p, marks: TaskMarks(estimate: estimate), listId: "work",
                     listTitle: "Работа", completedAt: done)
        }
        let tasks = [
            task("x1", "Подготовить отчёт к демо", .time(at(12)), .high, estimate: .m45),
            task("x2", "Позвонить в банк", .time(at(15, 30)), estimate: .m15),
            task("x3", "Зарядка", .time(at(9)), done: at(9, 20)),
            task("x4", "Оплатить интернет", .day(of: cal.date(byAdding: .day, value: -2, to: today)!)),
            task("x5", "Купить корм", .day(of: today)),
            task("x6", "Ответить на письмо юристу", .day(of: today), .medium, estimate: .m30),
        ]
        return (at(10, 30), agenda, tasks)
    }

    /// «Что нового в Mely 1.6» over the sessions page.
    public static func whatsNewPage(withNotes: Bool = true) -> some View {
        ClaudeOverview(store: sessions(2), queue: ApprovalQueue(), tabs: IslandTabs(),
                       whatsNew: AnyView(WhatsNewView(card: .current, tryIt: {}, done: {}, more: withNotes ? {} : nil)),
                       open: { _ in }, decide: { _, _ in }, answerInTerminal: { _ in })
    }

    public static func agendaPage(_ agenda: Agenda?, isOn: Bool = true, tasks: [TaskItem]? = nil,
                                  focus: [FocusRecord]? = nil, now: Date? = nil) -> some View {
        let tabs = IslandTabs()
        tabs.selected = .today
        let today = tasks.map { TodayTasks(items: $0, toggle: { _, _ in }, open: { _ in }) }
        return ClaudeOverview(store: SessionStore(), queue: ApprovalQueue(), tabs: tabs,
                              today: AnyView(AgendaView(agenda: agenda, isOn: isOn, tasks: today,
                                                        focus: focus.map { TodayFocus(launcher: focusLauncher(), records: $0) },
                                                        now: now) { _ in }),
                              open: { _ in }, decide: { _, _ in }, answerInTerminal: { _ in })
    }

    public static func messages(_ count: Int, long: Bool = false, calendar: Bool = false) -> NotificationInbox {
        let messages = NotificationInbox()
        let now = Date()
        let sample: [(String, String, String)] = [
            ("com.google.Chrome", "Новый заказ", "shop.ru — Заказ №42 оплачен"),
            ("com.anthropic.claudefordesktop", "Claude", "Готов план миграции на Swift 6: три шага…"),
            ("ru.keepcoder.Telegram", "Аня Смирнова", "Созвон переносим на 15:30"),
        ]
        for i in 0..<count {
            let s = sample[i % sample.count]
            let text = long ? s.2 + " — и ещё очень длинный текст сообщения, который не поместится ни в одну, ни в две строки строки уведомления" : s.2
            let title = long ? s.1 + " · рабочий чат команды корзины и оплаты" : s.1
            let n = MirroredNotification(id: Int64(i), bundleId: s.0, title: title, subtitle: nil, body: text,
                                         deliveredAt: now.addingTimeInterval(-Double(count - i) * 300))
            messages.add(n, appName: s.1, title: title, text: text)
        }
        if calendar {
            messages.addCalendar(eventId: "new", symbol: "calendar.badge.plus", title: "Новое событие · 16:00",
                                 text: long ? "Shared.Пополнение баланса — синк команды платежей и разбор инцидентов" : "Ревью дизайна",
                                 ends: now.addingTimeInterval(7200), date: now.addingTimeInterval(-120))
            messages.addCalendar(eventId: "cancelled", symbol: "calendar.badge.minus", title: "Отменено: 17:00",
                                 text: long ? "Ретро команды платежей за квартал с разбором всех инцидентов и планов" : "Ретро",
                                 ends: now.addingTimeInterval(9000), date: now.addingTimeInterval(-60))
            messages.addCalendar(eventId: "moved", symbol: "calendar.badge.clock", title: "Перенесено: 14:00 → 15:30",
                                 text: long ? "Груминг бэклога команды корзины, оплаты и доставки на следующий спринт" : "Груминг",
                                 ends: now.addingTimeInterval(7200), date: now.addingTimeInterval(-30))
        }
        return messages
    }

    public static func messagesPage(_ messages: NotificationInbox, hovered: String? = nil) -> some View {
        let tabs = IslandTabs()
        tabs.selected = .notifications
        return ClaudeOverview(store: SessionStore(), queue: ApprovalQueue(), tabs: tabs,
                              notifications: AnyView(NotificationsView(inbox: messages, hovered: hovered) { _ in }),
                              open: { _ in }, decide: { _, _ in }, answerInTerminal: { _ in })
    }

    /// A generated cover: a gradient of `size`.
    public static func cover(_ size: NSSize, _ colors: [NSColor] = [.systemPurple, .systemOrange]) -> Data? {
        let image = NSImage(size: size, flipped: false) { rect in
            NSGradient(colors: colors)?.draw(in: rect, angle: 45)
            return true
        }
        return image.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }
    }

    public enum Music: String, CaseIterable, Sendable {
        case nothing, track, video, noArtwork
    }

    public static func music(_ sample: Music) -> NowPlayingModel {
        let model = NowPlayingModel()
        switch sample {
        case .nothing:
            break
        case .track:
            model.update(NowPlaying(bundleId: "ru.yandex.desktop.music", parentBundleId: nil, title: "Тёплый вечер",
                                    artist: "Лампа и кот", album: nil, duration: 158, elapsed: 62, timestamp: Date(),
                                    isPlaying: true, rate: 1, artwork: cover(NSSize(width: 200, height: 200)), prohibitsSkip: false))
        case .video:
            model.update(NowPlaying(bundleId: "com.google.Chrome", parentBundleId: nil,
                                    title: "Как устроены часы: полный разбор механизма за 40 минут — от анкера до турбийона",
                                    artist: nil, album: nil, duration: nil, elapsed: 600, timestamp: Date(), isPlaying: true,
                                    rate: 1, artwork: cover(NSSize(width: 480, height: 270), [.systemTeal, .systemIndigo]),
                                    prohibitsSkip: true))
        case .noArtwork:
            model.update(NowPlaying(bundleId: "com.apple.Music", parentBundleId: nil,
                                    title: "Очень длинное название трека из сборника лучших песен за все годы, ремастеринг",
                                    artist: "Оркестр, хор и солисты Большого театра под управлением дирижёра",
                                    album: nil, duration: 3725, elapsed: 3600, timestamp: Date(), isPlaying: false, rate: 0,
                                    artwork: nil, prohibitsSkip: false))
        }
        return model
    }

    /// Previews from the browser silenced, as after a click on its bell.
    public static func peeks() -> NowPlayingPeeks {
        let suite = "mely-fixtures-peeks"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let peeks = NowPlayingPeeks(defaults: defaults)
        peeks.setMuted("com.google.Chrome", true)
        peeks.setMuted("ru.yandex.desktop.music", false)
        return peeks
    }

    public static func musicPage(_ model: NowPlayingModel) -> some View {
        let tabs = IslandTabs()
        tabs.selected = .music
        return ClaudeOverview(store: SessionStore(), queue: ApprovalQueue(), tabs: tabs,
                              music: AnyView(MiniPlayerView(model: model, peeks: peeks(), send: { _ in }, seek: { _ in }, openSource: { _ in })),
                              open: { _ in }, decide: { _, _ in }, answerInTerminal: { _ in })
    }
}

/// A responder nobody listens to, for cards in snapshots.
public enum SampleResponder {
    public static func make() -> HookResponder {
        var fds: [Int32] = [0, 0]
        socketpair(AF_UNIX, SOCK_STREAM, 0, &fds)
        return HookResponder(fd: fds[0])
    }
}

/// Answers every question with the same Markdown, as a stream would.
public struct SampleChatTransport: ChatTransport {
    public static let answer = """
        Скорее всего, скидка считается **до** округления. Поправить можно так:

        1. Округлять цену позиции в `CartItem.total`
        2. Скидку применять к сумме корзины

        ```ts
        const total = round(items.reduce((s, i) => s + i.total, 0) * (1 - discount))
        ```
        """

    public init() {}

    public func stream(apiKey: String, model: ChatModel, history: [ChatTurn]) -> AsyncThrowingStream<SSEEvent, Error> {
        FixtureChatTransport(answer: Self.answer).stream(apiKey: apiKey, model: model, history: history)
    }
}

/// A chat answer under the test's control: done at once, held open (streaming) until
/// `finish()`, or failed.
public final class FixtureChatTransport: ChatTransport, @unchecked Sendable {
    public enum Ending: Sendable {
        case done
        case held
        case failed(String)
    }

    let answer: String
    let ending: Ending
    private let gate = AsyncStream<Void>.makeStream()

    public init(answer: String, ending: Ending = .done) {
        self.answer = answer
        self.ending = ending
    }

    /// Ends a held answer.
    public func finish() {
        gate.continuation.yield()
        gate.continuation.finish()
    }

    public func stream(apiKey: String, model: ChatModel, history: [ChatTurn]) -> AsyncThrowingStream<SSEEvent, Error> {
        func event(_ obj: [String: Any]) -> SSEEvent {
            SSEEvent(event: obj["type"] as? String ?? "",
                     data: String(decoding: try! JSONSerialization.data(withJSONObject: obj), as: UTF8.self))
        }
        let answer = answer, ending = ending, gate = gate.stream
        return AsyncThrowingStream { c in
            let task = Task {
                c.yield(event(["type": "content_block_start", "index": 0, "content_block": ["type": "text", "text": answer]]))
                switch ending {
                case .done:
                    break
                case .held:
                    for await _ in gate { break }
                case .failed(let message):
                    c.finish(throwing: NSError(domain: "fixtures", code: 1, userInfo: [NSLocalizedDescriptionKey: message]))
                    return
                }
                c.yield(event(["type": "message_delta", "delta": ["stop_reason": "end_turn"]]))
                c.yield(event(["type": "message_stop"]))
                c.finish()
            }
            c.onTermination = { _ in task.cancel() }
        }
    }
}
