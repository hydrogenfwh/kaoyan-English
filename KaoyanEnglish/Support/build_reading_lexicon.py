"""Build the bundled read-only reference from NLTK wordnet.zip (3.0) and ipa-dict/data/en_US.txt.
Usage: python3 Support/build_reading_lexicon.py wordnet.zip en_US.txt output.sqlite
"""
import sqlite3
import sys
from pathlib import Path
from zipfile import ZipFile

archive, phones, destination = map(Path, sys.argv[1:])
if destination.exists():
    raise SystemExit("Choose a new output path.")
with sqlite3.connect(destination) as db, ZipFile(archive) as wn:
    db.execute("CREATE TABLE pronunciation(term TEXT PRIMARY KEY, ipa TEXT NOT NULL) WITHOUT ROWID")
    db.execute("CREATE TABLE senses(term TEXT, pos TEXT, gloss TEXT NOT NULL, PRIMARY KEY(term,pos)) WITHOUT ROWID")
    db.execute("CREATE TABLE exceptions(term TEXT, pos TEXT, lemma TEXT, PRIMARY KEY(term,pos,lemma)) WITHOUT ROWID")
    db.execute("CREATE TABLE notices(source TEXT PRIMARY KEY, license TEXT)")
    db.execute("INSERT INTO notices VALUES (?,?)", ("WordNet 3.0", wn.read("wordnet/LICENSE").decode()))
    for line in phones.read_text().splitlines():
        term, ipa = line.split("\t", 1)
        db.execute("INSERT OR IGNORE INTO pronunciation VALUES (?,?)", (term.lower(), ipa))
    for pos in ("noun", "verb", "adj", "adv"):
        glosses = {}
        for line in wn.read("wordnet/data." + pos).decode().splitlines():
            if line.startswith(" "):
                continue
            definition = line.partition(" | ")[2].split('; "')[0].strip()
            glosses[line.split(maxsplit=1)[0]] = definition
        for line in wn.read("wordnet/index." + pos).decode().splitlines():
            if line.startswith(" "):
                continue
            parts = line.split()
            offsets = parts[-int(parts[2]):]
            term = parts[0].replace("_", " ")
            definitions = list(dict.fromkeys(glosses[key] for key in offsets[:2]))
            gloss = definitions[0] if len(definitions) == 1 else "\n".join(f"{i}. {v}" for i, v in enumerate(definitions, 1))
            db.execute("INSERT INTO senses VALUES (?,?,?)", (term, pos, gloss))
        for line in wn.read("wordnet/" + pos + ".exc").decode().splitlines():
            term, *lemmas = line.split()
            db.executemany("INSERT OR IGNORE INTO exceptions VALUES (?,?,?)",
                           [(term, pos, lemma) for lemma in lemmas])
    print("WordNet headwords:", db.execute("SELECT count(DISTINCT term) FROM senses").fetchone()[0])
    print("IPA entries:", db.execute("SELECT count(*) FROM pronunciation").fetchone()[0])
