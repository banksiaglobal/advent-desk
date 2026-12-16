/// The morning report as a PDF file: what the Today screen says, on paper. For
/// GET /report.pdf. The idea is DPI-I-282 of the InterSystems Ideas portal, PDF
/// reports from the server: KPIs and charts are laid out on pages in Embedded Python.
/// 
/// Model() gathers what the report shows from the same methods the screens ask:
/// the coupons and to-dos of the Today screen (SCO Business KPIs), the morning
/// brief, the suppliers of the week, the baskets at risk, the humidity forecast and
/// the open issues of SCO Issue Management. Render() lays it out.
/// 
/// The SCO image has no package that writes PDF, and none is installed: Render()
/// writes the file itself. A4 pages, the two standard Helvetica fonts every PDF
/// reader has, text, rectangles and lines, nothing compressed. The whole file is
/// ASCII, so it is an ordinary string on its way to the browser.
Class AdventDesk.Report.Morning
{

/// The report of the application date
ClassMethod Pdf() As %String
{
    quit ..Render(..Model().%ToJSON())
}

/// The name a browser saves the report under
ClassMethod FileName() As %String
{
    quit "advent-desk-"_##class(AdventDesk.Config).Today()_".pdf"
}

/// Everything the report shows, ready to lay out
ClassMethod Model() As %DynamicObject
{
    set todayH = ##class(AdventDesk.Config).TodayH()
    set today = ##class(AdventDesk.API.Today).Body()
    set model = {"meta": {"today": (##class(AdventDesk.Config).Today())}}
    // "Friday, December 11, 2026"
    set model.meta.dateLabel = $zdate(todayH, 12)_", "_$zdate(todayH, 9)
    // A look ahead says so: the shelves and trucks are those of the day it was made
    if ##class(AdventDesk.Config).Preview() set model.meta.dateLabel = model.meta.dateLabel_"  (looking ahead from "_##class(AdventDesk.Core.Dates).ShortLabel(##class(AdventDesk.Config).ActualTodayH())_")"
    do model.meta.%Set("daysToChristmasEve", today.daysToChristmasEve, "number")
    set model.meta.warehouse = ##class(AdventDesk.API.Meta).Warehouse().name
    set model.meta.generatedAt = $zdatetime($ztimestamp, 3, 2)_" UTC"

    set brief = ##class(AdventDesk.Summary.Brief).Body()
    set model.brief = {"sentences": (brief.sentences)}
    set model.brief.by = $select(brief.source = "llm": "Written by AI, every number checked against the numbers below", 1: "Put together from the numbers below")
    // What the desk did while nobody was there, in one line (GET /night has the rest)
    set model.brief.night = ##class(AdventDesk.Night.Shift).Line()

    set model.coupons = today.coupons
    set iterator = model.coupons.%GetIterator()
    while iterator.%GetNext(.index, .coupon) {
        set coupon.sourceLabel = $case(coupon.source, "sco-kpi": "SCO KPI", "sql": "SQL", "model": "Model", "weather": "Open-Meteo", : coupon.source)
    }
    set model.todos = today.todos

    set suppliers = ##class(AdventDesk.API.Suppliers).ListBody()
    set model.suppliers = {"weekLabel": (suppliers.week.label), "kpi": (suppliers.kpi.name), "rows": (suppliers.suppliers)}
    do model.suppliers.%Set("watchingThreshold", suppliers.kpi.watchingThreshold, "number")
    do model.suppliers.%Set("warningThreshold", suppliers.kpi.warningThreshold, "number")

    set baskets = ##class(AdventDesk.API.Baskets).ListBody()
    set model.baskets = {"summary": (baskets.summary), "rows": (baskets.baskets)}
    set model.baskets.horizonLabel = ##class(AdventDesk.Core.Dates).ShortLabel(##class(AdventDesk.Core.Dates).ToH(baskets.horizon))

    // No forecast yet, no chart
    set humidity = ##class(AdventDesk.API.Humidity).ForecastBody()
    if $isobject(humidity) && $isobject(humidity.forecast) {
        set model.humidity = {"scenario": (humidity.scenario), "attribution": (humidity.attribution), "days": (humidity.forecast)}
        do model.humidity.%Set("threshold", humidity.threshold, "number")
    }

    set issues = ##class(AdventDesk.API.Issues).ListBody("open")
    set model.issues = {"rows": (issues.issues)}
    do model.issues.%Set("openCount", issues.openCount, "number")
    quit model
}

/// Lays the model (JSON) out and returns the PDF file. A part the model does not
/// have is left out; the open issues run on to a third page and no further.
ClassMethod Render(model As %String) As %String [ Language = python ]
{
    import json

    data = json.loads(model)

    # ---- A small PDF writer: A4 pages, the two standard Helvetica fonts, text,
    # ---- rectangles and lines. Everything in the file is ASCII, so it travels as text.
    WIDTH, HEIGHT, MARGIN = 595.0, 842.0, 40.0
    REGULAR = [278, 278, 355, 556, 556, 889, 667, 191, 333, 333, 389, 584, 278, 333, 278, 278,
               556, 556, 556, 556, 556, 556, 556, 556, 556, 556, 278, 278, 584, 584, 584, 556,
               1015, 667, 667, 722, 722, 667, 611, 778, 722, 278, 500, 667, 556, 833, 722, 778,
               667, 778, 722, 667, 611, 722, 667, 944, 667, 667, 611, 278, 278, 278, 469, 556,
               333, 556, 556, 500, 556, 556, 278, 556, 556, 222, 222, 500, 222, 833, 556, 556,
               556, 556, 333, 500, 278, 556, 500, 722, 500, 500, 500, 334, 260, 334, 584]
    BOLD = [278, 333, 474, 556, 556, 889, 722, 238, 333, 333, 389, 584, 278, 333, 278, 278,
            556, 556, 556, 556, 556, 556, 556, 556, 556, 556, 333, 333, 584, 584, 584, 611,
            975, 722, 722, 722, 722, 667, 611, 778, 722, 278, 556, 722, 611, 833, 722, 778,
            667, 778, 722, 667, 611, 722, 667, 944, 667, 667, 611, 333, 278, 333, 584, 556,
            333, 556, 611, 556, 611, 556, 333, 611, 611, 278, 278, 556, 278, 889, 611, 611,
            611, 611, 389, 556, 333, 611, 556, 778, 556, 556, 500, 389, 280, 389, 584]

    INK, MUTED, FAINT = (0.11, 0.13, 0.24), (0.42, 0.45, 0.55), (0.86, 0.87, 0.91)
    NIGHT, PAPER, WHITE = (0.09, 0.11, 0.25), (1.0, 0.97, 0.93), (1.0, 1.0, 1.0)
    STATUS = {"ok": (0.16, 0.62, 0.45), "watching": (0.90, 0.62, 0.10), "warning": (0.84, 0.24, 0.24)}
    CALM = (0.47, 0.53, 0.72)

    def plain(text):
        # What the standard fonts can show: Windows-1252, the rest as a question mark
        text = str(text).replace("→", "->").replace("≤", "<=").replace("≥", ">=")
        return text.encode("cp1252", "replace")

    def width(text, size, bold=False):
        table = BOLD if bold else REGULAR
        return sum(table[b - 32] if 32 <= b <= 126 else 556 for b in plain(text)) * size / 1000.0

    def wrap(text, size, room, bold=False):
        lines, line = [], ""
        for word in str(text).split():
            longer = word if line == "" else line + " " + word
            if line != "" and width(longer, size, bold) > room:
                lines.append(line)
                line = word
            else:
                line = longer
        if line != "":
            lines.append(line)
        return lines or [""]

    def fit(text, size, room, bold=False):
        # One line that fits, cut with three dots when it does not
        text = str(text)
        if width(text, size, bold) <= room:
            return text
        while len(text) > 1 and width(text + "...", size, bold) > room:
            text = text[:-1]
        return text.rstrip() + "..."

    pages = []

    def new_page():
        pages.append([])

    def put(command):
        pages[-1].append(command)

    def rect(x, top, w, h, color):
        put("%.3f %.3f %.3f rg %.2f %.2f %.2f %.2f re f" % (color + (x, HEIGHT - top - h, w, h)))

    def line(x1, top1, x2, top2, color, thick=0.6, dash=False):
        put("%s%.3f %.3f %.3f RG %.2f w %.2f %.2f m %.2f %.2f l S%s" % (
            "[3 2] 0 d " if dash else "", color[0], color[1], color[2], thick,
            x1, HEIGHT - top1, x2, HEIGHT - top2, " [] 0 d" if dash else ""))

    def text(x, top, value, size=9.5, color=INK, bold=False, align="left"):
        # top is the top of the line; the baseline sits a little under the size below it
        value = str(value)
        if align == "right":
            x = x - width(value, size, bold)
        elif align == "center":
            x = x - width(value, size, bold) / 2.0
        escaped = ""
        for b in plain(value):
            if b in (40, 41, 92):
                escaped += "\\" + chr(b)
            elif 32 <= b <= 126:
                escaped += chr(b)
            else:
                escaped += "\\%03o" % b
        put("BT /F%d %.1f Tf %.3f %.3f %.3f rg %.2f %.2f Td (%s) Tj ET" % (
            (2 if bold else 1, size) + color + (x, HEIGHT - top - size * 0.82, escaped)))

    def paragraph(x, top, value, size, room, color=INK, bold=False, leading=1.32, limit=0):
        lines = wrap(value, size, room, bold)
        if limit and len(lines) > limit:
            lines = lines[:limit]
            lines[-1] = fit(lines[-1] + " ...", size, room, bold)
        for n, each in enumerate(lines):
            text(x, top + n * size * leading, each, size, color, bold)
        return top + len(lines) * size * leading

    def heading(top, title, hint=""):
        text(MARGIN, top, title, 12.5, INK, True)
        if hint:
            text(WIDTH - MARGIN, top + 3, hint, 8.5, MUTED, False, "right")
        line(MARGIN, top + 18, WIDTH - MARGIN, top + 18, FAINT, 0.8)
        return top + 26

    def number(value):
        try:
            return "{:,}".format(int(round(float(value))))
        except (TypeError, ValueError):
            return str(value)

    room = WIDTH - 2 * MARGIN
    meta = data.get("meta", {})

    # ---- Page 1: the band, the brief, the numbers, the huddle
    new_page()
    rect(0, 0, WIDTH, 78, NIGHT)
    text(MARGIN, 20, "Advent Desk", 22, WHITE, True)
    text(MARGIN, 49, "Morning report  -  " + meta.get("dateLabel", meta.get("today", "")), 10.5, (0.82, 0.85, 1.0))
    text(WIDTH - MARGIN, 22, str(meta.get("daysToChristmasEve", "")) + " days to Christmas Eve", 12, (1.0, 0.85, 0.45), True, "right")
    text(WIDTH - MARGIN, 49, meta.get("warehouse", ""), 9.5, (0.82, 0.85, 1.0), False, "right")
    top = 94

    brief = data.get("brief") or {}
    sentences = " ".join(brief.get("sentences") or [])
    if sentences:
        lines = wrap(sentences, 10.5, room - 28)
        night = brief.get("night") or ""
        box = 30 + len(lines) * 10.5 * 1.38 + (14 if night else 0)
        rect(MARGIN, top, room, box, PAPER)
        rect(MARGIN, top, 3, box, (0.84, 0.24, 0.24))
        text(MARGIN + 14, top + 9, "MORNING BRIEF", 7.5, MUTED, True)
        text(WIDTH - MARGIN - 12, top + 9, brief.get("by", ""), 7.5, MUTED, False, "right")
        paragraph(MARGIN + 14, top + 23, sentences, 10.5, room - 28, INK, False, 1.38)
        if night:
            text(MARGIN + 14, top + box - 19, night, 8.5, MUTED)
        top += box + 16

    coupons = data.get("coupons") or []
    if coupons:
        top = heading(top, "The numbers", "Where each one comes from is on its card")
        columns, gap, card_h = 4, 8.0, 80.0
        card_w = (room - gap * (columns - 1)) / columns
        for n, coupon in enumerate(coupons):
            x = MARGIN + (n % columns) * (card_w + gap)
            y = top + (n // columns) * (card_h + gap)
            color = STATUS.get(coupon.get("status"), CALM)
            rect(x, y, card_w, card_h, (0.965, 0.968, 0.98))
            rect(x, y, card_w, 3, color)
            text(x + 9, y + 10, coupon.get("code", ""), 7.5, MUTED, True)
            text(x + card_w - 9, y + 10, coupon.get("sourceLabel", ""), 6.5, MUTED, False, "right")
            text(x + 9, y + 22, fit(coupon.get("display", ""), 17, card_w - 18, True), 17, color, True)
            text(x + 9, y + 44, fit(coupon.get("label", ""), 8.5, card_w - 18, True), 8.5, INK, True)
            paragraph(x + 9, y + 56, coupon.get("note", ""), 7.2, card_w - 18, MUTED, False, 1.2, 2)
        top += ((len(coupons) + columns - 1) // columns) * (card_h + gap) + 10

    todos = data.get("todos") or []
    if todos:
        valued = any(todo.get("impact") for todo in todos)
        finished = len([todo for todo in todos if todo.get("done")])
        top = heading(top, "Today's huddle", str(len(todos)) + (" things, safety first, then by the revenue at stake" if valued else " things, most urgent first") + (", " + str(finished) + " done today" if finished else ""))
        for todo in todos:
            # A line that was marked done today keeps its place and says so
            done = bool(todo.get("done"))
            color = CALM if done else STATUS.get(todo.get("status"), CALM)
            rect(MARGIN, top + 1, 16, 16, color)
            text(MARGIN + 8, top + 4, str(todo.get("rank", "")), 9.5, WHITE, True, "center")
            # What the line is worth, at the end of its title: "96 baskets, $5,489"
            impact = todo.get("impact") or {}
            worth = str(impact.get("display") or "")
            taken = width(worth, 8.5, True) + 12 if worth else 0
            if worth:
                text(WIDTH - MARGIN, top + 2.5, worth, 8.5, INK if impact.get("baskets") else MUTED, True, "right")
            text(MARGIN + 26, top + 1, fit(todo.get("title", "") + (" (done today)" if done else ""), 10.5, room - 26 - taken, True), 10.5, MUTED if done else INK, True)
            top = paragraph(MARGIN + 26, top + 15.5, todo.get("why", ""), 9, room - 26, MUTED, False, 1.3, 2) + 8
        top += 6

    suppliers = data.get("suppliers") or {}
    rows = suppliers.get("rows") or []
    if rows and top + 40 + len(rows) * 17 < HEIGHT - 50:
        top = heading(top, "Suppliers on time, " + suppliers.get("weekLabel", "the last 7 days"),
                      "SCO Business KPI " + suppliers.get("kpi", ""))
        name_w, value_w = 150.0, 96.0
        bar_x, bar_w = MARGIN + name_w, room - name_w - value_w
        for row in rows:
            pct = row.get("weekOnTimePct")
            color = STATUS.get(row.get("status"), CALM)
            text(MARGIN, top + 2, fit(row.get("name", ""), 9, name_w - 8), 9)
            rect(bar_x, top + 2, bar_w, 9, (0.94, 0.945, 0.96))
            if pct is not None and row.get("weekDeliveries"):
                rect(bar_x, top + 2, max(1.0, bar_w * min(float(pct), 100.0) / 100.0), 9, color)
                label = "%s%%  (%s of %s)" % (("%g" % pct), number(row.get("weekOnTime", 0)), number(row.get("weekDeliveries", 0)))
                # Fewer deliveries than it takes to judge a supplier by these days
                if row.get("weekJudged") is False:
                    label += ", too few to judge"
            else:
                label = "no deliveries"
            text(WIDTH - MARGIN, top + 2, label, 8.5, INK, False, "right")
            top += 17
        for mark in (suppliers.get("warningThreshold"), suppliers.get("watchingThreshold")):
            if mark is not None:
                x = bar_x + bar_w * float(mark) / 100.0
                line(x, top - len(rows) * 17, x, top - 4, MUTED, 0.6, True)
                text(x, top - 2, str(mark) + "%", 7, MUTED, False, "center")
        top += 14

    # ---- Page 2: baskets, humidity, issues
    new_page()
    top = MARGIN

    baskets = data.get("baskets") or {}
    rows = baskets.get("rows") or []
    if rows:
        summary = baskets.get("summary") or {}
        top = heading(top, "Baskets by " + baskets.get("horizonLabel", "the horizon"),
                      "%s short, %s wait for trucks, %s covered" % (summary.get("short", 0), summary.get("dependOnTrucks", 0), summary.get("covered", 0)))
        name_w, value_w = 172.0, 150.0
        bar_x, bar_w = MARGIN + name_w, room - name_w - value_w
        most = max([float(row.get("demand") or 0) for row in rows] + [1.0])
        for row in rows:
            demand, shelf = float(row.get("demand") or 0), float(row.get("canBuild") or 0)
            both = float(row.get("withTrucks") or 0)
            text(MARGIN, top + 2, fit(row.get("name", ""), 9, name_w - 8), 9)
            full = bar_w * demand / most
            rect(bar_x, top + 2, max(full, 1.0), 9, STATUS["warning"])
            rect(bar_x, top + 2, max(full * min(both, demand) / max(demand, 1.0), 0.0), 9, STATUS["watching"])
            rect(bar_x, top + 2, max(full * min(shelf, demand) / max(demand, 1.0), 0.0), 9, STATUS["ok"])
            status = row.get("status")
            if status == "short":
                label = "%s of %s short" % (number(row.get("short", 0)), number(demand))
            elif status == "trucks":
                label = "%s of %s wait for trucks" % (number(demand - shelf), number(demand))
            else:
                label = "all %s covered" % number(demand)
            text(WIDTH - MARGIN, top + 2, label, 8.5, STATUS.get({"short": "warning", "trucks": "watching"}.get(status, "ok")), True, "right")
            top += 17
        x = MARGIN
        for label, color in (("on the shelf", STATUS["ok"]), ("on the road", STATUS["watching"]), ("missing", STATUS["warning"])):
            rect(x, top + 5, 8, 8, color)
            text(x + 12, top + 4, label, 8, MUTED)
            x += 24 + width(label, 8)
        text(WIDTH - MARGIN, top + 4, "Demand plan, bill of materials, usable stock and shipments on the road of SCO", 7.5, MUTED, False, "right")
        top += 30

    humidity = data.get("humidity") or {}
    days = humidity.get("days") or []
    if days:
        threshold = float(humidity.get("threshold") or 80)
        top = heading(top, "Dock humidity, the next " + str(len(days)) + " days",
                      "damp above %g%%" % threshold + (", storm scenario" if humidity.get("scenario") == "storm" else ""))
        chart_h, slot = 92.0, room / len(days)
        base = top + chart_h + 14
        for n, day in enumerate(days):
            pct = float(day.get("humidityPct") or 0)
            x = MARGIN + n * slot + slot * 0.2
            h = chart_h * min(pct, 100.0) / 100.0
            color = STATUS["warning"] if day.get("above") else CALM
            rect(x, base - h, slot * 0.6, h, color)
            text(x + slot * 0.3, base - h + 5, "%g%%" % pct, 9, WHITE, True, "center")
            text(x + slot * 0.3, base + 4, day.get("label", ""), 8.5, INK, False, "center")
        y = base - chart_h * threshold / 100.0
        line(MARGIN, y, WIDTH - MARGIN, y, STATUS["warning"], 0.7, True)
        line(MARGIN, base, WIDTH - MARGIN, base, FAINT, 0.8)
        text(MARGIN, base + 18, humidity.get("attribution", ""), 7.5, MUTED)
        top = base + 38

    issues = data.get("issues") or {}
    rows = sorted(issues.get("rows") or [], key=lambda row: {"high": 0, "medium": 1}.get(row.get("severity"), 2))
    if rows:
        top = heading(top, "Open issues", str(issues.get("openCount", len(rows))) + " in SCO Issue Management")
        shown = 0
        for row in rows:
            advice = row.get("recommendation") or ""
            need = 15 + (len(wrap(advice, 8.5, room - 96)[:2]) * 11.5 if advice else 0) + 7
            if top + need > HEIGHT - 62:
                if len(pages) >= 3:
                    break
                new_page()
                top = heading(MARGIN, "Open issues, continued")
            color = STATUS.get({"high": "warning", "medium": "watching"}.get(row.get("severity"), "ok"))
            rect(MARGIN, top + 2, 4, need - 9, color)
            text(MARGIN + 12, top + 1, fit(row.get("title", ""), 9.5, room - 96, True), 9.5, INK, True)
            text(WIDTH - MARGIN, top + 2, row.get("sourceLabel", ""), 7.5, MUTED, False, "right")
            if advice:
                paragraph(MARGIN + 12, top + 15, advice, 8.5, room - 96, MUTED, False, 1.35, 2)
            top += need
            shown += 1
        left = int(issues.get("openCount", len(rows))) - shown
        if left > 0:
            text(MARGIN + 12, top + 2, "and %d more in Supply Chain Orchestrator" % left, 8.5, MUTED)

    # ---- The foot of every page
    count = len(pages)
    for n in range(count):
        pages.append(pages.pop(0))
        line(MARGIN, HEIGHT - 40, WIDTH - MARGIN, HEIGHT - 40, FAINT, 0.8)
        text(MARGIN, HEIGHT - 33, "Advent Desk  -  numbers from InterSystems Supply Chain Orchestrator  -  made " + meta.get("generatedAt", ""), 7.5, MUTED)
        text(WIDTH - MARGIN, HEIGHT - 33, "Page %d of %d" % (n + 1, count), 7.5, MUTED, False, "right")

    # ---- The file: catalog, page tree, two fonts, a page and its content each
    objects = ["<< /Type /Catalog /Pages 2 0 R >>",
               "<< /Type /Pages /Count %d /Kids [%s] >>" % (count, " ".join("%d 0 R" % (5 + 2 * n) for n in range(count))),
               "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>",
               "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>"]
    for n in range(count):
        content = "\n".join(pages[n])
        objects.append("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 %g %g] /Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> /Contents %d 0 R >>" % (WIDTH, HEIGHT, 6 + 2 * n))
        objects.append("<< /Length %d >>\nstream\n%s\nendstream" % (len(content), content))
    info = "<< /Title (%s) /Creator (Advent Desk) /Producer (Advent Desk, InterSystems IRIS Embedded Python) >>" % plain("Advent Desk morning report " + meta.get("today", "")).decode("ascii", "replace").replace("(", "").replace(")", "")
    objects.append(info)

    out, offsets = "%PDF-1.4\n", []
    for n, body in enumerate(objects):
        offsets.append(len(out))
        out += "%d 0 obj\n%s\nendobj\n" % (n + 1, body)
    xref = len(out)
    out += "xref\n0 %d\n0000000000 65535 f \n" % (len(objects) + 1)
    for offset in offsets:
        out += "%010d 00000 n \n" % offset
    out += "trailer\n<< /Size %d /Root 1 0 R /Info %d 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objects) + 1, len(objects), xref)
    return out
}

}
