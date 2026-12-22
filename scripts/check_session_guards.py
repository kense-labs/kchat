#!/usr/bin/env python3
"""Check the SQLite admission predicates used by the KChat session repository.

The source digest covers the three complete repository functions, including
binding, read errors and RETURNING handling. The proof concerns row selection
only. SQLite columns are NOT NULL. Strings are opaque equality classes and
timestamps are integers. WAL integration tests exercise the actual statements.
"""

import hashlib
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "server/infrastructure/chat_repo.k"
# Only update after reviewing source changes and rerunning WAL and live tests.
REVIEWED = "1d6adafe9cd86fc005a0148493c8f4e3045416cf60c9076d725d103aaa41c121"
OPERATIONS = ("session_expiry", "rotate_session_token", "revoke_session_by_hash")
MUTATIONS = (
    ("token_hash = ?", "token_hash != ?"),
    ("revoked = 0", "revoked != 0"),
    ("expires_time > ?", "expires_time >= ?"),
)
DECLARATIONS = """
(set-logic QF_LIA)
(declare-const row_app_key Int)
(declare-const row_user_id Int)
(declare-const row_session_id Int)
(declare-const row_token_hash Int)
(declare-const row_revoked Int)
(declare-const row_expires_time Int)
(declare-const app_key Int)
(declare-const user_id Int)
(declare-const session_id Int)
(declare-const token_hash Int)
(declare-const old_hash Int)
(declare-const now Int)
"""


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def read_operations():
    source = SOURCE.read_text(encoding="utf-8")
    extracted = {}
    for name in OPERATIONS:
        matches = re.findall(rf"^fn {name}\(.*?^\}}", source, re.MULTILINE | re.DOTALL)
        require(len(matches) == 1, f"missing or ambiguous function {name}")
        extracted[name] = matches[0]
    digest = hashlib.sha256("\n".join(extracted.values()).encode()).hexdigest()
    require(digest == REVIEWED, f"session source changed, review required (SHA-256 {digest})")
    return extracted


def predicate(body):
    statements = re.findall(r'let st, err = kboot_orm::db_prepare\(db,\s*"([^"]+)"\);', body)
    require(len(statements) == 1, "expected one guarded SQL statement")
    sql = statements[0]
    require("user_sessions" in sql and sql.count(" WHERE ") == 1, f"unexpected SQL {sql}")
    prefix, condition = sql.split(" WHERE ")
    condition = condition.removesuffix(" RETURNING session_id")
    binds = re.findall(r"sqlite_bind_(?:int|text)\(st, (\d+), (\w+)\)", body)
    require([int(idx) for idx, _ in binds] == list(range(1, sql.count("?") + 1)),
            "unrecognized, missing or duplicate parameter")
    args = iter(value for _, value in binds[prefix.count("?"):])
    terms = []
    for clause in condition.split(" AND "):
        match = re.fullmatch(r"(\w+) (=|!=|>|>=) (\?|0)", clause)
        require(match, f"unsupported SQL predicate {clause}")
        column, operator, value = match.groups()
        if value == "?":
            value = next(args)
        if operator == "!=":
            operator = "distinct"
        terms.append(f"({operator} row_{column} {value})")
    return "(and " + " ".join(terms) + ")"


def check(name, body, mutation=None):
    credential = "old_hash" if name == "rotate_session_token" else "token_hash"
    allowed = f"""(and (= row_app_key app_key) (= row_user_id user_id)
        (= row_session_id session_id) (= row_token_hash {credential})
        (= row_revoked 0) (> row_expires_time now))"""
    if mutation is None:
        # Prove exact agreement in both directions, so denying every row also fails.
        query = f"(assert (xor {predicate(body)} {allowed}))\n(check-sat)"
    else:
        before, after = mutation
        prefix, guard = body.split(" WHERE ", 1)
        require(before in guard, f"mutation target missing: {before}")
        mutant = prefix + " WHERE " + guard.replace(before, after, 1)
        query = f"(assert (and {predicate(mutant)} (not {allowed})))\n(check-sat)\n(get-model)"
    result = subprocess.run(["z3", "-in", "-smt2"], input=DECLARATIONS + query,
                            capture_output=True, text=True, timeout=15, check=True)
    answer = result.stdout.strip()
    require(not result.stderr and "(error" not in answer, result.stderr or answer)
    if mutation is None:
        require(answer == "unsat", f"{name} expected unsat, got {answer}")
        print(f"PASS {name} equivalence unsat")
    else:
        require(answer.startswith("sat\n") and "(define-fun row_" in answer, answer)
        print(f"PASS {name} mutant {mutation[1]} sat")


if __name__ == "__main__":
    for op, function in read_operations().items():
        check(op, function)
        for change in MUTATIONS:
            check(op, function, change)
