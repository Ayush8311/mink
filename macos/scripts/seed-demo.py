#!/usr/bin/env python3
"""Fills a MINK database (made by a first launch with MINK_DATA_DIR) with synthetic data for
screenshots and profiling: 12 habits, ~1,000 check-ins over 120 days, 4 lists, 80 tasks.
Never point it at the real database. Usage: seed-demo.py <dir>/mink.sqlite"""
import random, sqlite3, sys, uuid, datetime as dt, time
random.seed(7)
db = sqlite3.connect(sys.argv[1])
db.executescript("DELETE FROM habits; DELETE FROM completions; DELETE FROM task_lists; DELETE FROM tasks;")
now = int(time.time() * 1000)
today = dt.date.today()
icons = ["sunrise","dumbbell","book","list","laptop","notebook","moon","water","walk","apple","leaf","brain"]
colors = ["amber","clay","ocean","sage","slate","plum","ocean","#3f7a52","rose","#9384bd","sage","#8a8379"]
names = ["Wake up early","Exercise","Read 20 pages","Plan the day","Deep work","Journal","Sleep by 11","Drink water","Walk 8k steps","Eat vegetables","Stretch","Meditate"]
schedules = [None,"1,3,5",None,"1,2,3,4,5",None,None,None,None,"0,6",None,"1,2,3,4,5",None]
habits = []
for i in range(12):
    hid = str(uuid.uuid4()); habits.append((hid, schedules[i]))
    start = (today - dt.timedelta(days=120)).isoformat()
    db.execute("INSERT INTO habits VALUES (?,?,?,?,?,?,?,?,0,?,1)", (hid, names[i], icons[i], None, colors[i], start, schedules[i], float(i), now))
n = 0
for hid, sched in habits:
    days = [int(x) for x in sched.split(",")] if sched else list(range(7))
    rate = random.uniform(0.45, 0.9)
    for back in range(1, 121):
        d = today - dt.timedelta(days=back)
        if (d.isoweekday() % 7) in days and random.random() < rate:
            db.execute("INSERT INTO completions VALUES (?,?,1,?,1)", (hid, d.isoformat(), now)); n += 1
lists = []
for i, name in enumerate(["Work","Errands","Home","Reading list"]):
    lid = str(uuid.uuid4()); lists.append(lid)
    db.execute("INSERT INTO task_lists (id, name, createdAt, position, deleted, updatedAt, dirty, color) VALUES (?,?,?,?,0,?,1,?)",
               (lid, name, now, float(i), now, ["#007aff", "#34c759", "#af52de", "#ff9500"][i]))
words = ["Email","Call","Review","Buy","Fix","Plan","Write","Book","Send","Clean","Read","Update","Prepare","Pay","Renew"]
things = ["the report","groceries","dentist","slides","the bike","quarterly notes","flight","invoice","garage","chapter 4","passport","budget","feedback","plants","insurance"]
for i in range(80):
    due = None; time_ = None
    r = random.random()
    if r < 0.25: due = today.isoformat()
    elif r < 0.55: due = (today + dt.timedelta(days=random.randint(-5, 20))).isoformat()
    if due and random.random() < 0.4: time_ = f"{random.randint(7,21):02d}:{random.choice(['00','15','30','45'])}"
    done = now - random.randint(0, 30) * 3600_000 if random.random() < 0.2 else None
    lid = random.choice(lists) if random.random() < 0.6 else None
    pr = random.choice([None, None, "low", "medium", "high"])
    notes = "Remember the attachment." if random.random() < 0.15 else ""
    db.execute("INSERT INTO tasks VALUES (?,?,?,?,?,?,?,?,?,?,0,?,1)", (str(uuid.uuid4()), lid, f"{random.choice(words)} {random.choice(things)}", notes, due, time_, pr, done, now - i, float(i), now))
db.execute("INSERT OR REPLACE INTO settings VALUES ('taskRetention','\"never\"',?,1)", (now,))
db.execute("INSERT OR REPLACE INTO meta VALUES ('pristine','false')")
db.commit()
print(f"seeded 12 habits, {n} check-ins, 4 lists, 80 tasks")
