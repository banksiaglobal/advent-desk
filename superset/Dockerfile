# Apache Superset with the SQLAlchemy dialect of InterSystems IRIS and the
# Advent Desk dashboard. Started by scripts/superset.sh, next to the stack.
FROM apache/superset:6.1.0

USER root
# 0.18.1 is the last release that talks to IRIS over plain SQL. From 0.19 on the
# dialect asks IRIS for its version through the Native API, and the account of a
# BI tool would need the right to run any class method for that.
RUN . /app/.venv/bin/activate && uv pip install --no-cache sqlalchemy-iris==0.18.1

COPY --chown=superset:superset superset_config.py /app/pythonpath/superset_config.py
COPY --chown=superset:superset --chmod=755 start.sh /app/advent-desk/start.sh
COPY --chown=superset:superset dashboard /app/advent-desk/dashboard
USER superset

CMD ["/app/advent-desk/start.sh"]
