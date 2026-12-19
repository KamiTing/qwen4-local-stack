/**
 * Toggle inline image display with a keyboard shortcut.
 *
 * - /images  — toggle terminal.showImages in settings.json and reload
 * - Ctrl+Shift+I — same toggle via shortcut
 */
import fs from "node:fs";
import path from "node:path";
import os from "node:os";

const settingsPath = () =>
	path.join(
		process.env.PI_CODING_AGENT_DIR || path.join(os.homedir(), ".pi", "agent"),
		"settings.json",
	);

// Only terminal preferences survive between launches.
const hostSettingsPath = "/run/pi-display.json";

function readTerminalSettings() {
	try {
		return JSON.parse(fs.readFileSync(settingsPath(), "utf8"));
	} catch {
		return {};
	}
}

export default function (pi) {
	const isOn = () => readTerminalSettings().terminal?.showImages !== false;

	pi.registerCommand("images", {
		description: "Toggle inline images on/off in the terminal",
		handler: async (_args, ctx) => {
			const next = !isOn();
			const settings = readTerminalSettings();
			settings.terminal = { ...settings.terminal, showImages: next };
			fs.writeFileSync(settingsPath(), JSON.stringify(settings, null, 2) + "\n");
			try {
				if (fs.existsSync(hostSettingsPath)) {
					const host = JSON.parse(fs.readFileSync(hostSettingsPath, "utf8"));
					host.terminal = { ...host.terminal, showImages: next };
					fs.writeFileSync(hostSettingsPath, JSON.stringify(host, null, 2) + "\n");
				}
			} catch {}
			// Notify BEFORE reload: ctx becomes stale after ctx.reload().
			ctx.ui.notify(
				next ? "Images ON" : "Images OFF",
				"info",
			);
			try {
				if (ctx.reload) await ctx.reload();
			} catch {}
		},
	});

	const fire = async () => {
		pi.sendUserMessage("/images", { expandPromptTemplates: true });
	};
	for (const key of ["ctrl+shift+i", "alt+i"]) {
		pi.registerShortcut(key, {
			description: "Toggle inline images",
			handler: fire,
		});
	}
}
