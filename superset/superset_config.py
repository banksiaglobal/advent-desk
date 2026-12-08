"""Settings of the Superset that scripts/superset.sh starts.

Everything else is Superset's default: its own data in a SQLite file in its
volume, the secret key from SUPERSET_SECRET_KEY, one server process.
"""
from sqlglot.dialects.tsql import TSQL


class IRIS(TSQL):
    """How Superset reads the SQL it is about to send to IRIS.

    Superset parses every statement first, and it has no parser for IRIS. The
    dialect for IRIS writes a row limit as SELECT TOP n, which the default
    parser refuses. The parser of SQL Server knows TOP; IRIS quotes names with
    double quotes only. Good for the SQL Superset writes itself. What only
    IRIS has (%EXACT, {fn ...}) does not pass it, and is in the views already.
    """

    class Tokenizer(TSQL.Tokenizer):
        IDENTIFIERS = ['"']


# Superset has no engine class for IRIS and treats it as its "base" engine. This
# Superset reads nothing but IRIS, so the parser of the base engine is the one above.
SQLGLOT_DIALECTS_EXTENSIONS = {"base": IRIS}
