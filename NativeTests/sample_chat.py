"""Write sample user data exclusively to a fresh capture simulator."""
import json
from pathlib import Path
import sys
import uuid

folder = Path(sys.argv[1])
folder.mkdir(parents=True, exist_ok=True)
if (folder / "agents.data").exists() or list(folder.glob("*.json")):
    sys.exit("Capture requires a clean data directory.")


def uid():
    return str(uuid.uuid4()).upper()


agents = [
    dict(id=uid(), name="Story editor", instructions="Review the structure of my story."),
    dict(id=uid(), name="Copy editor", instructions="Suggest a shorter version of my text."),
]
members = [a["id"] for a in agents]
messages = [
    dict(id=uid(), fromUser=True, text="How should I open my essay about moving away?",
         recipients=members),
]
for agent, text in zip(agents, [
    "Start with the last object you packed. Let one small detail tell us what you’re leaving behind.",
    "Try this opening:\n\n“I left the kitchen clock until last. For an hour, it was the only thing in the room.”",
]):
    messages.append(dict(id=uid(), text=text, fromUser=False,
                         agent=dict(id=agent["id"], name=agent["name"])))
chat = dict(id=uid(), title="Writing", pinned=False, updated=800000000,
            members=members, messages=messages)
(folder / "agents.data").write_text(json.dumps(agents))
(folder / (chat["id"] + ".json")).write_text(json.dumps(chat))
