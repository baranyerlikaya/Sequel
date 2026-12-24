"use strict";
const $ = (selector) => document.querySelector(selector);
const paths = {
  panel: "M3 6h18M3 12h12",
  close: "M6 6l12 12M6 18L18 6",
  compose:
    "M13 4H6a3 3 0 0 0-3 3v11a3 3 0 0 0 3 3h11a3 3 0 0 0 3-3v-7M10 14l.6-3L19 2.6a1.7 1.7 0 0 1 2.4 2.4L13 13.4Z",
  dots: "M5 12h.1m6.9 0h.1m6.9 0h.1",
  plus: "M5 12h14M12 5v14",
  hash: "M10 3L6 21M18 3l-4 18M4 9h17M3 15h17",
  arrow: "M12 20V4m-7 7 7-7 7 7",
  check: "M4 12l5 5L20 6",
  people:
    "M14 20v-1.5C14 13 2 13 2 18.5V20ZM11.3 8.1a3.3 3.3 0 1 1-6.6 0 3.3 3.3 0 0 1 6.6 0ZM15 5a3.2 3.2 0 0 1 0 6.3M17 14.5c3 0 5 2 5 4.2V20h-5",
  search: "M17 10a7 7 0 1 1-14 0 7 7 0 0 1 14 0ZM15 15l6 6",
  at: "M16 12a4 4 0 1 1-8 0 4 4 0 0 1 8 0Zm0-4v6c0 4 5 2.6 5-2a9 9 0 1 0-4.5 7.8",
  copy: "M10 8h8a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2h-8a2 2 0 0 1-2-2v-9a2 2 0 0 1 2-2ZM4 16V5a2 2 0 0 1 2-2h9",
  share:
    "M12 14V2m-4 4 4-4 4 4M7 10H5a1 1 0 0 0-1 1v9a1 1 0 0 0 1 1h14a1 1 0 0 0 1-1v-9a1 1 0 0 0-1-1h-2",
  info: "M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0ZM12 11v5M12 7.5V8",
  sample: "M4 4h16v13H9l-5 4zM8 9h8m-8 4h4",
};
const icon = (k) =>
  '<svg aria-hidden="true" viewBox="0 0 24 24"><path ' +
  (k === "dots" ? 'style="stroke-width:3.45"' : "") +
  ' d="' +
  paths[k] +
  '"/></svg>';
document
  .querySelectorAll("[data-icon]")
  .forEach((node) => (node.innerHTML = icon(node.dataset.icon)));
const escapeText = (x) => String(x).replace(/[&<>"']/g, (c) => "&#" + c.charCodeAt(0) + ";");
const button = (action, text, k, extra = "") =>
  '<button class="row" type="button" data-act="' +
  action +
  '">' +
  (k ? icon(k) : "") +
  '<span class="text">' +
  escapeText(text) +
  "</span>" +
  extra +
  "</button>";
const option = (action, label, k) =>
  '<button type="button" aria-label="' +
  label +
  '" data-act="' +
  action +
  '">' +
  icon(k) +
  "</button>";
const dialog = $("#dialog"),
  sheet = $("#sheet"),
  draft = $("#draft"),
  layout = $("#layout"),
  feed = $("#feed");
const agents = [],
  chats = [],
  drafts = new Map();
const example = {
  title: "Writing",
  members: [{ name: "Story editor" }, { name: "Copy editor" }],
  messages: [
    { user: true, text: "How should I open my essay about moving away?" },
    {
      name: "Story editor",
      text: "Start with the last object you packed. Let one small detail tell us what you’re leaving behind.",
    },
    {
      name: "Copy editor",
      text: "Try this opening:\n\n“I left the kitchen clock until last. For an hour, it was the only thing in the room.”",
    },
  ],
};
const blank = () => ({ title: "Sequel", messages: [] });
let current = location.search.includes("example") ? example : blank(),
  selection = null,
  edit = null,
  channel = null,
  editingChannel = null,
  fromChannel = false;
function historyView() {
  const query = $("#search").value.toLowerCase();
  const group = (channels) =>
    chats
      .map((chat, i) => {
        if (!!chat.members !== channels || !chat.title.toLowerCase().includes(query)) return "";
        return button(
          "open-" + i,
          chat.title,
          channels ? "hash" : "",
          channels ? "<small>" + chat.members.length + "</small>" : "",
        ).replace('class="row"', chat === current ? 'class="row current"' : 'class="row"');
      })
      .join("");
  const recent = group(false);
  $("#history").innerHTML =
    "<h3>Channels</h3>" +
    group(true) +
    button("channel", "New channel", "plus") +
    (recent ? "<h3>Recents</h3>" + recent : "");
}
function resize() {
  draft.style.height = "auto";
  draft.style.height = Math.min(146, draft.scrollHeight) + "px";
  $("#send").disabled = !draft.value.trim().length;
  $("#thread").style.paddingBottom = $("main").classList.contains("idle")
    ? ""
    : $("#bottom").offsetHeight + 22 + "px";
}
function draw() {
  historyView();
  const isChannel = !!current.members;
  $("#name").textContent = (isChannel ? "# " : "") + current.title;
  $("#title small").textContent = current === example ? "Web preview · Sample" : "Web preview";
  $("#mention").hidden = !isChannel;
  draft.placeholder = isChannel ? "#" + current.title : "Ask anything";
  $("main").classList.toggle("idle", !current.messages.length);
  let html = "";
  if (!current.messages.length) {
    html =
      '<section class="welcome"><h1>' +
      escapeText(isChannel ? "# " + current.title : "What can I help with?") +
      "</h1>";
    if (isChannel)
      html +=
        "<p>" +
        current.members.map((x) => escapeText(x.name)).join(" · ") +
        "</p>" +
        button("title", "Channel settings", "people");
    else
      html +=
        button("channel", "New channel", "hash") +
        '<button class="subtle" data-act="example">View example channel</button>';
    html += "</section>";
  } else {
    current.messages.forEach((m, i) => {
      html +=
        '<div class="message' +
        (m.user ? " user" : "") +
        '">' +
        (m.name ? '<span class="author">' + escapeText(m.name) + "</span>" : "") +
        escapeText(m.text) +
        "</div>";
      if (!m.user && i === current.messages.length - 1)
        html +=
          '<div class="actions">' +
          option("copy", "Copy", "copy") +
          option("share", "Share", "share") +
          "</div>";
      if (m.note) html += '<div class="notice">' + escapeText(m.note) + "</div>";
    });
  }
  $("#thread").innerHTML = html;
  resize();
  feed.scrollTop = feed.scrollHeight;
}
function go(target) {
  drafts.set(current, draft.value);
  current = target;
  draft.value = drafts.get(current) || "";
  dialog.close();
  layout.classList.remove("open");
  draw();
}
function modal(title, body, save = false, back = "close") {
  layout.classList.remove("open");
  sheet.innerHTML =
    '<div class="bar">' +
    option(back, "Close", "close") +
    '<h2 id="heading">' +
    title +
    "</h2>" +
    (save
      ? '<button class="confirm" type="submit" aria-label="Save">' + icon("check") + "</button>"
      : '<span style="width:40px"></span>') +
    "</div>" +
    body +
    '<p role="alert" class="error"></p>';
  if (!dialog.open) dialog.showModal();
  dialog.scrollTop = 0;
}
function agentLibrary() {
  selection = "library";
  modal(
    "Agents",
    (agents.length
      ? agents.map((a, i) => button("edit-" + i, a.name, "people")).join("")
      : '<div class="empty">No agents yet<p>Give an agent a name and tell it how to respond.</p></div>') +
      '<button class="primary" type="button" data-act="create">Create agent</button>',
  );
}
function editAgent(agent = null) {
  fromChannel = selection === "channel";
  if (fromChannel) channel.title = $("#channelName").value;
  edit = agent;
  selection = "agent";
  modal(
    agent ? "Edit agent" : "New agent",
    '<label>Name<input id="agentName" placeholder="Agent name" maxlength="48" required></label><label>Instructions<textarea id="instructions" rows="5" required placeholder="What should this agent do?"></textarea></label><p>Preview only. Changes last until you reload this page.</p>',
    true,
    fromChannel ? "resume" : "agents",
  );
  $("#agentName").value = agent?.name || "";
  $("#instructions").value = agent?.instructions || "";
  $("#agentName").focus();
}
function editMembers(target, resume = false) {
  if (!resume) {
    editingChannel = target;
    channel = { title: target?.title || "", members: [...(target?.members || [])] };
  }
  selection = "channel";
  modal(
    editingChannel ? "Channel settings" : "New channel",
    '<label>Channel name<input id="channelName" required placeholder="Name" maxlength="50"></label><h3>Agents</h3><div id="members"></div>' +
      button("create", "Create agent", "plus") +
      "<p>Choose agents in reply order. Use @ to address just one.</p>",
    true,
  );
  $("#channelName").value = channel.title;
  memberList();
}
function memberList() {
  $("#members").innerHTML = agents
    .map((a, i) => {
      const pos = channel.members.indexOf(a);
      return button(
        "pick-" + i,
        a.name,
        null,
        pos === -1 ? "" : "<small>" + (pos + 1) + " ✓</small>",
      );
    })
    .join("");
}
sheet.onsubmit = (e) => {
  e.preventDefault();
  const error = (msg) => ($(".error").textContent = msg);
  if (selection === "agent") {
    const name = $("#agentName").value.trim().replace(/\s+/g, " "),
      instructions = $("#instructions").value.trim();
    if (!name || !instructions || /[@,:]/.test(name))
      return error("Add a name without @, commas or colons, and enter instructions.");
    if (agents.some((a) => a !== edit && a.name.toLowerCase() === name.toLowerCase()))
      return error("An agent already uses this name.");
    const agent = edit || {};
    Object.assign(agent, { name, instructions });
    if (!edit) agents.push(agent);
    if (fromChannel) {
      channel.members.push(agent);
      editMembers(null, true);
    } else agentLibrary();
    draw();
  } else if (selection === "channel") {
    const title = $("#channelName").value.trim();
    if (!title || !channel.members.length)
      return error("Enter a channel name and select at least one agent.");
    const target = editingChannel || blank();
    Object.assign(target, { title, members: channel.members });
    if (!editingChannel) chats.unshift(target);
    go(target);
  }
};
document.addEventListener("click", async (e) => {
  const el = e.target.closest("[data-act]");
  if (!el) return;
  const [action, index] = el.dataset.act.split("-");
  switch (action) {
    case "toggle":
      layout.classList.toggle(matchMedia("(min-width:760px)").matches ? "folded" : "open");
      break;
    case "hide":
      layout.classList.remove("open");
      break;
    case "close":
      dialog.close();
      break;
    case "example":
      go(example);
      break;
    case "new":
      go(blank());
      break;
    case "open":
      go(chats[index]);
      break;
    case "agents":
      agentLibrary();
      break;
    case "create":
      editAgent();
      break;
    case "edit":
      editAgent(agents[index]);
      break;
    case "resume":
      editMembers(null, true);
      break;
    case "channel":
      editMembers(null);
      break;
    case "pick": {
      const a = agents[index],
        pos = channel.members.indexOf(a);
      if (pos === -1) channel.members.push(a);
      else channel.members.splice(pos, 1);
      memberList();
      break;
    }
    case "title":
      if (current === example) {
        selection = "sample";
        modal(
          "Example channel",
          "<p>These two sample replies illustrate the order of a conversation. Your agent library starts empty.</p>" +
            current.members
              .map((a, i) => button("to-" + i, a.name, "at", "<small>" + (i + 1) + "</small>"))
              .join("") +
            button("channel", "New channel", "plus"),
        );
        break;
      }
      if (current.members) {
        editMembers(current);
        break;
      }
    // A new chat has no model connection in this browser preview.
    case "info":
      selection = "info";
      modal(
        "Web preview",
        "<p>Explore the layout, create agents and choose who receives a message. This preview uses browser blur and runs locally. No messages go to an AI service. Reloading clears your changes.</p>" +
          button("example", "View example channel", "sample") +
          button("agents", "Agents", "people"),
      );
      break;
    case "menu":
      selection = "menu";
      modal(
        "Sequel",
        button("new", "New chat", "compose") +
          button("channel", "New channel", "hash") +
          button("agents", "Agents", "people") +
          button("example", "Example channel", "sample") +
          button("info", "About this preview", "info"),
      );
      break;
    case "mention":
      selection = "mention";
      modal(
        "Message",
        button("to", "Everyone", "people") +
          current.members.map((a, i) => button("to-" + i, a.name, "at")).join(""),
      );
      break;
    case "to": {
      let text = draft.value.trimStart();
      const match = current.members.find((a) => text.startsWith("@" + a.name + " "));
      if (match) text = text.slice(match.name.length + 2);
      draft.value = (index === undefined ? "" : "@" + current.members[index].name + " ") + text;
      dialog.close();
      resize();
      draft.focus();
      break;
    }
    case "copy":
    case "share": {
      const text = current.messages.at(-1).text;
      try {
        if (action === "share" && navigator.share) await navigator.share({ text });
        else {
          await navigator.clipboard.writeText(text);
          el.innerHTML = icon("check");
          setTimeout(() => (el.innerHTML = icon(action)), 1400);
        }
      } catch (err) {
        if (err.name !== "AbortError") modal("Select text", "<p>" + escapeText(text) + "</p>");
      }
      break;
    }
  }
});
dialog.onclick = (e) => {
  if (e.target === dialog && e.clientY < dialog.getBoundingClientRect().top) dialog.close();
};
$("#search").oninput = historyView;
draft.oninput = resize;
draft.onkeydown = (e) => {
  if (
    e.key === "Enter" &&
    !e.shiftKey &&
    !e.isComposing &&
    !matchMedia("(pointer:coarse)").matches
  ) {
    e.preventDefault();
    $("#composer").requestSubmit();
  }
};
$("#composer").onsubmit = (e) => {
  e.preventDefault();
  const text = draft.value.trim();
  if (!text) return;
  const member = current.members?.find((a) =>
    text.toLowerCase().startsWith("@" + a.name.toLowerCase() + " "),
  );
  if (current.members && text.startsWith("@") && !member) {
    $("#mention").click();
    return;
  }
  if (!current.messages.length && !current.members) {
    current.title = text.slice(0, 48);
    chats.unshift(current);
  }
  const audience = member ? [member] : current.members;
  const note =
    (audience ? "To " + audience.map((a) => a.name).join(" → ") + " · " : "") +
    "Preview only. No message sent.";
  current.messages.push({ text, user: true, note });
  draft.value = "";
  draw();
};
const viewport = window.visualViewport;
function fit() {
  if (viewport && viewport.scale === 1) {
    layout.style.height = viewport.height + "px";
    layout.style.top = viewport.offsetTop + "px";
  }
  resize();
}
viewport?.addEventListener("resize", fit);
viewport?.addEventListener("scroll", fit);
fit();
draw();
