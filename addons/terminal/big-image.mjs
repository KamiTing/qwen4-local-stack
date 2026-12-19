/**
 * /big (Alt+O) — enlarge every image card in the chat, in place.
 *
 * Flips the `terminal.bigImages` setting (host + sandbox) and reloads, so
 * ALL image renderers re-render bigger at their original positions:
 *   normal : pi-tui default sizing (portrait images get capped small)
 *   big    : maxWidthCells = terminal width - 2, maxHeightCells = full height
 *
 * No new message, no resend — pure in-place re-render.
 */
import fs from "node:fs";
import os from "node:os";
import { Image as TuiImage, Text } from "@earendil-works/pi-tui";

const ENTRY_TYPE = "big-image";

const settingsPath = () =>
  `${process.env.HOME || os.homedir()}/.pi/agent/settings.json`;
const hostSettingsPath = () => "/run/pi-display.json";

function readJson(p) {
  try {
    return JSON.parse(fs.readFileSync(p, "utf8"));
  } catch {
    return {};
  }
}

function bigOn() {
  return readJson(settingsPath()).terminal?.bigImages === true;
}

function writeBig(p, value) {
  try {
    const j = readJson(p);
    // bigImages drives the extension cards; imageWidthCells drives the
    // BUILT-IN tool-result images (read / generate_image attachments).
    j.terminal = {
      ...(j.terminal || {}),
      bigImages: value,
      imageWidthCells: value ? 120 : 60,
    };
    fs.writeFileSync(p, JSON.stringify(j, null, 2) + "\n");
  } catch {
    /* best effort */
  }
}

/** Size options — SAME rule as the built-in tool images:
 *  only maxWidthCells (= terminal.imageWidthCells); pi-tui's internal
 *  height cap (width/2) then applies identically everywhere, so every
 *  image in the chat renders at a synced size. */
function sizeOpts() {
  const w = readJson(settingsPath()).terminal?.imageWidthCells ?? 60;
  return { maxWidthCells: Math.max(10, w) };
}

function imageCard(data, filename, theme) {
  if (readJson(settingsPath()).terminal?.showImages === false) {
    return new Text(theme.fg("muted", `🖼 ${filename || "image"} (hidden — /images)`), 0, 0);
  }
  return new TuiImage(data || "", "image/png", { fallbackColor: (s) => theme.fg("muted", s) }, { ...sizeOpts(), filename });
}

export default function (pi) {
  // Renderer for legacy big-image cards (old sessions still show them).
  pi.registerEntryRenderer(ENTRY_TYPE, (entry, _options, theme) => {
    const d = entry?.data || {};
    return imageCard(d.base64 || "", d.filename, theme);
  });

  pi.registerCommand("big", {
    description: "Enlarge / shrink all image cards in the chat (in place)",
    handler: async (_args, ctx) => {
      const next = !bigOn();
      writeBig(settingsPath(), next);
      writeBig(hostSettingsPath(), next);
      ctx.ui.notify(
        next ? "🔍 圖片放大中（含工具圖）…" : "🔎 圖片縮回…",
        "info",
      );
      // Reload re-renders every entry (cards keep their original positions).
      await ctx.reload();
    },
  });

  pi.registerShortcut("alt+o", {
    description: "Toggle big images in the chat",
    handler: async () => {
      pi.sendUserMessage("/big", { expandPromptTemplates: true });
    },
  });
}
