import SwiftUI
import AppKit
import NudgeCore

/// What the command panel can do. Wired by the app delegate to existing Kiki actions.
struct CommandPanelActions {
    /// The question, and whether "See screen" was on.
    var ask: (String, Bool) -> Void = { _, _ in }
    var reply = ReplyActions()
    var pickChoice: (Int) -> Void = { _ in }
    var answerOffer: (Bool) -> Void = { _ in }
    var openSource: (WebSource) -> Void = { _ in }
    var openScreenSettings: () -> Void = {}
    var startVoice: () -> Void = {}
    var openPlan: () -> Void = {}
    var openSettings: () -> Void = {}
    var performMedia: (MediaCommand) -> Void = { _ in }
    var startTimer: (Int) -> Void = { _ in }
    var toggleTimer: () -> Void = {}
    var stopTimer: () -> Void = {}
    var copySaved: (SavedItem) -> Void = { _ in }
    var deleteSaved: (SavedItem) -> Void = { _ in }
    var nowPlaying: () -> NowPlaying? = { nil }
    var timer: () -> FocusTimerState? = { nil }
    var saved: () -> [SavedItem] = { [] }
    var isPro: () -> Bool = { false }
    var chatsLeft: () -> String? = { nil }
    /// Past chats kept on this Mac, oldest first.
    var history: () -> [ChatLog.Entry] = { [] }
    var clearHistory: () -> Void = {}
    var dropFiles: ([URL]) -> Void = { _ in }
    var openFile: (String) -> Void = { _ in }
    var revealFile: (String) -> Void = { _ in }
    var removeFile: (String) -> Void = { _ in }
    var clearShelf: () -> Void = {}
}

/// Black command panel that grows out of the notch. Tabs, search, tiles, keyboard hints.
struct CommandPanelView: View {
    @ObservedObject var model: IslandViewModel
    var actions: CommandPanelActions
    var topInset: CGFloat
    @FocusState private var searchFocused: Bool
    @LocalState private var query = ""
    @LocalState private var askDraft = ""
    @LocalState private var selected = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The narrow card beside a screen edge has room for one column.
    private var columns: Int { model.style.isSide ? 1 : CommandTile.columns }

    var body: some View {
        VStack(spacing: 10) {
            tabs
            bodyForTab
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            HStack {
                Spacer(minLength: 0)
                Text(CommandPanelKeys.hints(for: model.panelTab))
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.38))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, topInset + 8)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear { searchFocused = true }
        .onChange(of: query) { _, _ in selected = 0 }
        .onChange(of: model.panelTab) { _, _ in
            query = ""; selected = 0
            DispatchQueue.main.async { searchFocused = true }
        }
        .background { shortcuts }
        .onKeyPress(.escape) {
            model.collapse()
            return .handled
        }
        .onKeyPress(.leftArrow) {
            if searchFocused { return .ignored }
            moveSelection(-1); return .handled
        }
        .onKeyPress(.rightArrow) {
            if searchFocused { return .ignored }
            moveSelection(1); return .handled
        }
        .onKeyPress(.upArrow) { moveRow(-1) }
        .onKeyPress(.downArrow) { moveRow(1) }
        .onKeyPress(.return) {
            if searchFocused { return .ignored }
            runSelection(); return .handled
        }
        .onKeyPress(.space) { .ignored }
        .preferredColorScheme(.dark)
    }

    private var tabs: some View {
        HStack(spacing: 6) {
            ForEach(CommandPanelTab.allCases) { tab in
                let on = model.panelTab == tab
                Button {
                    withAnimation(IslandMotion.content(reduceMotion: reduceMotion)) { model.panelTab = tab }
                } label: {
                    HStack(spacing: 5) {
                        KikiIcon(symbol: tab.symbol, size: 14, weight: 2)
                        Text(tab.title).font(.system(size: 12, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(on ? Color.black : Color.white.opacity(0.78))
                    .padding(.horizontal, 11).padding(.vertical, 6)
                    .background(Capsule().fill(on ? Kiki.sun : Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private var bodyForTab: some View {
        switch model.panelTab {
        case .ask: askTab
        case .commands: commandsTab
        case .music: musicTab
        case .timer: timerTab
        case .saved: savedTab
        case .files: FileShelfView(model: model, actions: actions, query: $query, searchFocused: $searchFocused)
        }
    }

    private var askTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField(model.panelSeeScreen ? "Ask about your screen" : CommandPanelTab.ask.searchPrompt, text: $askDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                    .focused($searchFocused)
                    .onSubmit { sendAsk() }
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.08)))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.12)))
                if ScreenVision.isEnabled { eyeButton }
                micButton
            }
            if model.panelThinking {
                HStack(spacing: 9) {
                    if let symbol = model.panelSymbol {
                        KikiIcon(symbol: symbol, size: 15, weight: 2).foregroundStyle(.white)
                    }
                    ThinkingIndicator(tint: .white, size: 14)
                    Text(model.panelStatus).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.white.opacity(0.7))
                }
            } else if !model.panelChoices.isEmpty {
                Text(model.panelAnswer).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Color.white.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
                ScrollView(showsIndicators: false) { ChoiceList(choices: model.panelChoices, pick: actions.pickChoice) }
                    .frame(maxHeight: .infinity)
            } else if !model.panelAnswer.isEmpty {
                AnswerView(text: model.panelAnswer, large: false, showAll: true, reduceMotion: reduceMotion)
                    .frame(maxHeight: .infinity)
                if !model.panelSources.isEmpty { SourceLinks(sources: model.panelSources, open: actions.openSource) }
                if model.panelNeedsScreen { ScreenAccessPrompt(text: model.panelScreenNote, open: actions.openScreenSettings) }
                if model.panelOffer {
                    HStack(spacing: 8) {
                        PillButton(title: "Set reminder", symbol: "checkmark", prominent: true) { actions.answerOffer(true) }
                        PillButton(title: "No thanks", symbol: nil) { actions.answerOffer(false) }
                    }
                } else if model.panelIsAnswer {
                    HStack(spacing: 8) {
                        ReplyButtons(actions: actions.reply)
                        Spacer(minLength: 0)
                        if !actions.history().isEmpty {
                            PillButton(title: "History", symbol: "clock.arrow.circlepath") { model.panelAnswer = "" }
                                .help("Past chats with Kiki")
                        }
                    }
                } else if ServerRefusal.isLimit(model.panelAnswer), model.panelAnswer.contains("Upgrade to Pro") {
                    PillButton(title: "See Pro", symbol: "sparkles", prominent: true, action: actions.openPlan)
                }
            } else if !model.panelSeeScreen, !actions.history().isEmpty {
                ChatHistoryList(entries: actions.history(), openSource: actions.openSource, clear: actions.clearHistory)
                    .frame(maxHeight: .infinity)
            } else {
                Text(model.panelSeeScreen ? "Kiki takes one picture of the window you were in when you press Return. It isn't saved."
                     : ScreenVision.isEnabled ? "Ask about your screen or selected text, play a song, or save a note."
                     : "Ask about selected text, play a song, or save a note.")
                    .font(.system(size: 12.5)).foregroundStyle(Color.white.opacity(0.45))
            }
            if let left = actions.chatsLeft() {
                Text(left).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Color.white.opacity(0.32))
            }
        }
    }

    /// "See screen": off again after one question.
    private var eyeButton: some View {
        let on = model.panelSeeScreen
        return Button {
            model.panelSeeScreen.toggle()
            searchFocused = true
        } label: {
            KikiIcon(symbol: "eye", size: 19, weight: 2)
                .foregroundStyle(on ? Color.black : Color.white)
                .frame(width: 36, height: 36)
                .background(Circle().fill(on ? Color.white : Color.white.opacity(0.12)))
        }
        .buttonStyle(.plain)
        .help("See screen (\u{2303}\u{2325}S)")
        .accessibilityLabel("See screen")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder private var micButton: some View {
        if actions.isPro() {
            Button(action: actions.startVoice) {
                KikiIcon(symbol: "mic.fill", size: 18, weight: 2)
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Color.white.opacity(0.12)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Talk to Kiki")
        }
    }

    private var commandsTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(CommandPanelTab.commands.searchPrompt, text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white)
                .focused($searchFocused)
                .onSubmit { runSelection() }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.08)))
            let tiles = CommandTile.matching(query)
            if tiles.isEmpty {
                Text("No command called that. Try the Ask tab.")
                    .font(.system(size: 13)).foregroundStyle(Color.white.opacity(0.5)).padding(.top, 8)
            } else {
                // Scrolls only if a small panel can't hold every row: nothing is ever cut off.
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 6) {
                        ForEach(Array(tiles.enumerated()), id: \.element.id) { i, tile in
                            CommandRow(tile: tile, selected: i == selected)
                                .onHover { if $0 { selected = i } }
                                .onTapGesture { selected = i; run(tile) }
                        }
                    }
                }
                .scrollIndicators(.never)
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }

    private var musicTab: some View {
        Group {
            if let item = model.nowPlaying ?? actions.nowPlaying() {
                HStack(spacing: 14) {
                    artwork(item)
                        .id(item.trackKey)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                        Text(item.artist).font(.system(size: 12.5)).foregroundStyle(Color.white.opacity(0.55)).lineLimit(1)
                        HStack(spacing: 10) {
                            Button { actions.performMedia(.previous) } label: {
                                Image(systemName: "backward.fill")
                            }
                            .buttonStyle(IslandButtonStyle(diameter: 32))
                            .accessibilityLabel("Previous track")
                            Button {
                                actions.performMedia(item.isPlaying ? .pause : .play)
                            } label: {
                                Image(systemName: item.isPlaying ? "pause.fill" : "play.fill")
                            }
                            .buttonStyle(IslandButtonStyle(diameter: 36))
                            .accessibilityLabel(item.isPlaying ? "Pause" : "Play")
                            Button { actions.performMedia(.next) } label: {
                                Image(systemName: "forward.fill")
                            }
                            .buttonStyle(IslandButtonStyle(diameter: 32))
                            .accessibilityLabel("Next track")
                        }
                        .font(.system(size: 14)).foregroundStyle(.white).padding(.top, 6)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.07)))
            } else {
                Text("Nothing is playing. Start a song in Spotify or Music, or ask Kiki to play something.")
                    .font(.system(size: 13)).foregroundStyle(Color.white.opacity(0.5))
                    .padding(.top, 20)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func artwork(_ item: NowPlaying) -> some View {
        Group {
            if let url = item.artworkURL {
                AsyncImage(url: url) { img in
                    img.resizable().scaledToFill()
                } placeholder: {
                    Color.white.opacity(0.12)
                }
            } else {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(item.source.tint)
                    .overlay(Image(systemName: "music.note").foregroundStyle(.white))
            }
        }
        .frame(width: 72, height: 72)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var timerTab: some View {
        let running = model.focusTimer ?? actions.timer()
        // A running timer adds the clock, the bar and pause/stop. The idle spacing pushed the custom Start row
        // out through the bottom of the notch, so this stack stays tight enough to keep that row inside.
        return VStack(spacing: running == nil ? 14 : 10) {
            if let t = running {
                timerRunningCard(t)
            } else {
                timerIdleHeader
            }
            timerPresets(compact: running != nil)
            CustomTimerField(compact: running != nil) { actions.startTimer($0) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var timerIdleHeader: some View {
        VStack(spacing: 6) {
            Text("TIMER")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .tracking(1.4)
                .foregroundStyle(Color.white.opacity(0.42))
            Text("25:00")
                .font(.system(size: 44, weight: .medium, design: .rounded).monospacedDigit())
                .foregroundStyle(Color.white.opacity(0.92))
            Text("Choose a length to start")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.4))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
        .padding(.bottom, 2)
    }

    private func timerPresets(compact: Bool) -> some View {
        HStack(spacing: 10) {
            ForEach(CommandPanelKeys.timerPresets, id: \.self) { m in
                Button { actions.startTimer(m) } label: {
                    VStack(spacing: 1) {
                        Text("\(m)")
                            .font(.system(size: compact ? 15 : 17, weight: .semibold, design: .rounded))
                        Text("min")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.45))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: compact ? 42 : 52)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color.white.opacity(0.08))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.8)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Start \(m) minute timer")
            }
        }
    }

    private func timerRunningCard(_ t: FocusTimerState) -> some View {
        VStack(spacing: 6) {
            Text(t.isRunning ? t.title.uppercased() : "\(t.title.uppercased())  ·  PAUSED")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .tracking(1.3)
                .foregroundStyle(t.tint)
            TimelineView(.periodic(from: .now, by: t.isRunning ? 0.25 : 3600)) { ctx in
                VStack(spacing: 6) {
                    Text(FocusTimerState.clock(t.remaining(at: ctx.date)))
                        .font(.system(size: 34, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white)
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.12))
                            Capsule()
                                .fill(t.tint)
                                .frame(width: max(6, g.size.width * t.progress(at: ctx.date)))
                        }
                    }
                    .frame(height: 4)
                    .padding(.horizontal, 28)
                }
            }
            HStack(spacing: 16) {
                Button(action: actions.toggleTimer) {
                    Image(systemName: t.isRunning ? "pause.fill" : "play.fill")
                        .font(.system(size: 14, weight: .semibold))
                }
                .buttonStyle(IslandButtonStyle(diameter: 32))
                .accessibilityLabel(t.isRunning ? "Pause timer" : "Resume timer")
                Button(action: actions.stopTimer) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(IslandButtonStyle(diameter: 32))
                .accessibilityLabel("Stop timer")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var savedTab: some View {
        let items = SavedItems.matching(actions.saved(), query: query)
        return VStack(alignment: .leading, spacing: 8) {
            TextField(CommandPanelTab.saved.searchPrompt, text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white)
                .focused($searchFocused)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.08)))
            if items.isEmpty {
                Text("Nothing saved yet. Ask Kiki to save a note or a reminder.")
                    .font(.system(size: 13)).foregroundStyle(Color.white.opacity(0.5)).padding(.top, 8)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(items) { item in
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: item.kind == .reminder ? "bell.fill" : "note.text")
                                    .foregroundStyle(Kiki.sun).frame(width: 16)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title).font(.system(size: 13, weight: .medium)).foregroundStyle(.white).lineLimit(2)
                                    Text(item.kind == .reminder ? "Reminder" : "Note")
                                        .font(.system(size: 10.5)).foregroundStyle(Color.white.opacity(0.4))
                                }
                                Spacer()
                                Button { actions.copySaved(item) } label: { Image(systemName: "doc.on.doc") }
                                Button { actions.deleteSaved(item) } label: { Image(systemName: "trash") }
                            }
                            .font(.system(size: 11)).foregroundStyle(Color.white.opacity(0.7)).buttonStyle(.plain)
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.06)))
                        }
                    }
                }
                .scrollIndicators(.never)
            }
        }
    }

    private var shortcuts: some View {
        ZStack {
            Button("") { model.panelTab = model.panelTab.next(-1) }
                .keyboardShortcut("[", modifiers: [.command, .shift])
            Button("") { model.panelTab = model.panelTab.next(1) }
                .keyboardShortcut("]", modifiers: [.command, .shift])
        }
        .buttonStyle(.plain).opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
    }

    private func moveSelection(_ delta: Int) {
        let count = CommandTile.matching(query).count
        guard count > 0 else { return }
        selected = ((selected + delta) % count + count) % count
    }

    /// Up and down work from the search field too: a single line has no other use for them.
    private func moveRow(_ delta: Int) -> KeyPress.Result {
        guard model.panelTab == .commands else { return .ignored }
        moveSelection(delta * columns)
        return .handled
    }

    private func runSelection() {
        switch model.panelTab {
        case .ask: sendAsk()
        case .commands:
            let tiles = CommandTile.matching(query)
            guard tiles.indices.contains(selected) else { return }
            run(tiles[selected])
        default: break
        }
    }

    private func run(_ tile: CommandTile) {
        switch tile {
        case .settings: actions.openSettings()
        case .focusTimer:
            model.panelTab = .timer
        case .playMusic:
            model.panelTab = .music
        default:
            if let prompt = tile.askPrompt {
                model.panelTab = .ask
                askDraft = prompt
                searchFocused = true
            }
        }
    }

    private func sendAsk() {
        let text = askDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let seeScreen = model.panelSeeScreen
        guard !text.isEmpty || seeScreen else { return }
        model.panelSeeScreen = false
        actions.ask(text.isEmpty ? "What's on my screen? Help me with it." : text, seeScreen)
        askDraft = ""
    }
}

/// One command: a white line icon on a small glass tile, its name and what it does. No colour: the row you're on
/// is picked out by light alone.
private struct CommandRow: View {
    let tile: CommandTile
    let selected: Bool

    var body: some View {
        HStack(spacing: 11) {
            KikiIcon(symbol: tile.symbol, size: 16, weight: 1.6)
                .foregroundStyle(Color.white.opacity(selected ? 1 : 0.86))
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(LinearGradient(colors: [Color.white.opacity(selected ? 0.22 : 0.13), Color.white.opacity(selected ? 0.09 : 0.04)],
                                         startPoint: .top, endPoint: .bottom)))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [Color.white.opacity(selected ? 0.34 : 0.18), Color.white.opacity(0.04)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 0.75))
            VStack(alignment: .leading, spacing: 1) {
                Text(tile.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.95))
                Text(tile.hint)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.white.opacity(selected ? 0.60 : 0.40))
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if let s = tile.shortcut {
                Text(s).font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.white.opacity(0.45))
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.white.opacity(0.08)))
            }
        }
        .padding(.leading, 6).padding(.trailing, 9)
        .frame(height: 42)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(selected ? 0.09 : 0.035)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(Color.white.opacity(selected ? 0.24 : 0.06), lineWidth: 0.75))
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tile.title + ", " + tile.hint)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

private struct CustomTimerField: View {
    var compact = false
    var start: (Int) -> Void
    @LocalState private var minutes = "20"
    @LocalState private var problem: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.4))
                TextField("Custom minutes", text: $minutes)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onSubmit(submit)
                    .onChange(of: minutes) { _, _ in problem = nil }
                Button("Start", action: submit)
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 14)
                    .frame(height: 26)
                    .background(Capsule().fill(Color.white))
            }
            .padding(.horizontal, 12)
            .frame(height: compact ? 38 : 44)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.07)))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 0.8))
            // Never a silent no: say why the timer didn't start.
            if let problem {
                Text(problem).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Color.orange)
            }
        }
    }

    private func submit() {
        switch TimerInput.parse(minutes) {
        case .minutes(let n): problem = nil; start(n)
        case .outOfRange: problem = TimerInput.rangeHint
        case .invalid: problem = "Type minutes, like 20, 90 or 1h 30m."
        }
    }
}

/// Past chats on this Mac, newest first. A row opens to the whole answer.
private struct ChatHistoryList: View {
    let entries: [ChatLog.Entry]
    let openSource: (WebSource) -> Void
    let clear: () -> Void
    @LocalState private var open: String?
    @LocalState private var confirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Recent chats").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.white.opacity(0.5))
                Spacer()
                Button(confirming ? "Clear all chats?" : "Clear") {
                    if confirming { clear(); confirming = false } else { confirming = true }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(confirming ? Color.orange : Color.white.opacity(0.5))
                .help("Delete the chat history kept on this Mac")
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(entries.reversed()) { e in
                        let isOpen = open == e.id
                        VStack(alignment: .leading, spacing: 7) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(e.question).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white)
                                        .lineLimit(isOpen ? nil : 1)
                                    Spacer(minLength: 6)
                                    Text(e.at, format: .relative(presentation: .named)).font(.system(size: 10))
                                        .foregroundStyle(Color.white.opacity(0.35)).lineLimit(1).fixedSize()
                                }
                                Text(e.answer).font(.system(size: 12)).foregroundStyle(Color.white.opacity(0.72))
                                    .lineLimit(isOpen ? nil : 2)
                                    .fixedSize(horizontal: false, vertical: isOpen)
                                    .textSelection(.enabled)
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction { open = isOpen ? nil : e.id }
                            if isOpen, let sources = e.sources { SourceLinks(sources: sources, open: openSource) }
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(isOpen ? 0.09 : 0.05)))
                        .contentShape(Rectangle())
                        .onTapGesture { open = isOpen ? nil : e.id }
                    }
                }
            }
            .scrollIndicators(.automatic)
        }
    }
}
