/// What the desk may do by itself at night and what it only prepares for a
/// signature: one level for every kind of action.
///
///   auto   the desk does it itself and writes it into the journal
///   sign   the desk prepares it; a person approves or rejects it
///   off    the desk leaves it alone
///
/// The defaults are cautious: by itself the desk only does what stays inside SCO
/// and can be taken back. Two kinds can never be "auto": expired lots are never
/// written off without a person, and a letter to a store never leaves without one.
Class AdventDesk.Night.Policy
{

/// The kinds of action, in the order the night shift looks at them
Parameter KINDS = "truck.issue,truck.ask,lot.writeoff,store.letter";

/// The levels a kind can have. "auto" is in none of the last two.
ClassMethod Allowed(kind As %String) As %String [ CodeMode = expression ]
{
$case(kind, "truck.issue": "auto,sign,off", "truck.ask": "auto,sign,off", "lot.writeoff": "sign,off", "store.letter": "sign,off", : "")
}

/// The level of a kind when nobody set one. Asking suppliers is done by the desk
/// itself only where the server was told so (ADVENT_DESK_SUPPLIER_REQUESTS) or a
/// simulator answers; anywhere else a message to a supplier waits for a signature.
ClassMethod Default(kind As %String) As %String
{
    if kind = "truck.issue" quit "auto"
    if kind = "truck.ask" {
        set desk = "AdventDesk.Supplier.Desk"
        quit $select($classmethod(desk, "On", $classmethod(desk, "Setting", "ADVENT_DESK_SUPPLIER_REQUESTS", "supplierRequests")) || $classmethod(desk, "Simulated"): "auto", 1: "sign")
    }
    quit $select(..Allowed(kind) = "": "", 1: "sign")
}

/// The level of a kind now. A test puts its own into %AdventDeskNightPolicy(kind).
ClassMethod Level(kind As %String) As %String
{
    if '$data(%AdventDeskNightPolicy(kind), level) set level = ##class(AdventDesk.Config).Get("nightPolicy|"_kind)
    if (level = "") || '$listfind($listfromstring(..Allowed(kind)), level) quit ..Default(kind)
    quit level
}

/// Sets the level of a kind, "" for its default. Returns "" or what is wrong.
ClassMethod Set(kind As %String, level As %String) As %String
{
    set allowed = ..Allowed(kind)
    if allowed = "" quit "'"_kind_"' is no kind of action. The kinds: "_$replace(..#KINDS, ",", ", ")_"."
    if (level '= "") && '$listfind($listfromstring(allowed), level) {
        if level = "auto" quit ..Never(kind)
        quit "The level of "_kind_" is one of: "_$replace(allowed, ",", ", ")_"."
    }
    set sc = ##class(AdventDesk.Config).Set("nightPolicy|"_kind, level)
    quit $select($$$ISERR(sc): $system.Status.GetOneErrorText(sc), 1: "")
}

/// Why a kind is never done without a person
ClassMethod Never(kind As %String) As %String [ CodeMode = expression ]
{
$case(kind, "lot.writeoff": "Expired lots are never written off without a person: the level of lot.writeoff is sign or off.", "store.letter": "A letter to a store never leaves without a person: the level of store.letter is sign or off.", : "")
}

/// What a kind is, for the person who sets its level
ClassMethod What(kind As %String) As %String [ CodeMode = expression ]
{
$case(kind,
    "truck.issue": "Log an issue in SCO for a truck at risk that baskets wait for, so that it is in Issue Management with what it costs",
    "truck.ask": "Ask the supplier of a truck at risk when it arrives (the supplier answers himself)",
    "lot.writeoff": "Write off the expired lots that are still on the shelves",
    "store.letter": "Write to a store whose baskets will be short even if every truck arrives",
    : "")
}

/// Whether an action of a kind can be taken back once it is done, in a sentence
ClassMethod Undo(kind As %String) As %String [ CodeMode = expression ]
{
$case(kind,
    "truck.issue": "Can be taken back while the issue is open: the desk closes it in SCO and says who withdrew it.",
    "truck.ask": "Cannot be taken back: the question has left and an answer may still come.",
    "lot.writeoff": "Cannot be taken back: the desk has no way to put written-off units back on the shelves. The write-off log keeps what was taken.",
    "store.letter": "A letter that was sent cannot be taken back. A letter that was approved on a server that sends none can: it stays a draft.",
    : "")
}

/// Do approved letters leave by e-mail? Only where the server was told so
/// (ADVENT_DESK_NIGHT_LETTERS) and the e-mail channel of the alerts is on. A
/// public demo is told nothing, so no letter ever leaves it.
ClassMethod LettersLeave() As %Boolean
{
    set desk = "AdventDesk.Supplier.Desk"
    quit $classmethod(desk, "On", $classmethod(desk, "Setting", "ADVENT_DESK_NIGHT_LETTERS", "nightLetters")) && ##class(AdventDesk.Alerts.Channels).Enabled("email")
}

/// The NightPolicy of the contract
ClassMethod Body() As %DynamicObject
{
    set body = {"levels": {}, "kinds": []}
    for i = 1:1:$length(..#KINDS, ",") {
        set kind = $piece(..#KINDS, ",", i), level = ..Level(kind)
        do body.levels.%Set(kind, level)
        set row = {"kind": (kind), "level": (level), "default": (..Default(kind)), "allowed": [], "what": (..What(kind)), "undo": (..Undo(kind))}
        set allowed = ..Allowed(kind)
        for j = 1:1:$length(allowed, ",") {
            do row.allowed.%Push($piece(allowed, ",", j))
        }
        do ##class(AdventDesk.API.Shipments).SetOrNull(row, "never", ..Never(kind))
        do body.kinds.%Push(row)
    }
    set body.letters = {}
    do body.letters.%Set("leave", ..LettersLeave(), "boolean")
    set body.letters.note = $select(..LettersLeave(): "An approved letter leaves by the e-mail channel of the alerts, to the address of the alerts: the dataset has no addresses of stores.", 1: "No letter leaves this server: an approved letter stays a draft. A server sends them only when its operator has switched the letters on and the e-mail channel of the alerts is on.")
    quit body
}

}
