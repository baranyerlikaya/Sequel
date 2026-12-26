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
         recipients=members[:1]),
]
messages.append(dict(
    id=uid(), text="Try this opening:\n\n“I left the kitchen clock until last. For an hour, it was the only thing in the room.”",
    fromUser=False, agent=dict(id=agents[0]["id"], name=agents[0]["name"]),
    report=dict(summary="Compare two openings and focus on a single visual detail.",
                input=184, output=42, reasoningTokens=18, model="Sample model")))
chat = dict(id=uid(), title="Writing", pinned=False, updated=800000000,
            members=members, messages=messages)
(folder / "agents.data").write_text(json.dumps(agents))
(folder / (chat["id"] + ".json")).write_text(json.dumps(chat))

calculus = dict(id=uid(), title="Calculus", pinned=False, updated=799999999,
                messages=[dict(id=uid(), fromUser=True, text="Quick check on limits"),
                          dict(id=uid(), fromUser=False,
                               text=(Path(__file__).parent / "Renderer/calculus.md").read_text())])
(folder / (calculus["id"] + ".json")).write_text(json.dumps(calculus))
