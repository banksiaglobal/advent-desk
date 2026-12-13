/// Reading a question without a language model: which supplier, basket or part
/// it names, and what kind of question it is. Plain rules over the words, in
/// Embedded Python for its regular expressions. Used by the answers without a
/// model (AdventDesk.Ask.Template), by the tools when the model names something
/// loosely, and for the links of an answer.
Class AdventDesk.Ask.Words
{

/// The id of the one entry of names ([{"id": ..., "name": ...}]) that text means, ""
/// when it means none or could mean several. An id counts as written. A name
/// counts by the longest run of its words that the text has and that no other
/// name has: "North Pole" is North Pole Confections, "the Santas" is Dark Chocolate
/// Santas, "chocolate" alone is nobody. With whole the text is the name itself
/// (the argument of a tool) and may be the full name of an entry.
/// score is how many letters decided it, words the words themselves, with commas.
ClassMethod Mention(text As %String, namesJson As %String, whole As %Boolean = 0, Output score As %Integer, Output words As %String) As %String
{
    set match = ##class(%DynamicAbstractObject).%FromJSON(..Match(text, namesJson, whole))
    set score = +match.score, words = match.words
    quit match.id
}

/// Whether every word of one match (words of Mention) is a word of another
ClassMethod Within(words As %String, other As %String) As %Boolean
{
    if (words = "") || (other = "") quit 0
    set within = 1
    for i = 1:1:$length(words, ",") {
        if (","_other_",") '[ (","_$piece(words, ",", i)_",") set within = 0
    }
    quit within
}

/// Mention as JSON: {"id": ..., "score": the letters of the words that decided it,
/// "words": those words}. An id that is written, or a whole name, scores 1000.
ClassMethod Match(text As %String, namesJson As %String, whole As %Boolean = 0) As %String [ Language = python ]
{
    import json
    import re

    # Words that say nothing about which one is meant: small words, units, and
    # what half the baskets and parts of a holiday warehouse are called
    noise = {"the", "of", "and", "a", "an", "oz", "ct", "pk", "co", "for", "to", "in", "on", "by", "is", "are", "it", "if", "my",
             "holiday", "basket", "gift", "box", "kit", "tin", "set", "mix", "christmas"}

    def words(value):
        found = []
        for word in re.findall(r"[a-z0-9]+", str(value).lower()):
            if word.isdigit() or word in noise:
                continue
            if len(word) > 3 and word.endswith("s"):
                word = word[:-1]
            found.append(word)
        return found

    def runs(tokens):
        return {tuple(tokens[start:end]) for start in range(len(tokens)) for end in range(start + 1, len(tokens) + 1)}

    names = json.loads(namesJson)
    lowered = str(text).lower()
    for entry in names:
        if re.search(r"(?<![a-z0-9])" + re.escape(str(entry["id"]).lower()) + r"(?![a-z0-9])", lowered):
            return json.dumps({"id": entry["id"], "score": 1000, "words": str(entry["id"]).lower()})
        if whole and lowered.strip() == str(entry["name"]).lower():
            return json.dumps({"id": entry["id"], "score": 1000, "words": ",".join(words(entry["name"]))})

    in_text = runs(words(text))
    of_name = {entry["id"]: runs(words(entry["name"])) for entry in names}
    shared = {}
    for run_set in of_name.values():
        for run in run_set:
            shared[run] = shared.get(run, 0) + 1

    best, best_score, best_run, tied = "", 0, (), False
    for entry in names:
        score, longest = 0, ()
        for run in of_name[entry["id"]]:
            letters = sum(len(word) for word in run)
            if shared[run] == 1 and run in in_text and letters > score:
                score, longest = letters, run
        if score >= 4:
            if score > best_score:
                best, best_score, best_run, tied = entry["id"], score, longest, False
            elif score == best_score:
                tied = True
    if tied or not best:
        return json.dumps({"id": "", "score": 0, "words": ""})
    return json.dumps({"id": best, "score": best_score, "words": ",".join(best_run)})
}

/// What kind of question it is, as JSON of 0 and 1:
///   alerts   asks about alerts or what is new
///   call     asks whom to call
///   late     speaks of something late, missing or not coming ("what if", "without")
///   overdue  speaks of late or overdue trucks in so many words
///   cost     asks what is most expensive or what is at stake
///   first    asks what to do first or what matters most
///   day      asks how the day looks
/// and "days": the delay in days the question names ("two more days", "a week"), or null
ClassMethod Intent(question As %String) As %String [ Language = python ]
{
    import json
    import re

    text = " " + re.sub(r"\s+", " ", str(question).lower()) + " "
    text = text.replace("\u2019", "'")

    def has(pattern):
        return 1 if re.search(pattern, text) else 0

    numbers = {"a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10}
    days = None
    found = re.search(r"\b(\d{1,2}|a|an|one|two|three|four|five|six|seven|eight|nine|ten)\s+(?:more\s+|extra\s+|additional\s+|further\s+)?(day|week)s?\b", text)
    if found:
        days = int(found.group(1)) if found.group(1).isdigit() else numbers[found.group(1)]
        if found.group(2) == "week":
            days = days * 7

    overdue = r"\b(late|later|delay|delays|delayed|overdue|past due|behind schedule|stuck)\b"
    return json.dumps({
        "alerts": has(r"\b(alerts?|warnings?|notifications?)\b|what did i miss|while i was (away|out|gone)|what'?s new|anything new"),
        "call": has(r"\b(call|phone|ring)\b"),
        "late": has(overdue + r"|\b(does not|doesn'?t|do not|don'?t|never|not|fails? to) (come|arrive|show|deliver|make it)|no[- ]show|\bwithout\b|\bwhat if\b|\bmissing\b|\bslips?\b"),
        "overdue": has(overdue),
        "cost": has(r"most expensive|costs? (me |us )?(the )?most|biggest|costliest|at stake|\bworst\b|most money|biggest risk"),
        "first": has(r"most important|matters? (the )?most|what matters|priorit(y|ies)|first thing|where (do|should) i start|(do|start|begin|tackle|handle)( with)? first|most urgent|what (should|do) i do (today|now)|to-?do"),
        "day": has(r"how (is|does|are) (the |my |our |this )?(day|morning|warehouse|desk|things)|\b(overview|summary|brief|status)\b|how does today look|what'?s up today"),
        "days": days,
    })
}

/// The links of an answer: the entities ([{"label", "target", "params"}], as the
/// tools noted them) whose name the answer uses, in the order it uses them, at
/// most limit. A name also counts without what follows it in brackets ("(8 oz)")
/// and, for a basket, without the word Basket. Returns the JSON of the list.
ClassMethod Links(answer As %String, entitiesJson As %String, limit As %Integer = 4) As %String [ Language = python ]
{
    import json
    import re

    lowered = str(answer).lower()
    found = []
    for entity in json.loads(entitiesJson):
        label = str(entity.get("label") or "")
        forms = {label, re.sub(r"\s*\([^)]*\)\s*$", "", label)}
        if entity.get("target") == "baskets":
            forms |= {re.sub(r"\s+basket$", "", form, flags=re.IGNORECASE) for form in list(forms)}
        position = -1
        for form in forms:
            form = form.strip().lower()
            if len(form) < 4:
                continue
            match = re.search(r"(?<![a-z0-9])" + re.escape(form) + r"(?![a-z0-9])", lowered)
            if match and (position < 0 or match.start() < position):
                position = match.start()
        if position >= 0:
            found.append((position, entity))

    links, seen = [], set()
    for position, entity in sorted(found, key=lambda pair: pair[0]):
        key = json.dumps([entity.get("target"), entity.get("params")], sort_keys=True)
        if key in seen:
            continue
        seen.add(key)
        links.append({"label": entity.get("label"), "target": entity.get("target"), "params": entity.get("params") or {}})
        if len(links) >= int(limit):
            break
    return json.dumps(links)
}

}
