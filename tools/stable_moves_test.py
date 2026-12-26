#!/usr/bin/env python3
"""Proves on a real MariaDB that the Journal stable never loses a pet (src/JournalTofuCollectStable.cpp).

It reads the statements of MoveTransaction from the C++ file itself, runs every kind of move against the core's own tables, and kills the database server (SIGKILL) after each statement, before the commit, and right after it. After each restart every pet must be in exactly one of character_pet and the Journal stable, whole, with its abilities and talents. It also runs the pet cleanup mod-playerbots does at every server start, and the moves that must change nothing.

Run: python3 -I tools/stable_moves_test.py --core <AzerothCore's data/sql> (needs mariadbd, mariadb-install-db, and pip install pymysql); expected: stable moves test OK.
"""

import argparse
import re
import shutil
import signal
import subprocess
import tempfile
import time
from pathlib import Path

import pymysql

CPP = Path("src/JournalTofuCollectStable.cpp")
TABLES = Path("data/sql/db-characters/updates/mod_forever_journal_tofu_stable_2026_12_26_01.sql")
OWNER, OTHER = 7, 8
SPELLS = {pet: [(17253, 193), (61682, 1), (53180 + pet, 129)] for pet in range(1, 40)}

# RandomPlayerbotMgr's constructor, and RandomPlayerbotFactory when it deletes its accounts.
CLEANUP = [
    "DELETE FROM character_pet WHERE owner NOT IN (SELECT guid FROM characters)",
    "DELETE FROM pet_aura WHERE guid NOT IN (SELECT id FROM character_pet)",
    "DELETE FROM pet_spell WHERE guid NOT IN (SELECT id FROM character_pet)",
    "DELETE FROM pet_spell_cooldown WHERE guid NOT IN (SELECT id FROM character_pet)",
]


def statements():
    """{"in": [(sql, argument names)], "out": [...]} as MoveTransaction has them."""
    source = CPP.read_text(encoding="utf8")
    columns = re.search(r'#define STABLE_COLUMNS "([^"]*)"', source).group(1)
    out = {}
    for part in ("in", "out"):
        block = source.split(f"// [{part}]")[1].split(f"// [/{part}]")[0]
        lines = [line.strip() for line in block.splitlines() if "trans->Append" in line]
        assert len(lines) == block.count(";\n"), "a statement of MoveTransaction is not on one line"
        out[part] = []
        for line in lines:
            body = re.fullmatch(r"trans->Append\(Acore::StringFormat\((.*)\)\);", line).group(1)
            text, names = re.fullmatch(r'("(?:.*)"), ([\w, ]+)', body).groups()
            sql = re.sub(r'" STABLE_COLUMNS "', lambda _: columns, text)[1:-1]
            out[part].append((sql, names.split(", ")))
    return out


PARTS = statements()


def move(owner, pet_in=0, pet_out=0, number=0, slot=0):
    values = {"owner": owner, "in": pet_in, "out": pet_out, "number": number, "slot": slot, "taken": "(x.`slot` = 0 OR x.`slot` > 4)" if slot > 4 else f"x.`slot` = {slot}"}
    parts = (["in"] if pet_in else []) + (["out"] if pet_out else [])
    return [sql.format(*[values[n] for n in names]) for part in parts for sql, names in PARTS[part]]


class Server:
    def __init__(self):
        self.dir = Path(tempfile.mkdtemp(prefix="stable_test_"))
        subprocess.run(["mariadb-install-db", "--no-defaults", f"--datadir={self.dir}/data", "--auth-root-authentication-method=normal", "--user=root"], check=True, capture_output=True)
        self.start()

    def start(self):
        self.process = subprocess.Popen(["mariadbd", "--no-defaults", f"--datadir={self.dir}/data", f"--socket={self.dir}/s", "--skip-networking", "--user=root", "--innodb-buffer-pool-size=16M"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        for _ in range(200):
            try:
                self.connect().close()
                return
            except pymysql.err.OperationalError:
                time.sleep(0.05)
        raise SystemExit("mariadbd did not start")

    def connect(self, database=None):
        return pymysql.connect(unix_socket=f"{self.dir}/s", user="root", database=database, autocommit=True, client_flag=pymysql.constants.CLIENT.MULTI_STATEMENTS)

    def kill(self):
        self.process.send_signal(signal.SIGKILL)
        self.process.wait()

    def close(self):
        self.kill()
        shutil.rmtree(self.dir)


def run(connection, sql):
    with connection.cursor() as cursor:
        cursor.execute(sql)
        rows = cursor.fetchall()
        while cursor.nextset():
            pass
        return rows


def script(connection, path):
    text = path.read_text(encoding="utf8")
    run(connection, "\n".join(line for line in text.splitlines() if not line.startswith("--")))


def seed(connection, core):
    """The hunter has pet 1 (dismissed by the save the core makes first), 2 to 5 in slots 1 to 4, and 11 and 12 in the Journal stable."""
    run(connection, "DROP DATABASE IF EXISTS c; CREATE DATABASE c CHARACTER SET utf8mb4; USE c")
    for name in ("character_pet", "pet_spell", "pet_aura", "pet_spell_cooldown"):
        script(connection, core / "base/db_characters" / f"{name}.sql")
    script(connection, TABLES)
    script(connection, TABLES)  # runs again without harm
    run(connection, f"CREATE TABLE characters (guid INT UNSIGNED PRIMARY KEY); INSERT INTO characters VALUES ({OWNER}), ({OTHER})")
    for pet, slot in ((1, 100), (2, 1), (3, 2), (4, 3), (5, 4)):
        run(connection, f"INSERT INTO character_pet (id, entry, owner, modelid, CreatedBySpell, PetType, level, exp, Reactstate, name, renamed, slot, curhealth, curmana, curhappiness, savetime, abdata) VALUES ({pet}, {100 + pet}, {OWNER}, {200 + pet}, 1515, 1, {60 + pet}, {pet}, 1, 'Pét {pet}', 1, {slot}, 50, 1, 9, 77, 'bar {pet}')")
    run(connection, f"INSERT INTO character_pet (id, entry, owner, PetType, slot, name) VALUES (20, 120, {OTHER}, 1, 0, 'Theirs')")
    for pet in (11, 12):
        run(connection, f"INSERT INTO mod_forever_journal_tofu_stable_pet (id, entry, owner, modelid, CreatedBySpell, PetType, level, exp, Reactstate, name, renamed, curhealth, curmana, curhappiness, savetime, abdata, stored) VALUES ({pet}, {100 + pet}, {OWNER}, {200 + pet}, 1515, 1, {60 + pet}, {pet}, 1, 'Pét {pet}', 1, 50, 1, 9, 77, 'bar {pet}', 5)")
    for pet in (1, 2, 3, 4, 5, 20):
        for spell, active in SPELLS[pet]:
            run(connection, f"INSERT INTO pet_spell VALUES ({pet}, {spell}, {active})")
    for pet in (11, 12):
        for spell, active in SPELLS[pet]:
            run(connection, f"INSERT INTO mod_forever_journal_tofu_stable_spell VALUES ({pet}, {spell}, {active})")


COPIED = "entry, modelid, CreatedBySpell, PetType, level, exp, Reactstate, name, renamed, curhealth, curmana, curhappiness, savetime, abdata"


def homes(connection):
    """{creature entry: (home, number)}: the entry names a pet here, whatever its number. Fails when a pet is in two places, in none, or not whole."""
    out = {}
    for table, spells, key, home in (("character_pet", "pet_spell", "guid", "slot"), ("mod_forever_journal_tofu_stable_pet", "mod_forever_journal_tofu_stable_spell", "pet", "'J'")):
        for row in run(connection, f"SELECT id, {home}, {COPIED} FROM {table} WHERE owner = {OWNER}"):
            number, where, copied = row[0], row[1], row[2:]
            pet = copied[0] - 100
            assert pet not in out, f"pet {pet} is in two places"
            assert copied == (100 + pet, 200 + pet, 1515, 1, 60 + pet, pet, 1, f"Pét {pet}", 1, 50, 1, 9, 77, f"bar {pet}"), f"pet {pet} changed: {copied}"
            known = sorted(run(connection, f"SELECT spell, active FROM {spells} WHERE {key} = {number}"))
            assert known == sorted(SPELLS[pet]), f"pet {pet} lost abilities: {known}"
            out[pet] = (where if where == "J" else int(where), number)
    assert sorted(out) == [1, 2, 3, 4, 5, 11, 12], f"pets left: {sorted(out)}"
    assert run(connection, f"SELECT COUNT(*) FROM character_pet p JOIN pet_spell s ON s.guid = p.id WHERE p.owner = {OTHER}")[0][0] == len(SPELLS[20]), "another player's pet changed"
    return out


START = {1: (100, 1), 2: (1, 2), 3: (2, 3), 4: (3, 4), 5: (4, 5), 11: ("J", 11), 12: ("J", 12)}

# name: (move, what changes)
MOVES = {
    "store the active pet": (dict(pet_in=1), {1: ("J", 1)}),
    "store from a stable slot": (dict(pet_in=3), {3: ("J", 3)}),
    "swap the active pet with a stored one, stable full": (dict(pet_in=1, pet_out=11, number=11, slot=100), {1: ("J", 1), 11: (100, 11)}),
    "swap a stable slot with a stored one, stable full": (dict(pet_in=4, pet_out=12, number=12, slot=3), {4: ("J", 4), 12: (3, 12)}),
    "swap, and the stored pet's number is taken": (dict(pet_in=1, pet_out=11, number=30, slot=100), {1: ("J", 1), 11: (100, 30)}),
}


def attempt(connection, sqls):
    """One transaction the way the core runs it: any error rolls all of it back."""
    run(connection, "START TRANSACTION")
    try:
        for sql in sqls:
            run(connection, sql)
        run(connection, "COMMIT")
        return True
    except pymysql.err.MySQLError:
        run(connection, "ROLLBACK")
        return False


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--core", type=Path, required=True)
    core = p.parse_args().core
    server = Server()
    kills = 0
    try:
        for name, (kind, change) in MOVES.items():
            sqls = move(OWNER, **kind)
            after = {**START, **change}
            for stop in range(len(sqls) + 2):  # after so many statements; the last one is after the commit
                connection = server.connect()
                seed(connection, core)
                assert homes(connection) == START
                committed = stop > len(sqls)
                run(connection, "START TRANSACTION")
                for sql in sqls[:stop]:
                    run(connection, sql)
                if committed:
                    run(connection, "COMMIT")
                server.kill()
                kills += 1
                server.start()
                connection = server.connect("c")
                got = homes(connection)
                assert got == (after if committed else START), f"{name}, killed after {stop}: {got}"
                for sql in CLEANUP:
                    run(connection, sql)
                assert homes(connection) == got, f"{name}: the playerbots cleanup changed a pet"
                connection.close()
            print(f"{name}: killed at {len(sqls) + 2} points, every pet whole")

        # Moves that must change nothing, and taking a pet out to an empty place.
        connection = server.connect()
        for name, kind in {
            "slot taken": dict(pet_out=11, number=11, slot=2),
            "a pet is already outside": dict(pet_out=11, number=11, slot=100),
            "number taken by another player": dict(pet_in=1, pet_out=11, number=20, slot=100),
            "a pet that isn't there": dict(pet_in=39),
            "another player's pet": dict(pet_in=20),
        }.items():
            seed(connection, core)
            attempt(connection, move(OWNER, **kind))
            assert homes(connection) == START, name
        seed(connection, core)
        attempt(connection, move(OTHER, pet_out=11, number=11, slot=2))
        assert homes(connection) == START, "another player took a pet out"
        seed(connection, core)
        assert attempt(connection, move(OWNER, pet_in=2)) and attempt(connection, move(OWNER, pet_out=12, number=12, slot=1))
        assert homes(connection) == {**START, 2: ("J", 2), 12: (1, 12)}, "taking out to a free slot"
        # A pet of another kind (a warlock's or a death knight's) never goes in.
        seed(connection, core)
        run(connection, "UPDATE character_pet SET PetType = 0 WHERE id = 3")
        attempt(connection, move(OWNER, pet_in=3))
        assert run(connection, "SELECT COUNT(*) FROM character_pet WHERE id = 3")[0][0] == 1 and run(connection, "SELECT COUNT(*) FROM pet_spell WHERE guid = 3")[0][0] == 3, "a summoned pet went in"
        # In and out a hundred times.
        seed(connection, core)
        for _ in range(50):
            assert attempt(connection, move(OWNER, pet_in=1, pet_out=11, number=11, slot=100)) and attempt(connection, move(OWNER, pet_in=11, pet_out=1, number=1, slot=100))
        assert homes(connection) == START, "a hundred swaps"
        connection.close()
    finally:
        server.close()
    print(f"stable moves test OK ({kills} kills)")


main()
