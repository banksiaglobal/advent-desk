#!/usr/bin/env python3
"""Writes tableau/advent-desk.twb, the Tableau workbook of Advent Desk.

    python3 tableau/make_workbook.py            write the workbook next to this script
    python3 tableau/make_workbook.py --check    exit 1 if the workbook differs from what this script writes

The workbook is plain XML: one live data source over the view
AdventDesk_BI.SupplyDeliveries through Tableau's "Other Databases (JDBC)"
connector, three sheets and the dashboard "Whom to call". No extract, no data
and no password are in the file; Tableau asks for the password when it opens it.

A rerun overwrites the workbook. Whatever was adjusted by hand in Tableau
Desktop and saved into advent-desk.twb is lost then: either carry the change
over into this script, or stop using the script and keep the saved workbook.

The file declares itself the way Tableau Desktop does in the workbooks it saves
(see FORMAT and FEATURES below). It was opened with Tableau Desktop 2026.3.
Standard library only.
"""
import hashlib
import sys
import uuid
from pathlib import Path

WORKBOOK = Path(__file__).resolve().parent / "advent-desk.twb"

# The connection. The account is the read-only one of the README
# (AdventDesk.BI.Views.Reader); its password is not kept here.
JDBC_URL = "jdbc:IRIS://localhost:1972/SC"
SERVER, PORT = "localhost", "1972"
USERNAME = "advent_bi"
SCHEMA, VIEW = "AdventDesk_BI", "SupplyDeliveries"

# The colours of the statuses, the same as on the Superset dashboard
ON_TIME, LATE = "#0072b2", "#d55e00"

# The columns of the view the workbook reads: name, caption, type in Tableau,
# width of a text column. The unit tests compare this list with the view.
COLUMNS = [
    ("shipmentId", "Shipment", "string", 256),
    ("supplierId", "Supplier id", "string", 256),
    ("supplierName", "Supplier", "string", 256),
    ("committedDay", "Committed", "datetime", None),
    ("arrivedDay", "Arrived", "datetime", None),
    ("weekStart", "Week of", "datetime", None),
    ("punctuality", "Punctuality", "string", 50),
    ("daysLate", "Days late", "integer", None),
]

# How the file declares itself, the way Tableau Desktop does in the workbooks it
# saves: the format version has stayed 18.1 since Tableau 2018.1, and what came
# later is listed feature by feature. Tableau checks the file against a schema
# put together from this list, so the list and the elements below go together:
# the object model of the data source (object-graph, object-id), the uuid of
# every sheet and window (simple-id), and computed-sort / natural-sort.
FORMAT = "18.1"
FEATURES = [
    "AnimationOnByDefault",
    "MarkAnimation",
    "ObjectModelEncapsulateLegacy",
    "ObjectModelTableType",
    "SchemaViewerObjectModel",
    "SheetIdentifierTracking",
    "SortTagCleanup",
    "WindowsPersistSimpleIdentifiers",
]

DASHBOARD = "Whom to call"
SUPPLIERS, WEEKS, SHIPMENTS = "Suppliers", "Weeks", "Late shipments"


# Names Tableau would make up at random. Here they come from a fixed seed, so
# that the script writes the same file every time.
def _digest(text):
    return hashlib.sha256(("advent-desk/" + text).encode()).hexdigest()


def _base36(text, length):
    number, digits = int(_digest(text), 16), "0123456789abcdefghijklmnopqrstuvwxyz"
    out = ""
    while len(out) < length:
        number, rest = divmod(number, 36)
        out += digits[rest]
    return out


def guid(text):
    return "{" + str(uuid.uuid5(uuid.NAMESPACE_URL, "advent-desk/" + text)).upper() + "}"


SOURCE = "federated.0" + _base36("datasource", 27)
CONNECTION = "genericjdbc.1" + _base36("connection", 27)
OBJECT = VIEW + "_" + _digest("object")[:32].upper()
ACTION = "[Action1_" + _digest("action")[:32].upper() + "]"
SOURCE_CAPTION = "Supply deliveries (Advent Desk)"

# Calculated fields: internal name, caption, type, default format, formula
DELIVERIES = "[Calculation_" + str(int(_digest("deliveries")[:15], 16))[:18] + "]"
LATE_COUNT = "[Calculation_" + str(int(_digest("late count")[:15], 16))[:18] + "]"
LATE_SHARE = "[Calculation_" + str(int(_digest("late share")[:15], 16))[:18] + "]"
CALCULATIONS = [
    (DELIVERIES, "Deliveries", "integer", None, "1"),
    (LATE_COUNT, "Late deliveries", "integer", None, 'IF [punctuality] = "Late" THEN 1 ELSE 0 END'),
    (LATE_SHARE, "Late share", "real", "p0.0%", 'AVG(IF [punctuality] = "Late" THEN 1.0 ELSE 0.0 END)'),
]
# The filter the dashboard action sets on the other sheets
ACTION_FILTER = "[Action (Supplier)]"


class E:
    """An XML element that is written the way Tableau writes its own."""

    def __init__(self, tag, attrs=None, *children, text=None):
        self.tag, self.attrs, self.children, self.text = tag, attrs or {}, list(children), text

    def write(self, out, depth=0):
        pad = "  " * depth
        attrs = "".join(" %s='%s'" % (name, escape(value)) for name, value in self.attrs.items())
        if self.text is not None:
            out.append("%s<%s%s>%s</%s>" % (pad, self.tag, attrs, escape(self.text), self.tag))
        elif self.children:
            out.append("%s<%s%s>" % (pad, self.tag, attrs))
            for child in self.children:
                child.write(out, depth + 1)
            out.append("%s</%s>" % (pad, self.tag))
        else:
            out.append("%s<%s%s />" % (pad, self.tag, attrs))


def escape(value):
    value = str(value).replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
    return value.replace('"', "&quot;").replace("'", "&apos;")


def field(instance):
    """A field of the data source as sheets name it: [source].[instance]"""
    return "[%s].%s" % (SOURCE, instance)


def base_column(name):
    for column, caption, datatype, _ in COLUMNS:
        if column == name:
            attrs = {"caption": caption, "datatype": datatype}
            if datatype == "datetime":
                attrs["default-format"] = "*mmm d"
            attrs["name"] = "[%s]" % name
            if datatype == "integer":
                attrs.update(role="measure", type="quantitative")
            elif datatype == "datetime":
                attrs.update(role="dimension", type="ordinal")
            else:
                attrs.update(role="dimension", type="nominal")
            return E("column", attrs)
    raise KeyError(name)


def calculated_column(name):
    for calc, caption, datatype, fmt, formula in CALCULATIONS:
        if calc == name:
            attrs = {"caption": caption, "datatype": datatype}
            if fmt:
                attrs["default-format"] = fmt
            attrs.update(name=calc, role="measure", type="quantitative")
            return E("column", attrs, E("calculation", {"class": "tableau", "formula": formula}))
    raise KeyError(name)


# Column instances: how a sheet uses a column (as it is, summed, a calculation of its own)
def instance(name, derivation="None"):
    bare = name.strip("[]")
    datatype = dict((c[0], c[2]) for c in COLUMNS).get(bare)
    if derivation == "Sum":
        key, kind = "[sum:%s:qk]" % bare, "quantitative"
    elif derivation == "User":
        key, kind = "[usr:%s:qk]" % bare, "quantitative"
    elif datatype == "datetime":
        key, kind = "[none:%s:ok]" % bare, "ordinal"
    else:
        key, kind = "[none:%s:nk]" % bare, "nominal"
    element = E("column-instance", {"column": "[%s]" % bare, "derivation": derivation,
                                    "name": key, "pivot": "key", "type": kind})
    return key, element


def relation():
    return E("relation", {"connection": CONNECTION, "name": VIEW,
                          "table": "[%s].[%s]" % (SCHEMA, VIEW), "type": "table"})


def metadata_record(position, name, datatype, width):
    remote = {"string": "129", "datetime": "135", "integer": "3"}[datatype]
    parts = [
        E("remote-name", text=name),
        E("remote-type", text=remote),
        E("local-name", text="[%s]" % name),
        E("parent-name", text="[%s]" % VIEW),
        E("remote-alias", text=name),
        E("ordinal", text=position),
        E("local-type", text=datatype),
        E("aggregation", text={"string": "Count", "datetime": "Year", "integer": "Sum"}[datatype]),
    ]
    if datatype == "string":
        parts.append(E("width", text=width))
    if datatype == "integer":
        parts.append(E("precision", text="10"))
    parts.append(E("contains-null", text="true"))
    if datatype == "string":
        parts.append(E("collation", {"flag": "0", "name": "binary"}))
        parts.append(E("attributes", None,
                       E("attribute", {"datatype": "string", "name": "TypeIsVarchar"}, text='"true"')))
    parts.append(E("object-id", text="[%s]" % OBJECT))
    return E("metadata-record", {"class": "column"}, *parts)


def customization():
    """What Tableau is told about IRIS instead of finding it out by trial.
    IRIS takes GROUP BY 1 for a constant and answers with one row and no error,
    so grouping is by the columns themselves. The account only reads, so no
    temporary tables and no SELECT INTO."""
    settings = {"CAP_CREATE_TEMP_TABLES": "no", "CAP_QUERY_GROUP_BY_ALIAS": "no",
                "CAP_QUERY_GROUP_BY_DEGREE": "no", "CAP_SELECT_INTO": "no", "CAP_SELECT_TOP_INTO": "no"}
    return E("connection-customization", {"class": "genericjdbc", "enabled": "true", "version": "18.1"},
             E("vendor", {"name": "genericjdbc"}),
             E("driver", {"name": JDBC_URL.split(":")[1]}),
             E("customizations", None,
               *[E("customization", {"name": name, "value": value}) for name, value in settings.items()]))


def datasource():
    connection = E(
        "connection", {"class": "federated"},
        E("named-connections", None,
          E("named-connection", {"caption": JDBC_URL, "name": CONNECTION},
            E("connection", {"class": "genericjdbc", "dbname": "", "dialect": "genericjdbc",
                             "jdbcproperties": "", "jdbcurl": JDBC_URL, "port": PORT, "schema": "",
                             "server": SERVER, "username": USERNAME, "warehouse": ""},
              customization()))),
        relation(),
        E("metadata-records", None,
          *[metadata_record(n + 1, c[0], c[2], c[3]) for n, c in enumerate(COLUMNS)]),
    )
    punctuality, punctuality_instance = instance("punctuality")
    return E(
        "datasource", {"caption": SOURCE_CAPTION, "inline": "true", "name": SOURCE, "version": "18.1"},
        connection,
        E("aliases", {"enabled": "yes"}),
        *[calculated_column(c[0]) for c in CALCULATIONS],
        E("column", {"caption": VIEW, "datatype": "table",
                     "name": "[__tableau_internal_object_id__].[%s]" % OBJECT,
                     "role": "measure", "type": "quantitative"}),
        *[base_column(c[0]) for c in sorted(COLUMNS)],
        punctuality_instance,
        E("group", {"caption": ACTION_FILTER.strip("[]"), "hidden": "true", "name": ACTION_FILTER,
                    "name-style": "unqualified", "user:auto-column": "sheet_link"},
          E("groupfilter", {"function": "crossjoin"},
            E("groupfilter", {"function": "level-members", "level": "[supplierName]"}))),
        E("layout", {"dim-ordering": "alphabetic", "measure-ordering": "alphabetic", "show-structure": "true"}),
        E("style", None,
          E("style-rule", {"element": "mark"},
            E("encoding", {"attr": "color", "field": punctuality, "type": "palette"},
              E("map", {"to": ON_TIME}, E("bucket", text='"On time"')),
              E("map", {"to": LATE}, E("bucket", text='"Late"'))))),
        E("semantic-values", None,
          E("semantic-value", {"key": "[Country].[Name]", "value": '"United States"'})),
        E("object-graph", None,
          E("objects", None,
            E("object", {"caption": VIEW, "id": OBJECT},
              E("properties", {"context": ""}, relation())))),
    )


def title(*runs):
    return E("layout-options", None, E("title", None, E("formatted-text", None, *runs)))


def run(text, **attrs):
    return E("run", attrs, text=text)


def action_filter():
    """The filter of the dashboard action on a sheet it narrows: every supplier until one is picked"""
    return E("filter", {"class": "categorical", "column": field(ACTION_FILTER)},
             E("groupfilter", {"function": "level-members", "level": "[supplierName]",
                               "user:ui-action-filter": ACTION, "user:ui-enumeration": "all",
                               "user:ui-marker": "enumerate"}))


def worksheet(name, heading, columns, instances, view_parts, mark, encodings, mark_style, rows, cols):
    """A sheet. columns: the columns it reads; instances: how it uses them."""
    dependencies = [calculated_column(c) if c.startswith("[Calculation_") else base_column(c) for c in columns]
    view = E(
        "view", None,
        E("datasources", None, E("datasource", {"caption": SOURCE_CAPTION, "name": SOURCE})),
        E("datasource-dependencies", {"datasource": SOURCE}, *dependencies, *instances),
        *view_parts,
        E("aggregation", {"value": "true"}),
    )
    pane = E(
        "pane", {"selection-relaxation-option": "selection-relaxation-allow"},
        E("view", None, E("breakdown", {"value": "auto"})),
        E("mark", {"class": mark}),
        E("encodings", None, *encodings),
        E("style", None, E("style-rule", {"element": "mark"}, *mark_style)),
    )
    return E(
        "worksheet", {"name": name},
        heading,
        E("table", None, view, E("style"), E("panes", None, pane),
          E("rows", text=rows) if rows else E("rows"),
          E("cols", text=cols) if cols else E("cols")),
        E("simple-id", {"uuid": guid("worksheet/" + name)}),
    )


def fmt(attr, value):
    return E("format", {"attr": attr, "value": value})


LABELS = [fmt("mark-labels-show", "true"), fmt("mark-labels-cull", "true")]


def suppliers_sheet():
    """A bar per supplier: its share of late deliveries, the worst on top"""
    supplier, supplier_i = instance("supplierName")
    share, share_i = instance(LATE_SHARE, "User")
    count, count_i = instance(DELIVERIES, "Sum")
    late, late_i = instance(LATE_COUNT, "Sum")
    return worksheet(
        SUPPLIERS,
        title(run("Share of late deliveries by supplier", bold="true")),
        [DELIVERIES, LATE_COUNT, LATE_SHARE, "supplierName"],
        [supplier_i, count_i, late_i, share_i],
        [E("computed-sort", {"column": field(supplier), "direction": "DESC", "using": field(share)})],
        "Bar",
        [E("text", {"column": field(share)}),
         E("tooltip", {"column": field(count)}),
         E("tooltip", {"column": field(late)})],
        [fmt("mark-color", LATE)] + LABELS,
        field(supplier), field(share),
    )


def weeks_sheet():
    """Deliveries by the week they arrived in, on time and late"""
    week, week_i = instance("weekStart")
    punctuality, punctuality_i = instance("punctuality")
    count, count_i = instance(DELIVERIES, "Sum")
    return worksheet(
        WEEKS,
        title(run("Deliveries by week: ", bold="true"),
              run("on time", bold="true", fontcolor=ON_TIME),
              run(" and ", bold="true"),
              run("late", bold="true", fontcolor=LATE)),
        [DELIVERIES, "punctuality", "supplierName", "weekStart"],
        [punctuality_i, week_i, count_i],
        [action_filter(), E("slices", None, E("column", text=field(ACTION_FILTER)))],
        "Bar",
        [E("color", {"column": field(punctuality)}), E("text", {"column": field(count)})],
        LABELS,
        field(count), field(week),
    )


def shipments_sheet():
    """The late deliveries one by one, the latest first, a bar for the days late"""
    committed, committed_i = instance("committedDay")
    arrived, arrived_i = instance("arrivedDay")
    supplier, supplier_i = instance("supplierName")
    shipment, shipment_i = instance("shipmentId")
    punctuality, punctuality_i = instance("punctuality")
    days, days_i = instance("daysLate", "Sum")
    only_late = E("filter", {"class": "categorical", "column": field(punctuality)},
                  E("groupfilter", {"function": "member", "level": punctuality, "member": '"Late"',
                                    "user:ui-domain": "database", "user:ui-enumeration": "inclusive",
                                    "user:ui-marker": "enumerate"}))
    return worksheet(
        SHIPMENTS,
        title(run("Late shipments, the latest first", bold="true")),
        ["arrivedDay", "committedDay", "daysLate", "punctuality", "shipmentId", "supplierName"],
        [arrived_i, committed_i, punctuality_i, shipment_i, supplier_i, days_i],
        [action_filter(),
         only_late,
         E("natural-sort", {"column": field(committed), "direction": "DESC"}),
         E("natural-sort", {"column": field(arrived), "direction": "DESC"}),
         E("slices", None,
           E("column", text=field(ACTION_FILTER)),
           E("column", text=field(punctuality)))],
        "Bar",
        [E("text", {"column": field(days)})],
        [fmt("mark-color", LATE)] + LABELS,
        "(%s / (%s / (%s / %s)))" % (field(committed), field(arrived), field(supplier), field(shipment)),
        field(days),
    )


def zone(attrs, *children, margin="4"):
    style = E("zone-style", None, fmt("border-color", "#000000"), fmt("border-style", "none"),
              fmt("border-width", "0"), fmt("margin", margin))
    return E("zone", attrs, *children, style)


def dashboard():
    """The three sheets on one page. Sizes are in 1/100000 of the page."""
    advice = ("Pick a supplier on the left: the weeks and the late shipments on the right narrow "
              "to it. Look at how late its trucks came and how often, then decide whom to call. "
              "A click on the same bar brings all suppliers back.")
    tiles = [
        zone({"h": "6000", "id": "2", "type-v2": "title", "w": "98400", "x": "800", "y": "1000"}),
        zone({"forceUpdate": "true", "h": "6000", "id": "3", "type-v2": "text",
              "w": "98400", "x": "800", "y": "7000"},
             E("formatted-text", None, run(advice))),
        zone({"h": "86000", "id": "4", "name": SUPPLIERS, "w": "39400", "x": "800", "y": "13000"}),
        zone({"h": "36000", "id": "5", "name": WEEKS, "w": "59000", "x": "40200", "y": "13000"}),
        zone({"h": "50000", "id": "6", "name": SHIPMENTS, "w": "59000", "x": "40200", "y": "49000"}),
    ]
    return E(
        "dashboard", {"name": DASHBOARD},
        E("style"),
        E("size", {"maxheight": "800", "maxwidth": "1280", "minheight": "800", "minwidth": "1280"}),
        E("zones", None,
          zone({"h": "100000", "id": "1", "type-v2": "layout-basic", "w": "100000", "x": "0", "y": "0"},
               *tiles, margin="8")),
        E("simple-id", {"uuid": guid("dashboard/" + DASHBOARD)}),
    )


def action():
    """A click on a supplier filters the two other sheets of the dashboard to it"""
    return E(
        "action", {"caption": "Pick a supplier", "name": ACTION},
        E("activation", {"auto-clear": "true", "type": "on-select"}),
        E("source", {"dashboard": DASHBOARD, "type": "sheet", "worksheet": SUPPLIERS}),
        E("command", {"command": "tsc:tsl-filter"},
          E("param", {"name": "exclude", "value": SUPPLIERS}),
          E("param", {"name": "special-fields", "value": "all"}),
          E("param", {"name": "target", "value": DASHBOARD})),
    )


def windows():
    def cards():
        return E(
            "cards", None,
            E("edge", {"name": "left"},
              E("strip", {"size": "160"},
                E("card", {"type": "pages"}), E("card", {"type": "filters"}), E("card", {"type": "marks"}))),
            E("edge", {"name": "top"},
              E("strip", {"size": "2147483647"}, E("card", {"type": "columns"})),
              E("strip", {"size": "2147483647"}, E("card", {"type": "rows"})),
              E("strip", {"size": "31"}, E("card", {"type": "title"}))),
        )

    def viewpoint(name, zoom):
        return E("viewpoint", {"name": name}, E("zoom", {"type": zoom}))

    return E(
        "windows", {"source-height": "30"},
        E("window", {"class": "dashboard", "maximized": "true", "name": DASHBOARD},
          E("viewpoints", None,
            viewpoint(SUPPLIERS, "entire-view"), viewpoint(WEEKS, "entire-view"),
            viewpoint(SHIPMENTS, "fit-width")),
          E("active", {"id": "-1"}),
          E("simple-id", {"uuid": guid("window/" + DASHBOARD)})),
        *[E("window", {"class": "worksheet", "name": name}, cards(),
            E("simple-id", {"uuid": guid("window/" + name)}))
          for name in (SUPPLIERS, WEEKS, SHIPMENTS)],
    )


def workbook():
    root = E(
        "workbook", {"original-version": FORMAT, "source-build": "0.0.0 (0000.0.0.0)",
                     "source-platform": "mac", "version": FORMAT,
                     "xmlns:user": "http://www.tableausoftware.com/xml/user"},
        E("document-format-change-manifest", None, *[E(feature) for feature in FEATURES]),
        E("preferences", None,
          E("preference", {"name": "ui.encoding.shelf.height", "value": "24"}),
          E("preference", {"name": "ui.shelf.height", "value": "26"})),
        E("datasources", None, datasource()),
        E("actions", None, action()),
        E("worksheets", None, suppliers_sheet(), weeks_sheet(), shipments_sheet()),
        E("dashboards", None, dashboard()),
        windows(),
    )
    out = ["<?xml version='1.0' encoding='utf-8' ?>", ""]
    root.write(out)
    return "\n".join(out) + "\n"


def main(arguments):
    text = workbook()
    if "--check" in arguments:
        if not WORKBOOK.exists() or WORKBOOK.read_text(encoding="utf-8") != text:
            print("%s is not what make_workbook.py writes" % WORKBOOK.name)
            return 1
        print("%s is what make_workbook.py writes" % WORKBOOK.name)
        return 0
    WORKBOOK.write_text(text, encoding="utf-8")
    print("wrote %s (%d bytes)" % (WORKBOOK, len(text.encode("utf-8"))))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
