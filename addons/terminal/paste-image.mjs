// paste-image.mjs — /pic (or Alt+V): grab the Windows-clipboard image
// (screenshot) via the gateway bridge, then:
//   1. save it to outputs/images/clip-*.png (permanent)
//   2. render a permanent card inside the chat transcript
//   3. insert @path into the EDITOR so you can type text and send together;
//      on submit the @path expands to an image the model sees.
import fs from "node:fs";
import path from "node:path";
import os from "node:os";
import { Image as TuiImage, Text } from "@earendil-works/pi-tui";

const GW = process.env.PI_GATEWAY_URL || "http://127.0.0.1:8080";
const IMG_DIR = "/workspace/outputs/images";
const PASTE_ENTRY = "paste-image-entry";

const settingsPath = () =>
  path.join(
    process.env.PI_CODING_AGENT_DIR || path.join(os.homedir(), ".pi", "agent"),
    "settings.json",
  );

// Follow the same /images (Alt+I) toggle as inline chat images.
function readJson(p) {
  try {
    return JSON.parse(fs.readFileSync(p, "utf8"));
  } catch {
    return {};
  }
}

function imagesOn() {
  try {
    return JSON.parse(fs.readFileSync(settingsPath(), "utf8")).terminal
      ?.showImages !== false;
  } catch {
    return true;
  }
}

function bigOn() {
  return readJson(settingsPath()).terminal?.bigImages === true;
}

// Size options — SAME rule as the built-in tool images (only maxWidthCells
// = terminal.imageWidthCells) so every image in the chat renders synced.
function sizeOpts() {
  const w = readJson(settingsPath()).terminal?.imageWidthCells ?? 60;
  return { maxWidthCells: Math.max(10, w) };
}

function stamp() {
  const d = new Date();
  const p = (n, l = 2) => String(n).padStart(l, "0");
  return `${d.getFullYear()}${p(d.getMonth() + 1)}${p(d.getDate())}_${p(d.getHours())}${p(d.getMinutes())}${p(d.getSeconds())}`;
}

export default function (pi) {
  // Stash of clipboard images waiting to be attached to the next send.
  let stashed = [];

  // On send: attach stashed images to the user's message AND append the
  // chat card at that moment (render after Enter, not after Alt+V).
  pi.on("input", async (event, _ctx) => {
    if (stashed.length === 0) return undefined;
    const imgs = stashed;
    stashed = [];
    for (const img of imgs) {
      pi.appendEntry(PASTE_ENTRY, {
        base64: img.data,
        mime: img.mimeType,
        filename: img.filename,
      });
    }
    return {
      action: "transform",
      text: event.text,
      images: [...(event.images || []), ...imgs.map(({ data, mimeType, filename, ...rest }) => ({ type: "image", data, mimeType, ...rest }))],
    };
  });

  // Render pasted images as permanent cards inside the chat transcript.
  pi.registerEntryRenderer(PASTE_ENTRY, (entry, _options, theme) => {
    const d = entry?.data || {};
    if (!imagesOn()) {
      // Collapsed: just a muted one-line placeholder instead of the image.
      return new Text(theme.fg("muted", `🖼 ${d.filename || "image"} (hidden — /images)`), 0, 0);
    }
    return new TuiImage(
      d.base64 || "",
      d.mime || "image/png",
      { fallbackColor: (s) => theme.fg("muted", s) },
      { ...sizeOpts(), filename: d.filename },
    );
  });

  async function grab(ctx) {
    let r;
    try {
      const res = await fetch(`${GW}/image/clipboard`, {
        signal: AbortSignal.timeout(3000),
      });
      if (!res.ok) {
        ctx.ui.notify(`Clipboard: bridge error ${res.status}`, "warning");
        return;
      }
      r = await res.json();
    } catch (err) {
      ctx.ui.notify(`Clipboard fetch failed: ${err.message}`, "error");
      return;
    }
    if (r?.error) {
      ctx.ui.notify(`📋 剪貼簿沒有圖片（${r.error}）`, "warning");
      return;
    }
    const mime = r.mime || "image/png";

    // 1. save a permanent copy
    const file = path.join(IMG_DIR, `clip-${stamp()}.png`);
    fs.mkdirSync(IMG_DIR, { recursive: true });
    try {
      fs.writeFileSync(file, Buffer.from(r.data, "base64"));
    } catch {}
    const winPath = file;

    // 2. stash the image; the chat card is appended on send (see input handler).
    const cur = ctx.ui.getEditorText() || "";
    stashed.push({
      type: "image",
      data: r.data,
      mimeType: mime,
      filename: path.basename(file),
    });
    const mention = `@${file}`;
    ctx.ui.setEditorText(cur ? `${cur}${cur.endsWith(" ") ? "" : " "}${mention}` : mention);
    ctx.ui.notify(`📋 已插入 ${winPath} — 打文字後 Enter，圖片會一起發送`, "info");
  }

  pi.registerCommand("pic", {
    description: "Insert clipboard screenshot into the editor (@path)",
    handler: async (_args, ctx) => grab(ctx),
  });

  pi.registerShortcut("alt+v", {
    description: "Paste clipboard image into editor (type text, send together)",
    handler: async () => {
      pi.sendUserMessage("/pic", { expandPromptTemplates: true });
    },
  });
}
