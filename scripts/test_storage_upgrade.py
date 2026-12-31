"""Restore 04f286a database + file snapshots, migrate twice and rehearse rollback.

Run from the project root after building kchat-server. Requires the pinned commit
in the local Git history. Only synthetic data and disposable loopback services
are used. Rollback checks the old DB and object contract, without running an old
server binary against the migrated database.
"""
from contextlib import closing, contextmanager, ExitStack
import hashlib
from http.client import HTTPConnection
import json
import os
from pathlib import Path
import re
import secrets
import shutil
import sqlite3
import subprocess
import tempfile
import time
from urllib.parse import quote

from live_fixtures import base, child, free_port, loopback, postgres_cluster, ready, require, root, run
from test_storage_matrix import kfs_store


REVISION = "04f286a5b7925edc5a6514590bcb4caa0ab861e7"
HISTORY = "history.bin"
ORIGINAL = b"\x00KChat\xff legacy file\r\n"
CURRENT = "current.bin"
NEW_BYTES = b"\x00KChat\x01 new file\r\n"
LEGACY_ROW = [HISTORY, "kchat", "alice", "", "application/octet-stream", str(len(ORIGINAL)), "1700000000000"]


def old_schema():
    # The baseline's own CREATEs, follow-up migrations and indexes, not the
    # current schema with three columns dropped. No fetch on shallow clones.
    source = run(["git", "--no-replace-objects", "show", REVISION + ":server/infrastructure/schema.k"],
                 env=dict(base, GIT_NO_LAZY_FETCH="1"), text=True, stdout=subprocess.PIPE).stdout
    statements = re.findall(r'ddl\.append\("(CREATE .+;)"\);', source)
    columns = re.findall(r'add_column_if_missing\(db, "(\w+)", "(\w+)", "(\w+)", "([^"]+)"\);', source)
    indexes = re.findall(r'db_exec\(db, "(CREATE (?:UNIQUE )?INDEX .+)"\);', source)
    require((len(statements), len(columns), len(indexes)) == (62, 5, 14), "Incomplete legacy schema")
    for table, column, kind, default in columns:
        create = next(s for s in statements if s.startswith("CREATE TABLE IF NOT EXISTS " + table + " ("))
        if not re.search(r"\b" + column + r"\b", create):
            statements.append(f"ALTER TABLE {table} ADD COLUMN {column} {kind} NOT NULL DEFAULT {default};")
    return "\n".join(statements + [index + ";" for index in indexes])


class Databases:
    def __init__(self, folder, cluster):
        self.folder = folder
        self.pg = None
        if cluster:
            user, port, password = cluster
            self.pg = dict(base, PGHOST=loopback, PGPORT=str(port), PGUSER=user, PGPASSWORD=password)
            self.prefix = f"postgresql://{user}:{password}@{loopback}:{port}/"
            paths = [os.getenv("PG_BIN"), "/opt/homebrew/opt/postgresql@16/bin",
                     "/usr/local/opt/postgresql@16/bin", "/usr/lib/postgresql/16/bin"]
            self.bin = next((Path(p) for p in paths if p and (Path(p) / "pg_dump").is_file()), Path(""))

    def url(self, name):
        return self.prefix + name if self.pg else str(self.folder / (name + ".db"))

    def sql(self, name, statement, *, write=False):
        if self.pg:
            result = run([self.bin / "psql", "-XAt", "-F", "|", "-v", "ON_ERROR_STOP=1", "-d", name],
                         env=self.pg, cwd=self.folder, input=statement, text=True, stdout=subprocess.PIPE)
            return [row.split("|") for row in result.stdout.splitlines()]
        with closing(sqlite3.connect(self.url(name))) as db:
            if write:
                db.executescript(statement)
            else:
                return [list(map(str, row)) for row in db.execute(statement)]

    def backup(self, schema, app_secret):
        # Match 04f286a's db_dialect::translate_ddl_for_pg.
        if self.pg:
            run([self.bin / "createdb", "baseline"], env=self.pg, cwd=self.folder)
            schema = schema.replace("INTEGER PRIMARY KEY AUTOINCREMENT", "BIGSERIAL PRIMARY KEY")
            schema = schema.replace("INTEGER", "BIGINT")
        self.sql("baseline", schema + f"""
INSERT INTO apps(app_key,app_name,app_secret,app_secure_key,created_time,updated_time)
VALUES('kchat','Upgrade fixture','{app_secret}','{secrets.token_hex(8)}',1,1);
INSERT INTO users(app_key,user_id,nickname,created_time,updated_time) VALUES('kchat','alice','Alice',1,1);
INSERT INTO local_files(file_id,app_key,uploader_id,size_bytes,created_time)
VALUES('{HISTORY}','kchat','alice',{len(ORIGINAL)},1700000000000);
""", write=True)
        self.legacy("baseline")
        if self.pg:
            run([self.bin / "pg_dump", "-Fc", "-f", "backup.dump", "baseline"], env=self.pg, cwd=self.folder)
        else:
            with closing(sqlite3.connect(self.url("baseline"))) as db, \
                    closing(sqlite3.connect(self.url("backup"))) as snapshot:
                db.backup(snapshot)

    def restore(self, name):
        if self.pg:
            run([self.bin / "createdb", name], env=self.pg, cwd=self.folder)
            run([self.bin / "pg_restore", "--exit-on-error", "-d", name, "backup.dump"],
                env=self.pg, cwd=self.folder)
        else:
            shutil.copyfile(self.url("backup"), self.url(name))
        self.legacy(name)

    def legacy(self, name):
        require(self.sql(name, "SELECT * FROM local_files") == [LEGACY_ROW], "Expected original seven-column row")
        require(self.sql(name, "SELECT COUNT(*) FROM user_sessions") == [["0"]], "Unexpected post-backup sessions")

    def migrated(self, store, uploaded):
        rows = self.sql("upgraded", "SELECT * FROM local_files ORDER BY file_id DESC")
        require(len(rows) == 1 + int(uploaded) and rows[0] == LEGACY_ROW + ["ready", "", ""],
                "Migration changed legacy metadata or did not publish the old row")
        if uploaded:
            expected = [CURRENT, "kchat", "alice", "", "application/octet-stream", str(len(NEW_BYTES))]
            require(rows[1][:6] == expected and int(rows[1][6]) > 0 and
                    rows[1][7:] == ["ready", store, hashlib.sha256(NEW_BYTES).hexdigest()],
                    "Invalid metadata for new upload")


def object_request(env, name, source=None, *, missing=False):
    # 04f286a kfs_store::put_file scope and object_key layout.
    key = f"kchat/{b'kchat'.hex()}/{b'file:alice'.hex()}/file:{name}"
    url = env["KCHAT_KFS_ENDPOINT"] + "/" + env["KCHAT_KFS_BUCKET"]
    if name:
        url += "/" + quote(key)
    auth = env["KCHAT_KFS_ACCESS_KEY"] + ":" + env["KCHAT_KFS_SECRET_KEY"]
    args = ["curl", "-q", "-sS", "--max-time", "10", "--aws-sigv4", "aws:amz:us-east-1:s3", "-K", "-"]
    if missing:
        args.extend(["--output", os.devnull, "--write-out", "%{http_code}"])
    else:
        args.append("--fail")
    if source:
        args.extend(["--upload-file", source])
    elif not name:
        args.extend(["-X", "PUT"])
    result = run([*args, url], input=f'user = "{auth}"\n'.encode(), stdout=subprocess.PIPE).stdout
    if missing:
        require(result == b"404", "New object was not absent after rollback")
    return result


def read_object(folder, env, name):
    if "KCHAT_KFS_BUCKET" in env:
        return object_request(env, name)
    return (folder / "data/files" / name).read_bytes()


def restore_objects(folder, snapshot, env):
    folder.mkdir()
    if "KCHAT_KFS_BUCKET" in env:
        env = dict(env, KCHAT_KFS_BUCKET=env["KCHAT_KFS_BUCKET"] + "-" + folder.name)
        object_request(env, "")
        object_request(env, HISTORY, snapshot)
    else:
        shutil.copytree(snapshot.parent, folder / "data/files")
    require(read_object(folder, env, HISTORY) == ORIGINAL, "Restored old object mismatch")
    return env


def request(port, path, headers=None, body=None, expected=200):
    with closing(HTTPConnection(loopback, port, timeout=8)) as client:
        client.request("GET" if body is None else "POST", path, body=body, headers=headers or {})
        response = client.getresponse()
        require(response.status == expected, f"{path}: expected {expected}, received {response.status}")
        return response.read()


@contextmanager
def services(folder, env, phase):
    connect = free_port()
    api = free_port()
    while api == connect:
        api = free_port()
    binary = folder.parent.parent / "kchat-server"
    with ExitStack() as stack:
        for role, port, options in [
            ("connect", connect, ["--api-url", f"http://{loopback}:{api}", "--gateway-port", str(connect)]),
            ("api", api, ["--ws-internal", f"http://{loopback}:{connect}"]),
        ]:
            proc = stack.enter_context(child([binary, role, "--host", loopback, "--port", str(port), *options],
                                             folder, phase + "-" + role, env=env))

            def listening():
                try:
                    return json.loads(request(port, "/health"))["service"] == "kchat-" + role
                except OSError:
                    return False

            ready(proc, listening, role)
        yield connect, api


def login(api, secret, user):
    nonce, stamp = secrets.token_hex(8), str(int(time.time() * 1000))
    headers = {"Content-Type": "application/json", "x-kchat-app": "kchat", "x-kchat-nonce": nonce,
               "x-kchat-timestamp": stamp, "x-kchat-signature": hashlib.sha1((secret + nonce + stamp).encode()).hexdigest()}
    payload = json.dumps(dict(user_id=user)).encode()
    response = json.loads(request(api, "/kchat/api/users/register", headers, payload))
    require(response["code"] == 0 and response["data"]["user_id"] == user, "Temporary registration failed")
    return {"x-kchat-app": "kchat", "Authorization": response["data"]["token"],
            "Content-Type": "application/octet-stream"}


def immutable(port, owner, other, name, original):
    url = "/kchat/files/" + name
    require(request(port, url, owner) == original, "Readback mismatch")
    request(port, url, other, expected=404)
    for user, body in [(owner, original), (owner, bytes(len(original))), (other, NEW_BYTES)]:
        reply = request(port, "/kchat/files/upload?id=" + name, user, body, 409)
        require(json.loads(reply)["code"] == 15003, "Wrong conflict code")
    require(request(port, url, owner) == original, "Rejected upload changed original")


def suite(folder, schema, database, store):
    label = database + " + " + store
    print("Starting", label)
    with ExitStack() as stack:
        cluster = stack.enter_context(postgres_cluster(folder)) if database == "postgres" else None
        db = Databases(folder, cluster)
        secret = secrets.token_hex(8)
        db.backup(schema, secret)
        env = dict(base)
        files = folder / "baseline/data/files"
        files.mkdir(parents=True)
        (files / HISTORY).write_bytes(ORIGINAL)
        if store == "kfs":
            stack.enter_context(kfs_store(folder, env))
            object_request(env, HISTORY, files / HISTORY)
        else:
            env["KCHAT_STORAGE_BACKEND"] = "local"
        snapshot = folder / "backup/data/files" / HISTORY
        snapshot.parent.mkdir(parents=True)
        snapshot.write_bytes(read_object(folder / "baseline", env, HISTORY))
        db.restore("upgraded")
        work = folder / "upgraded"
        service_env = restore_objects(work, snapshot, dict(env, KCHAT_DATABASE_URL=db.url("upgraded")))
        print("  Restored legacy database and matching object from backup")
        with services(work, service_env, "upgrade") as (port, api):
            db.migrated(store, False)
            owner, other = login(api, secret, "alice"), login(api, secret, "bob")
            immutable(port, owner, other, HISTORY, ORIGINAL)
            reply = request(port, "/kchat/files/upload?id=" + CURRENT, owner, NEW_BYTES)
            require(json.loads(reply)["data"]["file_id"] == CURRENT, "New upload failed")
            db.migrated(store, True)
        print("  Legacy read, duplicate refusal and new publication passed")
        with services(work, service_env, "restart") as (port, _):
            immutable(port, owner, other, HISTORY, ORIGINAL)
            immutable(port, owner, other, CURRENT, NEW_BYTES)
            db.migrated(store, True)
        require(read_object(work, service_env, HISTORY) == ORIGINAL and
                read_object(work, service_env, CURRENT) == NEW_BYTES, "Backing store mismatch")
        print("  Restart preserved both files and sessions")
        # Roll back only when all writers are stopped. Restore into fresh
        # destinations, retaining the upgraded state for diagnostics.
        db.restore("rollback")
        rolled_back = folder / "rollback"
        rollback_env = restore_objects(rolled_back, snapshot, env)
        require(db.sql("rollback", f"SELECT app_key,uploader_id FROM local_files WHERE file_id='{HISTORY}'") ==
                [["kchat", "alice"]], "Legacy ownership lookup failed")
        require(read_object(rolled_back, rollback_env, HISTORY) == ORIGINAL, "Rollback read failed")
        if store == "local":
            require(not (rolled_back / "data/files" / CURRENT).exists(), "New data found in old backup")
        else:
            require(not (work / "data/files").exists(), "Unexpected local fallback")
            object_request(rollback_env, CURRENT, missing=True)
    print("PASS", label, "upgrade, restart, old snapshot rollback")


if __name__ == "__main__":
    os.umask(0o077)
    ddl = old_schema()
    with tempfile.TemporaryDirectory(prefix="kchat-upgrade-", dir="/tmp") as tmp:
        binary = Path(tmp) / "kchat-server"
        shutil.copy2(root / "build/kchat-server", binary)
        print("Schema", REVISION, "server SHA-256", hashlib.sha256(binary.read_bytes()).hexdigest())
        for db_name in ("sqlite", "postgres"):
            for backend in ("local", "kfs"):
                with tempfile.TemporaryDirectory(dir=tmp) as directory:
                    suite(Path(directory), ddl, db_name, backend)
