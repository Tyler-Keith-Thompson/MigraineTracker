# Planted bugs for RiskQuestionModule; run with `just mutate RiskQuestionModule`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/RiskQuestionModule/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none.
#
# Not planted: the sorted keys of a question's user info (RiskQuestion.userInfo()). Unsorted JSON
# takes the order of a dictionary, which changes from one process to the next, so the mutant would
# be caught in some runs and not others; a question reads back the same either way.
#
# Not planted: RiskQuestionAnswerHandler, a protocol alone; MigraineRiskService's spec plants its
# conformer.
#
# RiskQuestionModule.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["RiskQuestionModuleTests"]

Q = "RiskQuestion.swift"
QA = "RiskQuestionAnswer.swift"
QC = "RiskQuestionCategory.swift"
QE = "RiskQuestion+EntryIdentifier.swift"
NU = "LocalNotification+UnsavedYes.swift"
NI = "PainKind.Category+NotificationIdentifier.swift"

MUTANTS = [
    # A question reads back from the notification it was asked in.
    Mutant("questionnotread", Q, "userInfo[Self.userInfoKey] as? String", "nil as String?"),
    # Only the two actions answer.
    Mutant("yesactionasno", QA, "answer = .yes", "answer = .no", mode="stmt"),
    Mutant("dismissalanswers", QA, "throw NotAnAnswer()", "answer = .no", mode="stmt"),
    Mutant("actionsforeground", QC, "UNNotificationAction(identifier: yesIdentifier, title: yesTitle, options: [])", "UNNotificationAction(identifier: yesIdentifier, title: yesTitle, options: [.foreground])"),
    # A Yes starts when it was asked within the hour, when it was answered after.
    Mutant("liveatanswer", QA, "answeredAt.timeIntervalSince(askedAt) <= Self.liveStartWindow ? askedAt : answeredAt", "answeredAt"),
    Mutant("livewindowstrict", QA, "answeredAt.timeIntervalSince(askedAt) <= Self.liveStartWindow ? askedAt : answeredAt", "answeredAt.timeIntervalSince(askedAt) < Self.liveStartWindow ? askedAt : answeredAt"),
    Mutant("livewindowalways", QA, "answeredAt.timeIntervalSince(askedAt) <= Self.liveStartWindow ? askedAt : answeredAt", "askedAt"),
    # The duplicate window first: the live window's mutant writes "2 * 60 * 60" into the file.
    Mutant("duplicatewindowlonger", QA, "2 * 60 * 60", "3 * 60 * 60"),
    Mutant("livewindowlonger", QA, "60 * 60", "2 * 60 * 60", nth=0),
    # Each question names its entry.
    Mutant("identifierwithoutkind", QE, "name.append(Data(kind.notificationIdentifier.utf8))", "", mode="stmt"),
    Mutant("identifiermomentsalike", QE, "\"|overnight|\"", "\"|now|\""),
    Mutant(
        "identifierwithoutaskedat", QE,
        "withUnsafeBytes(of: askedAt.timeIntervalSinceReferenceDate.bitPattern.bigEndian) { name.append(contentsOf: $0) }",
        "",
        mode="stmt",
    ),
    Mutant("identifiernoversion", QE, "(bytes[6] & 0x0F) | 0x50", "bytes[6]"),
    Mutant("identifiernovariant", QE, "(bytes[8] & 0x3F) | 0x80", "bytes[8]"),
    # Each kind's notifications have an identifier of their own, two spellings of one kind the same.
    Mutant("headacheasmigraine", NI, "\"highHeadacheRisk\"", "\"highMigraineRisk\""),
    Mutant("otheridentifiercased", NI, "name.folded", "name.description"),
    Mutant("otheridentifierlowercased", NI, "name.folded", "name.description.lowercased().filter { !$0.isWhitespace }"),
    # A Yes that wasn't saved: which kind, under an identifier no question has, and where to log it.
    Mutant("unsavedreplacesquestion", NU, "\"unsavedYes:\"", "\"riskQuestion:\""),
    Mutant("unsavedidentifieranykind", NU, "question.kind.notificationIdentifier", "PainKind.migraine.category.notificationIdentifier"),
    Mutant("unsavedasmigraine", NU, "question.kind.kind.name", "PainKind.migraine.name"),
    Mutant("unsavedwatchasiphone", NU, "\"Headfront on your iPhone\"", "\"Headfront\""),
    Mutant("unsavednightasnow", NU, "\"Open \\(app) and add it in History.\"", "\"Open \\(app).\""),
    Mutant("unsavednowasnight", NU, "\"Open \\(app) to log it.\"", "\"Open \\(app) and add it in History.\""),
]
