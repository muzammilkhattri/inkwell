#!/usr/bin/env python3
"""Seeds a throwaway Inkwell home with the demo mailbox used for design screenshots.

    python3 scripts/seed_demo.py /tmp/ink-demo
    INKWELL_HOME=/tmp/ink-demo INKWELL_SNAPSHOT=/tmp/shot INKWELL_APPEARANCE=light .build/release/Inkwell
"""
import json, os, sqlite3, sys, time, uuid
from email.utils import formatdate

home = sys.argv[1] if len(sys.argv) > 1 else "/tmp/ink-demo"
os.makedirs(home, exist_ok=True)
for f in ("mail.sqlite", "mail.sqlite-wal", "mail.sqlite-shm"):
    try: os.remove(os.path.join(home, f))
    except FileNotFoundError: pass

def account(label, email, color, style):
    return dict(id=str(uuid.uuid5(uuid.NAMESPACE_DNS, email)).upper(), label=label, displayName="Jonas Weber", email=email, username=email,
                colorHex=color, imapHost="imap.example.invalid", imapPort=993, smtpHost="smtp.example.invalid", smtpPort=465,
                smtpSecurity="ssl", signature="", signatureOnReplies=True, aliases=[], style=style, enabled=True, notify=False,
                archiveFolder="Archive", sentFolder="Sent", draftsFolder="Drafts", trashFolder="Trash", spamFolder="Spam")

P = account("Personal", "jonas@icloud.com", "#4F7CFF", "chat")
W = account("Work", "jonas@northwind.co", "#8E5CF5", "chat")
S = account("Studio", "hello@jonas.studio", "#FF9F0A", "classic")
json.dump(dict(accounts=[P, W, S], appearance="system", accentHex="#0A84FF", markReadOnOpen=False, notificationsEnabled=False, playSounds=False, signInPopup=False),
          open(os.path.join(home, "settings.json"), "w"), indent=1)

now = time.time()
H, D = 3600, 86400
# (account, thread, from_me, from_name, from_email, subject, body, age_s, seen, flagged, category, needs_reply, attach)
M = [
    (W, "q4", True,  "Jonas Weber", W["email"], "Q4 print run — proofs attached", "Saw the cyan on p.4 is still off. Can you send a corrected proof before we lock the slot?", 4*H, 1, 0, 0, 0, ""),
    (W, "q4", False, "Elin Lindqvist", "elin@pressworks.se", "Re: Q4 print run — proofs attached", "Attached the corrected proofs. Here's p.4 with the cyan fixed.\n\nCan you confirm by Thursday so we lock the press slot?", 0.5*H, 0, 1, 0, 1, "proofs-v3.pdf"),
    (W, "nc", False, "Northwind Cloud", "no-reply@northwind.cloud", "482913 is your Northwind sign-in code", "Use this code to finish signing in: 482913. It expires in 10 minutes.", 0.6*H, 1, 0, 1, 0, ""),
    (P, "ride", True, "Jonas Weber", P["email"], "Saturday ride", "Still on for Saturday? Send the route when you have it.", 2.5*H, 1, 0, 0, 0, ""),
    (P, "ride", False, "Tomás Oliveira", "tomas@oliveira.pt", "Re: Saturday ride", "Route is up. 84 km, mostly flat, coffee stop at km 40.\n\nMeet at the bridge, 8:30?", 1*H, 0, 0, 0, 0, ""),
    (W, "invite", False, "Maya Chen", "maya@northwind.co", "Invitation: Design review @ Thu 2pm", "Maya Chen invited you to Design review.\nThursday 2:00 – 3:00 PM, Studio B.", 3*H, 0, 0, 0, 0, "invite.ics"),
    (P, "pia", False, "Pia Berg", "pia.berg@gmail.com", "Dinner Friday?", "We booked 8pm, the place near the canal. Bring Mia!", 1*D + 2*H, 1, 0, 0, 0, ""),
    (S, "deck", False, "Jonah Meyer", "jonah@meyer.vc", "Board deck comments", "Left notes on slides 6–9. Mostly wording, one chart to redo.\n\nHappy to jump on a call Thursday if easier.", 2*D, 1, 0, 0, 0, ""),
    (P, "store", False, "Northwind Store", "orders@northwind.store", "Your order has shipped", "Your order has shipped and arrives Thursday. Your invoice is attached.", 3*D, 1, 0, 1, 0, "invoice-2291.pdf"),
    (P, "atlas", False, "Atlas Outfitters", "news@atlas-outfitters.com", "Autumn sale: 40% off jackets", "Our biggest sale of the season ends Sunday. Shop jackets, fleeces and boots.", 4*D, 1, 0, 2, 0, ""),
]

# Newsletters for the Subscriptions page: (account, sender, email, subject, count, every_n_days, unread_latest)
NEWS = [
    (P, "Atlas Outfitters", "news@atlas-outfitters.com", "New arrivals this week", 14, 2, 1),
    (W, "Figma", "hello@figma.com", "What's new in Figma", 6, 9, 0),
    (P, "Stratechery", "email@stratechery.com", "The week in tech", 11, 3, 1),
    (W, "Linear", "changelog@linear.app", "Linear changelog", 5, 12, 0),
    (S, "Dribbble", "digest@dribbble.com", "Popular shots", 8, 5, 0),
    (P, "Airline Miles", "offers@miles.example.com", "Your monthly statement", 3, 25, 0),
]
for a, name, email, subj, n, every, unread in NEWS:
    for k in range(n):
        M.append((a, f"news-{email}-{k}", False, name, email, f"{subj} #{n - k}", "This week's highlights, picked for you.",
                  (5 + k * every) * D, 0 if (unread and k == 0) else 1, 0, 2 if "outfitters" in email or "miles" in email else 1, 0, ""))

db = sqlite3.connect(os.path.join(home, "mail.sqlite"))
db.executescript("""
CREATE TABLE IF NOT EXISTS messages(
  id TEXT PRIMARY KEY, account TEXT, folder TEXT, uid INTEGER, message_id TEXT, in_reply_to TEXT, refs TEXT,
  thread_key TEXT, from_name TEXT, from_email TEXT, to_json TEXT, cc_json TEXT, reply_to TEXT, subject TEXT,
  date REAL, snippet TEXT, seen INTEGER, flagged INTEGER, answered INTEGER, size INTEGER, category INTEGER,
  needs_reply INTEGER, list_unsub TEXT, list_unsub_post TEXT, has_attach INTEGER, has_body INTEGER, from_me INTEGER,
  attach_names TEXT);
CREATE TABLE IF NOT EXISTS bodies(id TEXT PRIMARY KEY, raw BLOB);
CREATE TABLE IF NOT EXISTS folders(account TEXT, path TEXT, name TEXT, role TEXT, delim TEXT, selectable INTEGER, PRIMARY KEY(account, path));
""")
for a in (P, W, S):
    for path, role in (("INBOX", "inbox"), ("Sent", "sent"), ("Drafts", "drafts"), ("Archive", "archive"), ("Spam", "spam"), ("Trash", "trash")):
        db.execute("INSERT OR REPLACE INTO folders VALUES(?,?,?,?,?,1)", (a["id"], path, "Inbox" if path == "INBOX" else path, role, "/"))

US, RS = "\x1f", "\x1e"
prev = {}
for uid, (a, th, me, name, email, subj, body, age, seen, flag, cat, nr, att) in enumerate(M, 1):
    folder = "Sent" if me else "INBOX"
    mid = f"<{th}.{uid}@demo.inkwell>"
    to = (f"Elin Lindqvist{US}elin@pressworks.se" if th == "q4" else f"Tomás Oliveira{US}tomas@oliveira.pt") if me else f"Jonas Weber{US}{a['email']}"
    raw = (f"From: {name} <{email}>\r\nTo: {'Jonas Weber <' + a['email'] + '>' if not me else to.replace(US, ' <') + '>'}\r\n"
           f"Subject: {subj}\r\nDate: {formatdate(now - age, localtime=True)}\r\nMessage-ID: {mid}\r\n"
           + (f"In-Reply-To: {prev[th]}\r\n" if th in prev else "") + "MIME-Version: 1.0\r\n")
    if att == "invite.ics":
        from datetime import datetime, timedelta
        start = (datetime.now() + timedelta(days=1)).replace(hour=14, minute=0, second=0, microsecond=0)
        fmt = lambda d: d.strftime("%Y%m%dT%H%M%S")
        ics = ("BEGIN:VCALENDAR\r\nMETHOD:REQUEST\r\nBEGIN:VEVENT\r\nUID:design-review@demo\r\nSUMMARY:Design review\r\n"
               f"DTSTART:{fmt(start)}\r\nDTEND:{fmt(start + timedelta(hours=1))}\r\nLOCATION:Studio B\r\n"
               "ORGANIZER;CN=Maya Chen:mailto:maya@northwind.co\r\nATTENDEE;CN=Jonas Weber:mailto:jonas@northwind.co\r\n"
               "ATTENDEE;CN=Elin Lindqvist:mailto:elin@pressworks.se\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n")
        raw += ('Content-Type: multipart/mixed; boundary="b"\r\n\r\n--b\r\nContent-Type: text/plain; charset=utf-8\r\n\r\n' + body.replace("\n", "\r\n")
                + '\r\n--b\r\nContent-Type: text/calendar; method=REQUEST; charset=utf-8\r\nContent-Disposition: attachment; filename="invite.ics"\r\n\r\n' + ics + "--b--\r\n")
    elif att:
        raw += ('Content-Type: multipart/mixed; boundary="b"\r\n\r\n--b\r\nContent-Type: text/plain; charset=utf-8\r\n\r\n' + body.replace("\n", "\r\n")
                + f'\r\n--b\r\nContent-Type: application/pdf; name="{att}"\r\nContent-Disposition: attachment; filename="{att}"\r\nContent-Transfer-Encoding: base64\r\n\r\n'
                + "JVBERi0xLjQKJcfsj6IKMSAwIG9iago8PD4+CmVuZG9iagp0cmFpbGVyCjw8Pj4KJSVFT0YK" * 600 + "\r\n--b--\r\n")
    else:
        raw += "Content-Type: text/plain; charset=utf-8\r\n\r\n" + body.replace("\n", "\r\n") + "\r\n"
    rid = f"{a['id']}|{folder}|1|{uid}"
    db.execute("INSERT INTO messages VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
               (rid, a["id"], folder, uid, mid, prev.get(th, ""), prev.get(th, ""), th, name, email, to, "", "", subj,
                now - age, body.replace("\n", " ")[:200], seen, flag, 0, len(raw), cat, nr,
                "<https://example.com/unsubscribe>" if (cat > 0 and "code" not in subj) else "", "", 1 if att else 0, 1, 1 if me else 0, att))
    db.execute("INSERT INTO bodies VALUES(?,?)", (rid, raw.encode()))
    prev[th] = mid
db.commit()
print("seeded", home)
